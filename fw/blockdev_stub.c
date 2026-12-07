// blockdev_stub.c - stand-in for blockdev_fatfs.c while the FatFs source is
// not in fw/fatfs/: mounts a card if it initialises and sector 0 ends in
// 55 AA, lists a fixed placeholder, opens nothing.
#include "blockdev.h"
#include "board_cfg.h"
#include "sd.h"

static uint8_t sec[512];

int bd_mount(int vol, int now)
{
    (void)now;
    int cs = board_vols[vol].cs;
    return sd_init(cs) == 0 && sd_read(cs, 0, sec, 1) == 0 && sec[510] == 0x55 && sec[511] == 0xaa ? 0 : -1;
}
int bd_open(const char *path, int mode) { (void)path; (void)mode; return -1; }
int bd_read(int h, uint32_t ofs, void *buf, uint32_t n) { (void)h; (void)ofs; (void)buf; (void)n; return -1; }
int bd_write(int h, uint32_t ofs, const void *buf, uint32_t n) { (void)h; (void)ofs; (void)buf; (void)n; return -1; }
uint32_t bd_size(int h) { (void)h; return 0; }
int bd_close(int h) { (void)h; return -1; }
int bd_mkdir(const char *path) { (void)path; return -1; }
int bd_list(const char *dir, bd_list_cb cb, void *ctx)
{
    (void)dir;
    if (cb) cb(ctx, "(no FatFs in this build)", "X", 0, 0);
    return 1;
}
