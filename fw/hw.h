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
#define HW_PAUSE    REG(0x18)   // [0] pause request
#define HW_TEST     REG(0x1c)   // R: testbench request bits (0 on hardware)
#define HW_DRV_CTL(i)  REG(0x40 + 16 * (i))   // [0] present [1] wp (write-only)
#define HW_DRV_BASE(i) REG(0x44 + 16 * (i))
#define HW_DRV_SIZE(i) REG(0x48 + 16 * (i))
#define HW_TAPE_CTL    REG(0x80)
#define HW_TAPE_BASE   REG(0x84)
#define HW_TAPE_SIZE   REG(0x88)
#define HW_CART_LOAD   REG(0x90)
#define HW_CART_BASE   REG(0x94)

#define KEV_VALID   0x80000000u
#define KEV_PS2     0
#define KEV_MPRESS  1
#define KEV_MREL    2

#define OSD_CELL    ((volatile uint32_t *)0x20000000u)   // 1024 cells, 40 x 24 used
#define SRAM        ((volatile uint8_t *)0x40000000u)    // 4 MiB window

#define TIMER_HZ    28437500u
