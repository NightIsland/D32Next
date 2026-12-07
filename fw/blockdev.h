// blockdev.h - narrow file back-end interface of the media manager
// (docs/MEDIA.md).  Implemented over FatFs on the SD cards (blockdev_fatfs.c);
// a Pi Zero back end can implement the same calls over SPI later.  Paths are
// "<volume>:/dir/name" (volume = index into fw/board_cfg.h's table).
#pragma once
#include <stdint.h>

#define BD_READ   1
#define BD_WRITE  2         // open for writing too
#define BD_CREATE 4         // create, or truncate an existing file

typedef int (*bd_list_cb)(void *ctx, const char *name, const char *sfn, uint32_t size, int isdir);

int      bd_mount(int vol, int now);                            // 0 = mounted (now 0: on first use)
int      bd_open(const char *path, int mode);                   // handle >= 0, or -1
int      bd_read(int h, uint32_t ofs, void *buf, uint32_t n);   // bytes read, or -1
int      bd_write(int h, uint32_t ofs, const void *buf, uint32_t n);
uint32_t bd_size(int h);
int      bd_close(int h);                                       // flushes
// calls cb for each entry of dir (name: long name; sfn: a short name that
// opens the same entry); stops early if cb returns nonzero.  Entry count or -1.
// cb 0: only tests that dir exists (>= 0).
int      bd_list(const char *dir, bd_list_cb cb, void *ctx);
int      bd_mkdir(const char *path);                            // 0 = created or already there, else an error (snap3)
