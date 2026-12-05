// main.c - D32Next helper firmware: mounts the boot card (C:), reads the
// settings (preloaded by the Next firmware), remounts the last media, runs the OSD media menu while it is open (hotkey F11
// / NMI+M in hardware) and the media manager's write-back at all times; on
// testbench request (HW_TEST) a FatFs write test and an SRAM window test.
// M11: loads the CPU debug monitor overlay (d32mon.bin, mon.h) into SRAM and
// runs it on F9 / NMI+9 (MENU [1]) or when the core stops at a breakpoint.
#include "hw.h"
#include "board_cfg.h"
#include "blockdev.h"
#include "menu.h"
#include "media.h"
#include "con.h"
#include "sd.h"
#include "mon.h"
#include "build_id.h"
#include <string.h>

struct board_vol board_vols[BOARD_VOLUMES] = BOARD_VOL_TABLE;   // [].cs: main() finds the boot card

// PS/2 set 2 (E0 prefix in bit 8) and membrane key index -> menu key
static int ps2_key(int c)
{
    switch (c) {
    case 0x175: case 0x75: return K_UP;          // Up, keypad 8
    case 0x172: case 0x72: return K_DOWN;
    case 0x17d: case 0x7d: return K_PGUP;
    case 0x17a: case 0x7a: return K_PGDN;
    case 0x5a: case 0x15a: case 0x174: return K_ENTER;   // Enter, keypad Enter, Right
    case 0x66: case 0x16b: case 0x171: return K_BACK;    // Backspace, Left, Delete
    case 0x76: return K_ESC;
    case 0x0d: return K_TAB;                     // Tab: the other card (browser)
    }
    static const uint8_t az[26] = { 0x1c, 0x32, 0x21, 0x23, 0x24, 0x2b, 0x34, 0x33, 0x43, 0x3b, 0x42, 0x4b, 0x3a,
                                    0x31, 0x44, 0x4d, 0x15, 0x2d, 0x1b, 0x2c, 0x3c, 0x2a, 0x1d, 0x22, 0x35, 0x1a };
    static const uint8_t dg[10] = { 0x45, 0x16, 0x1e, 0x26, 0x25, 0x2e, 0x36, 0x3d, 0x3e, 0x46 };
    for (int i = 0; i < 26; i++) if (c == az[i]) return K_CHR | ('A' + i);
    for (int i = 0; i < 10; i++) if (c == dg[i]) return K_CHR | ('0' + i);
    return K_NONE;
}
static int mem_key(int i)
{
    switch (i) {
    case 41: return K_UP;                          // extended UP
    case 55: return K_DOWN;
    case 30: case 53: return K_ENTER;              // ENTER, RIGHT
    case 52: case 54: return K_BACK;               // DELETE, LEFT
    case 46: return K_ESC;                         // BREAK
    case 40: return K_TAB;                         // EXTEND (the footers: Tab/EXTEND)
    }
    // membrane matrix index row * 5 + column (membrane.vhd): letters and digits
    static const char m[40] = "\0ZXCVASDFGQWERT1234509876POIUY\0LKJH\0\0MNB";
    return i < 40 && m[i] ? K_CHR | m[i] : K_NONE;
}

static int key_ev(uint32_t ev)                 // one HW_KBD event -> menu key
{
    static int e0, f0;
    if (!(ev & KEV_VALID)) return K_NONE;
    int t = (ev >> 8) & 3, c = ev & 0xff;
    if (t == KEV_MPRESS) return mem_key(c);
    if (t != KEV_PS2) return K_NONE;
    if (c == 0xe0 || c == 0xe1) { e0 = 1; return K_NONE; }
    if (c == 0xf0) { f0 = 1; return K_NONE; }
    int k = f0 ? K_NONE : ps2_key(c | e0 << 8);
    e0 = f0 = 0;
    return k;
}
static int next_key(void) { return key_ev(HW_KBD); }

// ---- M11: the CPU debug monitor overlay ---------------------------------------
static struct mon_api mon_api = { bd_open, bd_read, bd_write, bd_size, bd_close, media_poll,
                                  menu_show, menu_key, key_ev, con_puts, 0, 0 };
static int mon_ok;
#define MON_HDR ((const struct mon_hdr *)(SRAM + MON_BASE))
static void mon_load(void)
{
    char path[48];
    strcpy(path, ROM_DIR);
    strcat(path, "d32mon.bin");
    int h = bd_open(path, BD_READ);
    if (h >= 0) {
        uint32_t n = bd_size(h);
        mon_ok = n >= sizeof(struct mon_hdr) && n <= MON_MAX && bd_read(h, 0, (void *)(SRAM + MON_BASE), n) == (int)n &&
             MON_HDR->magic == MON_MAGIC && MON_HDR->id == BUILD_ID && MON_HDR->end <= 0x40000000u + MON_BASE + MON_MAX;
        bd_close(h);
    }
    con_puts(mon_ok ? "monitor: loaded\n" : h < 0 ? "monitor: not installed\n" : "monitor: wrong version\n");
    mon_api.coco = coco;
    mon_api.ntsc = coco && !(HW_ROM & ROM_COCOPAL);
}

// ---- testbench requests ----------------------------------------------------

#define WT_PATH "1:/A long-named directory with spaces/Written by D32Next.txt"
#define WT_SIZE  3200                          // 100 lines of 32 bytes
static char wt_byte(uint32_t i)
{
    static const char l[] = "D32Next FatFs write test, #000\r\n";
    uint32_t n = i / 32, c = i % 32;
    return c == 27 ? '0' + n / 100 : c == 28 ? '0' + n / 10 % 10 : c == 29 ? '0' + n % 10 : l[c];
}

static void write_test(void)
{
    char buf[700];                             // uneven chunks across sectors
    const char *r = "ok";
    int h = bd_open(WT_PATH, BD_CREATE | BD_WRITE);
    if (h < 0) r = "create failed";
    else {
        for (uint32_t o = 0; o < WT_SIZE; o += sizeof buf) {
            uint32_t n = WT_SIZE - o < sizeof buf ? WT_SIZE - o : sizeof buf;
            for (uint32_t i = 0; i < n; i++) buf[i] = wt_byte(o + i);
            if (bd_write(h, o, buf, n) != (int)n) r = "write failed";
        }
        if (bd_close(h)) r = "close failed";
        h = bd_open(WT_PATH, BD_READ);
        if (h < 0) r = "reopen failed";
        else {
            if (bd_size(h) != WT_SIZE) r = "size differs";
            for (uint32_t o = 0; o < WT_SIZE; o += sizeof buf) {
                uint32_t n = WT_SIZE - o < sizeof buf ? WT_SIZE - o : sizeof buf;
                if (bd_read(h, o, buf, n) != (int)n) r = "read failed";
                for (uint32_t i = 0; i < n; i++) if (buf[i] != wt_byte(o + i)) r = "read back differs";
            }
            bd_close(h);
        }
    }
    con_puts("wrtest: ");
    con_puts(r);
    con_putc(' ');
    con_dec(WT_SIZE);
    con_putc('\n');
}

// SRAM window: byte, halfword and word stores and loads at 2 MiB (page 128,
// drive 2's slot: run before any mount) -> the testbench checks the SRAM model too
static void sram_test(void)
{
    volatile uint8_t *b = SRAM + 0x200000;
    volatile uint16_t *h = (volatile uint16_t *)(SRAM + 0x200100);
    volatile uint32_t *w = (volatile uint32_t *)(SRAM + 0x200200);
    int bad = 0;
    for (int i = 0; i < 256; i++) b[i] = (uint8_t)(i * 7 + 3);
    for (int i = 0; i < 128; i++) h[i] = (uint16_t)(i * 0x1357 + 0x2468);
    for (int i = 0; i < 64; i++) w[i] = 0x01020304u * i ^ 0xa5c3e1f0u;
    for (int i = 0; i < 256; i++) bad += b[i] != (uint8_t)(i * 7 + 3);
    for (int i = 0; i < 128; i++) bad += h[i] != (uint16_t)(i * 0x1357 + 0x2468);
    for (int i = 0; i < 64; i++) bad += w[i] != (0x01020304u * i ^ 0xa5c3e1f0u);
    for (int i = 0; i < 256; i++) bad += ((volatile uint8_t *)w)[i] != (uint8_t)((0x01020304u * (i / 4) ^ 0xa5c3e1f0u) >> (8 * (i & 3)));
    con_puts("sramtest: ");
    con_puts(bad ? "FAIL " : "ok ");
    con_dec(bad);
    con_putc('\n');
}

// raw block write/read on the other card (D:), LBA 80000 (free space of
// the test image): the SD driver's CMD24/CMD17 path without FatFs
static void raw_test(void)
{
    uint8_t b[512];
    int bad = 0;
    bd_mount(1, 1);
    for (int i = 0; i < 512; i++) b[i] = (uint8_t)(i ^ 0x5a);
    if (sd_write(board_vols[1].cs, 80000, b, 1)) bad = -1;
    for (int i = 0; i < 512; i++) b[i] = 0;
    if (sd_read(board_vols[1].cs, 80000, b, 1)) bad = -1;
    for (int i = 0; i < 512 && bad >= 0; i++) bad += b[i] != (uint8_t)(i ^ 0x5a);
    con_puts(bad ? "rawtest: FAIL\n" : "rawtest: ok\n");
}

int main(void)
{
    // M5d: the core waits after the power-on load until media_init(0) has
    // read the ROM choice (d32next.cfg) and loaded the ROMs from C: one cold
    // start, already in that configuration.  With a known BASIC ROM already
    // in its page (kept in SRAM) sd.c starts the core anyway HOLD_CAP from
    // here (card slow: media_roms reloads later, docs/MEDIA.md M5d)
    while (HW_ROM & ROM_BUSY) ;
    memset(mslot, 0, M_SLOTS * sizeof mslot[0]);   // (in SRAM, kept over a core reboot)
    if ((coco = HW_ROM >> 6 & 1)) art_mode = HW_VIDEO & 3;   // M7: CoCo bitstream; the board's default artefacts (NTSC: on)
    if (rom_known(HW_ROMCRC, coco ? 7 : 0)) hold_t0 = HW_TIMER | 1;
    con_puts("D32Next helper firmware\n");
    strcpy(rom_dir, coco ? "0:/machines/coco/" : "0:/machines/dragon/");
    // the settings text for media_init, at SLOT_CFGT: the firmware's copy in
    // page 15 (core.cfg resource=d32next.cfg,15) if the config block's core
    // path (+32, "/MACHINES/<DIR>/") is this family's folder, else (the fb
    // builds) the file in that folder.  Page 15 is cleared as it is copied,
    // so a shorter file next time ends at a 0 (the text ends at any non-text byte)
    const char *cp = (const char *)(SRAM + 0x038020), *c = cp, *f = rom_dir + 2;
    char *tx = (char *)(SRAM + SLOT_CFGT), *e = scratch + 2;
    volatile uint8_t *p = SRAM + 0x03C000;
    while (*f && (*c | 0x20) == *f) c++, f++;
    int n = 0, pre = !*c && (!*f || !strcmp(f, "/")), sc[2] = { 0, 0 };
    while (pre && n < CFG_MAX - 1 && (p[n] == '\n' || p[n] == '\r' || (p[n] >= ' ' && p[n] < 127))) n++;
    // bootcard (1 Dec): C: (volume 0) is the card the Next booted from, as
    // NextZXOS names it; its SD CS depends on the Next core version (NR 0x0A
    // bit 5: CS1 on 3.03.03, CS0 on a tester's 3.02.04).  Each card scores 4
    // if its <core folder>/d32next.cfg is what the firmware preloaded (page 15
    // starts with it), 2 if core3.bit is there, 1 if it mounts; the higher
    // is C:, a tie CS1.  CS1 first: CS0 is not read when CS1 scores 7.
    strncpy(e, cp, 64); e[64] = 0; e += strlen(e);   // "<v>:/MACHINES/DRAGON/"
    for (int v = 0; v < 2 && sc[0] < 7; v++) {
        scratch[0] = '0' + v; scratch[1] = ':';
        if (bd_mount(v, 1)) continue;
        strcpy(e, "core3.bit");
        int h = bd_open(scratch, BD_READ);
        sc[v] = 1 + 2 * (h >= 0);
        if (h >= 0) bd_close(h);
        strcpy(e, "d32next.cfg");
        if (n && (h = bd_open(scratch, BD_READ)) >= 0) {
            int k = bd_size(h), i = 0;
            if (k <= n && bd_read(h, 0, tx, k) == k) while (i < k && tx[i] == p[i]) i++;
            sc[v] += 4 * (k && i == k);
            bd_close(h);
        }
    }
    if (sc[1] > sc[0]) board_vols[0].cs = 0, board_vols[1].cs = 1;
    con_puts("boot card: CS");
    con_dec(board_vols[0].cs);
    con_puts(" (CS1 ");
    con_dec(sc[0]);
    con_puts(", CS0 ");
    con_dec(sc[1]);
    con_puts(")\n");
    // romsimp: D: is mounted when it is first used (the menu, a saved medium on it)
    int m = bd_mount(0, 1) == 0;
    menu_set_mounted(0, m);
    bd_mount(1, 0);
    con_puts(m ? "C: mounted\n" : "C: no card\n");
    if (pre)
        for (int i = 0; i < n; i++) tx[i] = p[i], p[i] = 0;
    else {
        int h = bd_open(strcat(strcpy(scratch, rom_dir), "d32next.cfg"), BD_READ);
        if (h >= 0) { n = bd_read(h, 0, tx, CFG_MAX - 1); bd_close(h); }
        if (n < 0) n = 0;
    }
    tx[n] = 0;
    con_puts(pre ? "cfg: preloaded " : "cfg: read ");
    con_dec(n);
    con_putc('\n');
    media_init(0); hold_t0 = 0;                // the ROM choice first (the core waits)
    uint32_t t = HW_TEST;
    if (t & 1) write_test();
    if (t & 2) sram_test();
    if (t & 4) raw_test();
    media_init(1);
    mon_load();
    con_puts("ready\n");
    int was = 0;
    for (;;) {
        media_poll();
        if (fp_new && mon_ok) { fp_new = 0; fastfp = (MR(0x021) = MON_HDR->fastfp(&mon_api, fp_crc, rom_dir)) != 0; }   // M10.4 (media.c)
        uint32_t mn = HW_MENU;
        int open = mn & 1;
        // M11: F9 / NMI+9, or a stop at a breakpoint (DCTL [0]) with the menu closed
        if (!open && ((mn & 2) || (MR(0x080) & 1))) {
            if (mon_ok) MON_HDR->entry(&mon_api);
            else HW_MENU = mn & ~2u;
            continue;
        }
        if (open != was) {
            was = open;
            if (!open) { con_puts("menu closed\n"); continue; }
            while (HW_KBD & KEV_VALID) ;           // drop stale events
            menu_show();
        }
        if (!open) continue;
        int k = next_key();
        if (k == K_ESC) HW_MENU = 0;
        else if (k) menu_key(k);
    }
}
