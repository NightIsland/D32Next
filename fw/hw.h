// hw.h - D32Next helper SoC registers (rtl/board/helper/helper.v)
#pragma once
#include <stdint.h>

#define REG(o)      (*(volatile uint32_t *)(0x10000000u + (o)))
#define HW_CON      REG(0x00)   // W: console byte
#define HW_TIMER    REG(0x04)   // R: clk_sys counter
#define HW_SPI      REG(0x08)   // W: send byte; R: wait, byte received
#define HW_SPICTL   REG(0x0c)   // [1:0] CS asserted, [15:8] half period - 1
#define HW_KBD      REG(0x10)   // R: pop event, [31] valid [9:8] type [7:0] code
#define HW_MENU     REG(0x14)   // [0] menu open (OSD, keys, pause)
#define HW_PAUSE    REG(0x18)   // [0] pause request; R [1] core paused
#define HW_TEST     REG(0x1c)   // R: testbench request bits (0 on hardware)
#define HW_CART     REG(0x20)   // W [0] change cartridge, [1] ROM from CARTBASE; R [0] loading
#define HW_CARTBASE REG(0x24)
#define HW_REBOOT   REG(0x28)   // R [0] reboot requested; W [0] reboot now
#define HW_ROM      REG(0x2c)   // R ROM_* below; W [0] release the core, [1] reload ROMs + cold reset, [2] no DOS, [3] Dragon 64
#define HW_ROMCRC   REG(0x30)   // R CRC-32 of the BASIC ROM as loaded
#define HW_CARTCRC  REG(0x34)   // R CRC-32 of the 16 KiB cartridge port image (0 = none)
#define ROM_HOLD    1           // the core waits for the helper (power-on)
#define ROM_BUSY    2           // board loader busy
#define ROM_SA      4           // STANDALONE build: ROMs in the bitstream
#define ROM_DOS     8           // DragonDOS built in (DOS_LOAD)
#define ROM_NODOS   16          // no DOS chosen
#define ROM_D64     32          // the core is a Dragon 64 (M6)
#define ROM_COCO    64          // CoCo bitstream (M7): machines/coco, RS-DOS
#define ROM_COCOPAL 128         // ... a PAL CoCo
#define HW_VIDEO    REG(0x38)   // (M7) [1:0] artefact colours: 0 off, 1 KBRW, 2 KRBW
#define HW_TURBO    REG(0x3c)   // (M10.2) [2:0] CPU turbo: 0 1x, 1..4 = 2/4/8/16x; [3] fast media (M10.3)
#define HW_MMU      REG(0x40)   // (M9.2) [1:0] i-MMU-nity: 0 none, 1 512K, 2 2 MB (at the next cold reset)
#define HW_BECKER   REG(0x50)   // (P1) [0] Becker port on the DOS cartridge, to the Pi UART; [3:1] UART
                                // rate: 0..6 = 115200, 230400, 460800, 921600, 1M, 1.5M, 2M (P2)
#define BK_RATE     (3 << 1)    // 921600 baud
#define HW_OSD      REG(0x44)   // (M11) [0] 80 columns (two characters a cell word; reads 0 if the
                                // build has none), [1] frozen frame (FB builds, while stopped),
                                // [11:8] fg, [15:12] bg of the 80 columns; [1:0] cleared with MENU [0]

#define HW_XADC0    REG(0x48)   // (hwfix) R [15:0] die temperature, [31:16] VCCINT (XADC codes in [15:4])
#define HW_XADC1    REG(0x4c)   // R [15:0] VCCAUX, [31] readings valid (0 in sim: no XADC there)

// "FPGA 43.2 C, VCCINT 1.00 V, AUX 1.80 V" into b (>= 40 bytes) from the XADC
// codes (UG480: T = code * 503.975 / 4096 - 273.15, V = code * 3 / 4096, on
// the 12-bit code); 0 if there are no readings.  Menu (main screen) and monitor (io page).
static inline char *xadc_text(char *b)
{
    uint32_t a = HW_XADC0, x = HW_XADC1, v[3] = { (a >> 4 & 4095) * 503975u,   // 0.1 C, rounded (0 below freezing):
                                                 ((a >> 20) * 300u + 2048) >> 12, ((x >> 4 & 4095) * 300u + 2048) >> 12 };   // 10 mV
    if (!(x >> 31)) return 0;
    v[0] = v[0] > 1118617600u ? (v[0] - 1118617600u) / 409600u : 0;   // (code * 503.975 / 4096 - 273.15) * 10 + 0.5
    static const char l[] = "FPGA \0 C, VCCINT \0 V, AUX \0 V";
    const char *s = l;
    char *p = b;
    for (int i = 0; ; i++) {
        while (*s) *p++ = *s++;
        s++;
        if (i == 3) break;
        char d[8], *q = d + 8;               // the digits backwards, the point 1 (C) or 2 (V) from the right
        uint32_t n = v[i];
        int dp = i ? 2 : 1;
        do { *--q = '0' + n % 10; n /= 10; if (--dp == 0) *--q = '.'; } while (n || dp > -1);
        while (q < d + 8) *p++ = *q++;
    }
    *p = 0;
    return b;
}

// dragon_core media register port (map: dragon_core.v header)
#define MR(i)       (*(volatile uint32_t *)(0x30000000u + 4u * (i)))
#define MR_CTRL     MR(0x000)   // [3:0] drive present, [4] tape present, [11:8] drive wp
#define MR_STAT     MR(0x001)   // [3:0] drive inserted, [11:8] image not loadable, [15:12] grew
#define MR_GEOM(d)  MR(0x004 + (d))       // [7:0] cylinders [9:8] sides [10] split [11] grown
#define MR_BASE(m)  MR(0x010 + 2 * (m))   // m = 0..3 drives, 4 tape
#define MR_SIZE(m)  MR(0x011 + 2 * (m))
#define MR_DIRTY(w) MR(0x200 + (w))       // 256-byte SRAM blocks 32w..32w+31, W1C

#define KEV_VALID   0x80000000u
#define KEV_PS2     0
#define KEV_MPRESS  1
#define KEV_MREL    2

#define OSD_CELL    ((volatile uint32_t *)0x20000000u)   // 1024 cells, 40 x 24 used
#define SRAM        ((volatile uint8_t *)0x40000000u)    // 4 MiB window

#define TIMER_HZ    28437500u
