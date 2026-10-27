// media.h - media manager: disk images on drives 1-4, a tape, a cartridge;
// images live whole in SRAM (region map in media.c and docs/BOARD.md), the
// core reads/writes them there (dragon_core mr_* registers); disk writes go
// back to the image file on the SD card (write-back), the last mounts are
// kept in the settings file (BOARD_CFG_PATH).
#pragma once
#include <stdint.h>

enum { M_DRV1, M_DRV2, M_DRV3, M_DRV4, M_TAPE, M_CART, M_SLOTS };

struct mslot {
    char path[128];         // "<vol>:/SFN/SFN" (opens the file), "" = empty
    char name[32];          // long name, shown in the menu
    uint32_t size;
    uint8_t ro;             // never written back (read-only file / VDK flag)
};
extern struct mslot mslot[M_SLOTS];
extern const char *media_msg;          // result of the last mount/eject (for the menu)

void media_init(void);                 // remount from the settings file
int  media_mount(int s, const char *path, const char *name, int save);   // 0 = ok
void media_eject(int s, int save);
void media_rewind(void);
void media_poll(void);                 // write-back, deferred tape insertion, reboot
void media_flush_all(void);
