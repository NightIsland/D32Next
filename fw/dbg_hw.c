// dbg_hw.c - dbg_ops (dbg.h) over the dragon_core debug unit (M11): register
// port words 0x080-0x0FF (dragon_core.v header, "DEBUG"), the RAM window,
// ROM/cartridge bytes in SRAM, and the CPU-view address decode (XRoar
// mc6883.c mem_cycle: S and RAM_TRANSLATE, the D64 ROM select, cartridge or
// DOS).  Also built on the host with DBG_HOST (sim/system tb --dbg), where
// the testbench provides the register port and the SRAM.
#include "dbg.h"
#ifdef DBG_HOST
uint32_t dbg_mrd(unsigned w);
void dbg_mwr(unsigned w, uint32_t v);
extern uint8_t *dbg_sram;
#define SRAMB dbg_sram
#else
#include "hw.h"
#define dbg_mrd(w)    MR(w)
#define dbg_mwr(w, v) (MR(w) = (v))
#define SRAMB SRAM
#endif

enum { D_CTL = 0x80, D_CNT, D_TBP, D_FIN, D_REG, D_BP = 0x90, D_WP = 0x98, D_WHIT = 0xa0, D_WPC, D_TSTOP,
       D_CYC = 0xa4, D_TICK, D_RADDR = 0xa8, D_RDATA, D_IO = 0xb0, D_HIDX = 0xc0, D_HDATA };
enum { C_BRK = 1, C_GO = 2, C_STEP = 4, C_TBP = 8, C_TBPS = 16, C_FIN = 32, C_TICK = 64, C_CLRCYC = 128 };

struct dbg_map dbg_map;
static int ra_next = -1;                   // RAM window index after the last access (auto-increment)

int dbg_ramidx(uint16_t a, uint16_t cr, int r64)
{
    unsigned m = cr >> 13 & 3, row, col;
    if (a >= 0x8000 && (!(cr & 0x8000) || (a >> 8) == 0xff)) return -1;   // TY = 1: upper 32K is RAM
    if (m == 0) { if (a & 0x1000) return -1; row = a & 0x7f; col = a >> 6 & 0x3f; }   // RAS1: absent
    else if (m == 1) { if (a & 0x4000) return -1; row = a & 0x7f; col = a >> 7 & 0x7f; }
    else { row = a & 0xff; col = a >> 8 | (cr & 0x400 ? 0x80 : 0); }   // P
    if (m <= 1) { row |= 0x80; col |= 0x80; }
    return (col & 0x80 && r64 ? 0x8000 : 0) | (col & 0x7f) << 8 | row;
}

static int present(void) { return dbg_mrd(D_CTL) >> 16 & 1; }
static void brk(void) { dbg_mwr(D_CTL, C_BRK); }

static void go(int how, uint32_t arg, uint32_t arg2)
{
    static const uint8_t c[] = { 0, C_STEP, C_TBP, C_TBP | C_TBPS, C_FIN, C_TICK };
    if (how == DBG_STEP) dbg_mwr(D_CNT, arg);
    if (how == DBG_UNTIL || how == DBG_OVER) dbg_mwr(D_TBP, arg2 << 16 | (arg & 0xffff));
    if (how == DBG_FINISH) dbg_mwr(D_FIN, arg);
    if (how == DBG_TICK) { dbg_mwr(D_TSTOP, arg); dbg_mwr(D_TSTOP + 1, arg2); }
    ra_next = -1;
    dbg_mwr(D_CTL, C_GO | C_CLRCYC | c[how]);
}

static void status(struct dbg_stat *st)
{
    uint32_t c = dbg_mrd(D_CTL);
    st->stopped = c & 1;
    st->at_bnd = c >> 1 & 1;
    st->why = c >> 4 & 15;
    st->bp = c >> 8 & 7;
    st->tick = dbg_mrd(D_TICK) | (uint64_t)dbg_mrd(D_TICK + 1) << 32;
    st->cyc = dbg_mrd(D_CYC);
    st->whit = dbg_mrd(D_WHIT);
    st->wpc = dbg_mrd(D_WPC);
}

static void get(struct dbg_regs *r)
{
    uint16_t *p = &r->d;
    for (int i = 0; i < 6; i++) p[i] = dbg_mrd(D_REG + i);
    uint32_t v = dbg_mrd(D_REG + 6);
    r->dp = v >> 8;
    r->cc = v;
}

static int set(const struct dbg_regs *r)
{
    struct dbg_regs o;
    if (!(dbg_mrd(D_CTL) & 2)) return -1;
    get(&o);
    const uint16_t *p = &r->d, *q = &o.d;
    for (int i = 0; i < 6; i++) if (p[i] != q[i]) dbg_mwr(D_REG + i, p[i]);
    if (r->dp != o.dp || r->cc != o.cc) dbg_mwr(D_REG + 6, r->dp << 8 | r->cc);   // last: may end the boundary
    return 0;
}

static uint32_t io(int i) { return dbg_mrd(D_IO + i); }

// CPU-view decode: RAM index (>= 0), -2 - SRAM byte address (ROM, cartridge), or -1
static long decode(uint16_t a, uint32_t *mach)
{
    uint32_t f = *mach = io(IO_MACH);
    long i = dbg_ramidx(a, io(IO_SAM), (f & (MACH_D64 | MACH_COCO)) != 0);
    if (i >= 0 || a < 0x8000 || ((a >> 8) == 0xff && a < 0xffe0) || !(f & MACH_XROM)) return i;
    if (a < 0xc000 || a >= 0xffe0) return -2 - (long)((f & MACH_ROM1 ? dbg_map.rom1 : dbg_map.rom0) + (a & 0x3fff));
    if (!(f & MACH_CART)) return -1;
    return -2 - (long)(dbg_map.cart + (a & (dbg_map.cart8k ? 0x1fff : 0x3fff)));
}

static void ram_at(int i)
{
    if (i != ra_next) dbg_mwr(D_RADDR, i);
    ra_next = (i + 1) & 0xffff;
}

static int peek(uint16_t a)
{
    uint32_t f;
    long i = decode(a, &f);
    if (i >= 0) { ram_at(i); return dbg_mrd(D_RDATA) & 0xff; }
    if (i < -1) return SRAMB[-2 - i];
    if ((a >> 8) != 0xff) return -1;
    // I/O, from the shadows: PIA0 (S4) $FF00-$FF1F, PIA1 (S5) $FF20-$FF3F,
    // D64: A2 = 1 is the ACIA (S4) / nothing (S5); P2 (S6) $FF40-$FF5F: the FDC
    int s = a >> 5 & 7, r = a & 3;
    if (s == 2) {
        if (!(f & MACH_DOS) || !(a & 8) == !(f & MACH_COCO)) return -1;   // DragonDOS: A3 = 0; RS-DOS: A3 = 1
        return io(IO_FDC) >> (8 * r) & 0xff;
    }
    if (s > 1) return -1;
    if ((f & MACH_D64) && (a & 4)) {
        if (s) return -1;
        return r == 1 ? 0x10 : r == 2 ? (int)(f & 0xff) : r == 3 ? (int)(f >> 8 & 0xff) : 0;
    }
    uint32_t w = io(IO_PIA0A + 2 * s + (r >> 1));   // {pins, CR, OR, DDR}
    unsigned ddr = w & 0xff, orr = w >> 8 & 0xff, crr = w >> 16 & 0xff, pin = w >> 24;
    if (r & 1) return crr;
    if (!(crr & 4)) return ddr;
    return r ? (orr & ddr) | (pin & ~ddr) : pin;
}

static int poke(uint16_t a, uint8_t v)
{
    uint32_t f;
    long i = decode(a, &f);
    if (i >= 0) { ram_at(i); dbg_mwr(D_RDATA, v); return 0; }
    if (i < -1) { SRAMB[-2 - i] = v; return 0; }
    return -1;
}

static void bp(int i, int on, uint16_t a) { dbg_mwr(D_BP + i, (uint32_t)!!on << 16 | a); }

static void wp(int i, int rw, uint16_t lo, uint16_t hi)
{
    dbg_mwr(D_WP + 2 * i + 1, 0);
    dbg_mwr(D_WP + 2 * i, (uint32_t)hi << 16 | lo);
    dbg_mwr(D_WP + 2 * i + 1, rw);
}

static int hist(uint32_t *e, int max)
{
    uint32_t h = dbg_mrd(D_HIDX);
    int n = h & 0x200 ? 512 : (int)(h & 511);
    if (n > max) n = max;
    dbg_mwr(D_HIDX, (h - n) & 511);
    for (int i = 0; i < n; i++) e[i] = dbg_mrd(D_HDATA);
    return n;
}

const struct dbg_ops dbg_hw = { present, brk, go, status, get, set, peek, poke, bp, io, wp, hist };
