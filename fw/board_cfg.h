// board_cfg.h - KS3 board choices for the helper firmware (docs/MEDIA.md)
#pragma once

// FatFs volume -> SD chip select.  Volume 0 is the Next's boot card (C:):
// the boot ROM and TBBLUE.FW read only that card (port 0xE7 = 0xFE, no
// fallback), and on the KS3 it is CS1 (the issue 5 core's NR 0x0A bit 5
// swap; first hardware, docs/ISSUES.md 2026-11-20).  The core's folder,
// ROMs and settings are there; volume 1 (D:, CS0) is used only for what the
// user chooses on it (romsimp, 21 Nov: no searching).
#define BOARD_VOLUMES 2
#define BOARD_VOL_TABLE { { 1, "C: boot card" }, { 0, "D: other card" } }
extern unsigned char coco;         // CoCo bitstream (HW_ROM ROM_COCO; media.c)
struct board_vol { int cs; const char *label; };
extern const struct board_vol board_vols[BOARD_VOLUMES];

// SPI SCLK half period - 1 in clk_sys clks (28.4375 MHz)
#define SD_DIV_SLOW 35             // 395 kHz for card initialisation
#define SD_DIV_FAST 1              // 7.1 MHz (0 = 14.2 MHz)

// Menu hotkeys are in hardware (F11, NMI+M); see rtl/board/helper/helper.v.
