/* jfile_zxn.c - the journal's file layer on the Next (esxDOS calls, as in main.c). GPLv3. */
#include <string.h>
#include <errno.h>
#include <arch/zxn/esxdos.h>
#include "journal.h"

#include "winmap.h"
#define st (W->jst)
#define de (W->jde)

int jf_open(const char *path, int mode)
{
    unsigned char h;

    errno = 0;
    h = esx_f_open(path, mode);
    if (errno) return -1;
    if (mode & 8) {
        esx_f_fstat(h, &st);
        esx_f_seek(h, st.size, ESX_SEEK_SET);
    }
    return h;
}

int jf_read(int h, void *buf, unsigned n) { return esx_f_read(h, buf, n); }

int jf_write(int h, const void *buf, unsigned n)
{
    errno = 0;
    return esx_f_write(h, (void *)buf, n) == n && !errno ? 0 : -1;
}

int jf_seek(int h, long pos)
{
    errno = 0;
    esx_f_seek(h, pos, ESX_SEEK_SET);
    return errno ? -1 : 0;
}

void jf_close(int h) { esx_f_close(h); }

int jf_exists(const char *path)
{
    errno = 0;
    esx_f_stat(path, &st);
    return !errno;
}

int jf_first(const char *dir, char *name, int *isdir)
{
    unsigned char h;
    int r = 0;

    errno = 0;
    h = esx_f_opendir(dir);
    if (errno) return -1;
    while (!r && esx_f_readdir(h, &de)) {
        if (de.name[0] == '.' && de.name[1] <= '.') continue;     /* . and .. */
        strncpy(name, de.name, 30);
        name[30] = 0;
        *isdir = de.attr & ESX_DIR_A_DIR ? 1 : 0;
        r = 1;
    }
    esx_f_close(h);
    return r;
}

int jf_rename(const char *from, const char *to) { errno = 0; esx_f_rename(from, to); return errno ? -1 : 0; }
int jf_unlink(const char *path) { errno = 0; esx_f_unlink(path); return errno ? -1 : 0; }
int jf_mkdir(const char *path) { errno = 0; esx_f_mkdir(path); return errno ? -1 : 0; }
int jf_rmdir(const char *path) { errno = 0; esx_f_rmdir(path); return errno ? -1 : 0; }
