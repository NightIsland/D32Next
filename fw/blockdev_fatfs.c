// blockdev_fatfs.c - blockdev.h over FatFs (two SD volumes)
#include "blockdev.h"
#include "board_cfg.h"
#include "ff.h"

#define BD_FILES 2
static FATFS fs[BOARD_VOLUMES];
static FIL   files[BD_FILES];
static uint8_t used[BD_FILES];

int bd_mount(int vol, int now)
{
    char p[3] = { (char)('0' + vol), ':', 0 };
    return f_mount(&fs[vol], p, now) == FR_OK ? 0 : -1;
}

int bd_mkdir(const char *path) { return f_mkdir(path) & ~FR_EXIST; }   // FR_EXIST (8): there already = 0

int bd_open(const char *path, int mode)
{
    for (int h = 0; h < BD_FILES; h++)
        if (!used[h]) {
            BYTE m = FA_READ | (mode & (BD_WRITE | BD_CREATE) ? FA_WRITE : 0) |
                     (mode & BD_CREATE ? FA_CREATE_ALWAYS : FA_OPEN_EXISTING);
            if (f_open(&files[h], path, m) != FR_OK) return -1;
            used[h] = 1;
            return h;
        }
    return -1;
}

int bd_read(int h, uint32_t ofs, void *buf, uint32_t n)
{
    UINT got;
    if (f_lseek(&files[h], ofs) != FR_OK || f_read(&files[h], buf, n, &got) != FR_OK) return -1;
    return (int)got;
}

int bd_write(int h, uint32_t ofs, const void *buf, uint32_t n)
{
    UINT put;
    if (f_lseek(&files[h], ofs) != FR_OK || f_write(&files[h], buf, n, &put) != FR_OK) return -1;
    return (int)put;
}

uint32_t bd_size(int h) { return f_size(&files[h]); }

int bd_close(int h)
{
    used[h] = 0;
    return f_close(&files[h]) == FR_OK ? 0 : -1;
}

__attribute__((noinline)) int bd_list(const char *dir, bd_list_cb cb, void *ctx)
{
    static DIR d;
    static FILINFO fi;
    int n = 0;
    if (f_opendir(&d, dir) != FR_OK) return -1;
    while (f_readdir(&d, &fi) == FR_OK && fi.fname[0]) {
        if (fi.fattrib & (AM_HID | AM_SYS)) continue;
        n++;
        if (!cb || cb(ctx, fi.fname, fi.altname[0] ? fi.altname : fi.fname, fi.fsize, (fi.fattrib & AM_DIR) != 0)) break;
    }
    f_closedir(&d);
    return n;
}
