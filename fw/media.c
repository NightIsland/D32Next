// media.c - media manager (docs/MEDIA.md M5c): mount/eject disk images on
// drives 1-4, a tape and a cartridge; disk write-back; settings file.
//
// SRAM region map (byte addresses; 16 KiB pages, docs/BOARD.md):
//   pages   0-15   Next firmware resources (ROMs, config) - not used here
//   pages  16-21   Next firmware pages - not used
//   pages  22-46   tape image, <= 400 KiB             0x058000-0x0BBFFF
//   page   47      cartridge image, 16 KiB             0x0BC000-0x0BFFFF
//   pages  48-71   frame buffer (VIDEO_FB builds)      0x0C0000-0x11FFFF
//   pages  72-255  drives 1-4, 46 pages (736 KiB) each 0x120000 + d * 0xB8000
// A drive slot holds a 720 KiB image plus up to 16 KiB of header (VDK).
#include "media.h"
#include "blockdev.h"
#include "board_cfg.h"
#include "hw.h"
#include "con.h"
#include <string.h>

#define SLOT_DRV(d)  (0x120000u + (uint32_t)(d) * 0xB8000u)
#define DRV_MAX      0xB8000u
#define SLOT_TAPE    0x058000u
#define TAPE_MAX     0x064000u
#define SLOT_CART    0x0BC000u
#define WB_IDLE      (2 * TIMER_HZ)        // write-back after 2 s without new writes
#define POLL         (TIMER_HZ / 20)

struct mslot mslot[M_SLOTS];
const char *media_msg = "";
static uint32_t ctrl;                      // CTRL shadow
static uint8_t tape_unseen;                // tape ejected, the core hasn't run since
static uint8_t tape_pend;                  // insert the tape once it has
static uint32_t wb_sig, wb_t, poll_t;
static uint32_t buf[1024];                 // 4 KiB transfer buffer
static const char *slot_key[M_SLOTS] = { "drive1", "drive2", "drive3", "drive4", "tape", "cart" };

#define SRAMW ((volatile uint32_t *)SRAM)
static char *cpy(char *d, const char *s) { while ((*d = *s++)) d++; return d; }
static void set_ctrl(uint32_t v) { ctrl = v; MR_CTRL = v; }
static int paused(void) { return (HW_PAUSE >> 1) & 1; }

// ---- settings file ----------------------------------------------------------

static void cfg_save(void)
{
    static char t[M_SLOTS * 170];
    char *p = t;
    for (int s = 0; s < M_SLOTS; s++) {
        p = cpy(p, slot_key[s]);
        *p++ = '=';
        if (mslot[s].path[0]) { p = cpy(p, mslot[s].path); *p++ = '|'; p = cpy(p, mslot[s].name); }
        *p++ = '\n';
    }
    int h = bd_open(BOARD_CFG_PATH, BD_WRITE | BD_CREATE);
    if (h < 0) { con_puts("cfg: cannot write " BOARD_CFG_PATH "\n"); return; }
    bd_write(h, 0, t, p - t);
    bd_close(h);
    con_puts("cfg: saved\n");
}

void media_init(void)
{
    static char t[M_SLOTS * 170 + 1];
    int h = bd_open(BOARD_CFG_PATH, BD_READ), n;
    if (h < 0) return;
    n = bd_read(h, 0, t, sizeof t - 1);
    bd_close(h);
    if (n <= 0) return;
    t[n] = 0;
    for (char *l = t, *e; *l; l = e) {
        e = strchr(l, '\n');
        if (e) *e++ = 0; else e = l + strlen(l);
        char *v = strchr(l, '='), *bar;
        if (!v) continue;
        *v++ = 0;
        if (!(bar = strchr(v, '|'))) continue;
        *bar++ = 0;
        for (int s = 0; s < M_SLOTS; s++)
            if (!strcmp(l, slot_key[s])) {
                int r = media_mount(s, v, bar, 0);
                con_puts("cfg: remount ");
                con_puts(l);
                con_puts(r ? " failed\n" : " ok\n");
            }
    }
}

// ---- write-back --------------------------------------------------------------

// dirty bitmap words of drive d's image: blocks [base >> 8, (base + size - 1) >> 8]
static void drv_blocks(int d, uint32_t *b0, uint32_t *b1)
{
    *b0 = SLOT_DRV(d) >> 8;
    *b1 = (SLOT_DRV(d) + mslot[d].size - 1) >> 8;
}

static int writable(int d) { return mslot[d].path[0] && !mslot[d].ro; }

static void flush(int d, const char *why)  // why: shown on the console
{
    if (!writable(d)) return;
    uint32_t b0, b1, base = SLOT_DRV(d), end = base + mslot[d].size;
    int h = -1, n = 0, bad = 0;
    drv_blocks(d, &b0, &b1);
    for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) {
        uint32_t bits = MR_DIRTY(w);
        if (!bits) continue;
        MR_DIRTY(w) = bits;                     // clear first: a later write marks it again
        for (int i = 0; i < 32; ) {
            if (!(bits >> i & 1)) { i++; continue; }
            int j = i;
            while (j < 32 && (bits >> j & 1) && j - i < 16) j++;
            uint32_t a = (w * 32 + i) << 8, z = (w * 32 + j) << 8;
            if (a < base) a = base;
            if (z > end) z = end;
            if (a < z) {
                if (h < 0 && (h = bd_open(mslot[d].path, BD_WRITE)) < 0) { bad = 1; break; }
                uint32_t a4 = a & ~3u;
                for (uint32_t k = 0; k < (z - a4 + 3) / 4; k++) buf[k] = SRAMW[a4 / 4 + k];
                if (bd_write(h, a - base, (uint8_t *)buf + (a - a4), z - a) != (int)(z - a)) bad = 1;
                n += (z - a + 255) >> 8;
            }
            i = j;
        }
        if (bad) break;
    }
    if (h >= 0 && bd_close(h)) bad = 1;
    if (n || bad) {
        con_puts("writeback: drive ");
        con_dec(d + 1);
        con_puts(bad ? " FAILED " : " ");
        con_dec(n);
        con_puts(" blocks (");
        con_puts(why);
        con_puts(")\n");
        if (bad) media_msg = "Write-back failed";
    }
}

static void flush_all(const char *why)
{
    for (int d = 0; d < 4; d++) flush(d, why);
    wb_sig = 0;
}

// a signature of the dirty bits of every writable drive (0 = none)
static uint32_t dirty_sig(void)
{
    uint32_t sig = 0;
    for (int d = 0; d < 4; d++) {
        if (!writable(d)) continue;
        uint32_t b0, b1;
        drv_blocks(d, &b0, &b1);
        for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) {
            uint32_t v = MR_DIRTY(w);
            if (v) sig = (sig * 31 + w) ^ v;
        }
    }
    return sig;
}

void media_poll(void)
{
    uint32_t now = HW_TIMER;
    if (!paused() && tape_unseen) tape_unseen = 0;
    if (tape_pend && !tape_unseen) { tape_pend = 0; set_ctrl(ctrl | 0x10); con_puts("tape: inserted\n"); }
    static uint8_t rb;
    if ((HW_REBOOT & 1) && !rb) {               // flush, then let the board reboot
        rb = 1;
        con_puts("reboot: flushing\n");
        flush_all("reboot");
        HW_REBOOT = 1;
    }
    if (now - poll_t < POLL) return;
    poll_t = now;
    uint32_t sig = dirty_sig();
    if (sig != wb_sig) { wb_sig = sig; wb_t = now; }
    else if (sig && now - wb_t > WB_IDLE) flush_all("idle");
}

// ---- mount / eject -------------------------------------------------------------

// copy n bytes of file h to SRAM at a (word aligned)
static int load(int h, uint32_t a, uint32_t n)
{
    for (uint32_t o = 0; o < n; o += sizeof buf) {
        uint32_t k = n - o < sizeof buf ? n - o : sizeof buf;
        if (bd_read(h, o, buf, k) != (int)k) return -1;
        for (uint32_t i = 0; i < (k + 3) / 4; i++) SRAMW[(a + o) / 4 + i] = buf[i];
    }
    return 0;
}

void media_eject(int s, int save)
{
    if (!mslot[s].path[0]) return;
    if (s < 4) {
        flush(s, "eject");
        set_ctrl(ctrl & ~(0x101u << s));
        while (MR_STAT & (0x101u << s)) ;
    } else if (s == M_TAPE) {
        if (ctrl & 0x10) tape_unseen = 1;
        tape_pend = 0;
        set_ctrl(ctrl & ~0x10u);
    } else {
        HW_CART = 1;                            // no cartridge (DragonDOS where built in), reset
        while (HW_CART & 1) ;
    }
    con_puts("eject ");
    con_puts(slot_key[s]);
    con_putc('\n');
    mslot[s].path[0] = mslot[s].name[0] = 0;
    media_msg = "Ejected";
    if (save) cfg_save();
}

void media_rewind(void)
{
    if (!mslot[M_TAPE].path[0]) return;
    if (ctrl & 0x10) tape_unseen = 1;
    set_ctrl(ctrl & ~0x10u);
    tape_pend = 1;                              // present again once the core has seen it go
    media_msg = "Tape rewound";
}

int media_mount(int s, const char *path, const char *name, int save)
{
    static uint8_t hd[12];
    int h, ro = 0;
    if ((h = bd_open(path, BD_READ | BD_WRITE)) < 0) { ro = 1; h = bd_open(path, BD_READ); }
    if (h < 0) { media_msg = "Cannot open file"; return -1; }
    uint32_t n = bd_size(h);
    const char *err = 0;
    if (s < 4) {
        if (n >= 12 && bd_read(h, 0, hd, 12) == 12 && hd[0] == 'd' && hd[1] == 'k') {
            if (hd[10] & 1) ro = 1;             // VDK write protect flag
        } else if (n != 184320 && n != 368640 && n != 737280) err = "Unknown disk image size";
        if (n > DRV_MAX) err = "Disk image too large";
    } else if (s == M_TAPE) {
        if (n > TAPE_MAX) err = "Tape image too large";
    } else if (n != 8192 && n != 16384) err = "Cartridge: 8 or 16 KiB only";
    if (!n && !err) err = "Empty file";
    if (err) { bd_close(h); media_msg = err; return -1; }

    if (s != M_CART) media_eject(s, 0);         // (a cartridge is simply replaced)
    uint32_t base = s < 4 ? SLOT_DRV(s) : s == M_TAPE ? SLOT_TAPE : SLOT_CART;
    if (load(h, base, n) || (s == M_CART && n == 8192 && load(h, base + 8192, n))) err = "Read error";
    bd_close(h);
    if (err) { media_msg = err; return -1; }

    if (s < 4) {
        uint32_t b0 = base >> 8, b1 = (base + n - 1) >> 8;
        for (uint32_t w = b0 >> 5; w <= b1 >> 5; w++) MR_DIRTY(w) = ~0u;   // nothing to write back yet
        MR_BASE(s) = base;
        MR_SIZE(s) = n;
        set_ctrl(ctrl | 1u << s | (uint32_t)ro << (8 + s));
        uint32_t t0 = HW_TIMER;                  // header decode: STAT inserted or bad
        while (!(MR_STAT & 0x101u << s) && HW_TIMER - t0 < TIMER_HZ / 10) ;
        if (MR_STAT & 0x100u << s) {
            set_ctrl(ctrl & ~(0x101u << s));
            media_msg = "Not a loadable disk image";
            return -1;
        }
        media_msg = MR_STAT & 1u << s ? "Disk inserted" : "Disk set (no DragonDOS)";
    } else if (s == M_TAPE) {
        MR_BASE(4) = base;
        MR_SIZE(4) = n;
        if (tape_unseen) tape_pend = 1; else set_ctrl(ctrl | 0x10);
        media_msg = "Tape inserted";
    } else {
        HW_CARTBASE = base;
        HW_CART = 3;                            // ROM cartridge, reset
        while (HW_CART & 1) ;
        media_msg = "Cartridge loaded, reset";
    }
    strncpy(mslot[s].path, path, sizeof mslot[s].path - 1);
    strncpy(mslot[s].name, name, sizeof mslot[s].name - 1);
    mslot[s].size = n;
    mslot[s].ro = ro;
    con_puts("mount ");
    con_puts(slot_key[s]);
    con_putc(' ');
    con_puts(path);
    con_puts(ro ? " ro\n" : "\n");
    if (save) cfg_save();
    return 0;
}
