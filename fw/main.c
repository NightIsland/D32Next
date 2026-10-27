// main.c - D32Next helper firmware (M5a): mounts both SD cards, runs the OSD
// media browser while the menu is open (hotkey F11 / NMI+M in hardware), and
// on testbench request (HW_TEST) a FatFs write test and an SRAM window test.
#include "hw.h"
#include "board_cfg.h"
#include "blockdev.h"
#include "menu.h"
#include "con.h"
#include <string.h>

const struct board_vol board_vols[BOARD_VOLUMES] = BOARD_VOL_TABLE;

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
    default: return K_NONE;
    }
}
static int mem_key(int i)
{
    switch (i) {
    case 41: return K_UP;                          // extended UP
    case 55: return K_DOWN;
    case 30: case 53: return K_ENTER;              // ENTER, RIGHT
    case 52: case 54: return K_BACK;               // DELETE, LEFT
    case 46: return K_ESC;                         // BREAK
    default: return K_NONE;
    }
}

static int next_key(void)
{
    static int e0, f0;
    uint32_t ev = HW_KBD;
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

// ---- testbench requests ----------------------------------------------------

#define WT_PATH "1:/A long-named directory with spaces/Written by D32Next.txt"
#define WT_LINES 100
static void wt_line(char *b, int i)            // 32 bytes
{
    memcpy(b, "D32Next FatFs write test, #000\r\n", 32);
    b[27] = '0' + i / 100; b[28] = '0' + i / 10 % 10; b[29] = '0' + i % 10;
}

static void write_test(void)
{
    static char buf[WT_LINES * 32], rd[WT_LINES * 32];
    for (int i = 0; i < WT_LINES; i++) wt_line(buf + 32 * i, i);
    const char *r = "ok";
    int h = bd_open(WT_PATH, BD_CREATE | BD_WRITE);
    if (h < 0) r = "create failed";
    else {
        for (uint32_t o = 0; o < sizeof buf; o += 700) {     // uneven chunks across sectors
            uint32_t n = sizeof buf - o < 700 ? sizeof buf - o : 700;
            if (bd_write(h, o, buf + o, n) != (int)n) r = "write failed";
        }
        if (bd_close(h)) r = "close failed";
        h = bd_open(WT_PATH, BD_READ);
        if (h < 0) r = "reopen failed";
        else {
            if (bd_size(h) != sizeof buf) r = "size differs";
            if (bd_read(h, 0, rd, sizeof rd) != (int)sizeof rd || memcmp(buf, rd, sizeof buf)) r = "read back differs";
            bd_close(h);
        }
    }
    con_puts("wrtest: ");
    con_puts(r);
    con_putc(' ');
    con_dec(sizeof buf);
    con_putc('\n');
}

// SRAM window: byte, halfword and word stores and loads at 2 MiB (page 128,
// unused by the board) -> the testbench checks the SRAM model too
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

int main(void)
{
    con_puts("D32Next helper firmware\n");
    for (int v = 0; v < BOARD_VOLUMES; v++) {
        int m = bd_mount(v) == 0;
        menu_set_mounted(v, m);
        con_puts("vol ");
        con_dec(v);
        con_puts(" (");
        con_puts(board_vols[v].label);
        con_puts(", CS");
        con_dec(board_vols[v].cs);
        con_puts(m ? "): mounted\n" : "): no card\n");
    }
    uint32_t t = HW_TEST;
    if (t & 1) write_test();
    if (t & 2) sram_test();
    con_puts("ready\n");
    int was = 0;
    for (;;) {
        int open = HW_MENU & 1;
        if (open != was) {
            was = open;
            if (!open) { con_puts("menu closed\n"); continue; }
            while (HW_KBD & KEV_VALID) ;           // drop stale events
            menu_open();
        }
        if (!open) continue;
        int k = next_key();
        if (k == K_ESC) HW_MENU = 0;
        else if (k) menu_key(k);
    }
}
