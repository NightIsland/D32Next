// sd.h - SD card block driver, SPI mode (SDSC v1/v2 and SDHC/SDXC)
#pragma once
#include <stdint.h>

int  sd_init(int cs);                                     // 0 = ready
int  sd_read(int cs, uint32_t lba, uint8_t *buf, uint32_t n);
int  sd_write(int cs, uint32_t lba, const uint8_t *buf, uint32_t n);
int  sd_sync(int cs);
int  sd_ready(int cs);                                    // initialised

#define HOLD_CAP (TIMER_HZ / 2 * 3)                       // 1.5 s: the longest the core waits for the card (M5d)
extern uint32_t hold_t0;                                  // main.c: HW_TIMER | 1 while the core waits, else 0
