// board_cfg.h - KS3 board choices for the helper firmware (docs/MEDIA.md)
#pragma once

// FatFs volume -> SD chip select.  Which physical card is CS0 depends on
// the board and on the Next's SD swap (NR 0x0A bit 5), and the firmware's boot
// card (NextZXOS C:) may be either, so main() takes as home volume the first
// card with machines/<dragon|coco>/ (ROMs, settings, d32mon.bin) and labels
// it "C: boot card", the other "D: other card" (KS3 first hardware, ISSUES).
#define BOARD_VOLUMES 2
#define BOARD_VOL_TABLE { { 0, 0 }, { 1, 0 } }   // volume 0: CS0, volume 1: CS1
extern unsigned char coco;         // CoCo bitstream (HW_ROM ROM_COCO; media.c)
struct board_vol { int cs; const char *label; };
extern struct board_vol board_vols[BOARD_VOLUMES];   // main.c (labels set at start)

// SPI SCLK half period - 1 in clk_sys clks (28.4375 MHz)
#define SD_DIV_SLOW 35             // 395 kHz for card initialisation
#define SD_DIV_FAST 1              // 7.1 MHz (0 = 14.2 MHz)

// Menu hotkeys are in hardware (F11, NMI+M); see rtl/board/helper/helper.v.
