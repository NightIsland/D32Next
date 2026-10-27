// board_cfg.h - KS3 board choices for the helper firmware (docs/MEDIA.md)
#pragma once

// FatFs volume -> SD chip select -> label.  Which CS is the internal and
// which the external slot is not yet known for the KS3 (the Next core can
// swap them, NR 0x0A bit 5); change only this table once it is.
#define BOARD_VOLUMES 2
#define BOARD_VOL_TABLE { \
    { 0, "Internal" },    /* volume 0: CS0 */ \
    { 1, "External" },    /* volume 1: CS1 */ \
}
#define BOARD_START_VOL 1
struct board_vol { int cs; const char *label; };
extern const struct board_vol board_vols[BOARD_VOLUMES];   // main.c          // the menu starts on the external card

// SPI SCLK half period - 1 in clk_sys clks (28.4375 MHz)
#define SD_DIV_SLOW 35             // 395 kHz for card initialisation
#define SD_DIV_FAST 1              // 7.1 MHz (0 = 14.2 MHz)

// Menu hotkeys are in hardware (F11, NMI+M); see rtl/board/helper/helper.v.
