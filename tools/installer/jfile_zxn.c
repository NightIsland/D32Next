/* jfile_zxn.c - the journal's file layer on the Next (esxDOS calls, as in main.c). GPLv3. */
#include <string.h>
#include <errno.h>
#include <arch/zxn/esxdos.h>
#include "journal.h"

#include "winmap.h"
#ifdef TEST
unsigned jf_failat;             /* TEST scenarios: failat=N: the Nth changing operation fails (failall=1: every one after it, so an undo fails too) */
unsigned char jf_failall;
static unsigned nops;
#define FAULT() (jf_failat && (++nops == jf_failat || (jf_failall && nops > jf_failat)))
#else
#define FAULT() 0
#endif
#define st (*(struct esx_stat *)WIN_AT(jst))
#define de (*(struct esx_dirent *)WIN_AT(jde))

int jf_open(const char *path, int mode)
{
    unsigned char h;

    errno = 0;
    if ((mode & 8) && FAULT()) return -1;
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
    if (FAULT()) return -1;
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
    unsigned char h;

    errno = 0;
    esx_f_stat(path, &st);
    if (!errno) return 1;
    errno = 0;
    h = esx_f_opendir(path);            /* (the JNext stub's f_stat does not know folders) */
    if (errno) return 0;
    esx_f_close(h);
    return 1;
}

long jf_size(int h)
{
    esx_f_fstat(h, &st);
    return st.size;
}

int jf_cwd(char *d)
{
    static char *b, *p;

    b = (char *)WIN_AT(iobuf);
    errno = 0;
    esx_f_getcwd(b);
    if (errno) return -1;
    if (b[1] == ':') { d[0] = b[0]; p = b + 2; }
    else { d[0] = 'A' + (esx_m_getdrv() >> 3); p = b; }
    if (*p == '/') p++;
    if (strlen(p) > 60) return -1;
    d[1] = ':'; d[2] = '/';
    strcpy(d + 3, p);
    p = d + strlen(d) - 1;
    if (p > d + 2 && *p == '/') *p = 0;
    return 0;
}

/* not an opendir of "D:/": with no D: mapped, NextZXOS's F_OPENDIR does not return to the caller (KS3: reset to the welcome
   screen).  M_GETSETDRV fails with carry instead; the default drive is put back. */
static unsigned char od, none;

int jf_hasd(void)
{
#asm
    xor a                   ; the default drive
    rst 8
    defb $89
    ld  (_od),a
    ld  a,25                ; set the default drive to D: (bits 7..3 = 3, bit 0 so that A is not 0)
    rst 8
    defb $89
    sbc a,a                 ; carry = no D:
    ld  (_none),a
    ld  a,(_od)
    or  1
    rst 8
    defb $89
#endasm
    return !none;
}

int jf_dopen(const char *dir)
{
    unsigned char h;

    errno = 0;
    h = esx_f_opendir(dir);
    return errno ? -1 : h;
}

int jf_dnext(int h, char *name, int *isdir)
{
    while (esx_f_readdir(h, &de)) {
        if (de.name[0] == '.' && de.name[1] <= '.') continue;     /* . and .. */
        strncpy(name, de.name, 13);
        name[13] = 0;
        *isdir = de.attr & ESX_DIR_A_DIR ? 1 : 0;
        return 1;
    }
    return 0;
}

void jf_dclose(int h) { esx_f_close(h); }

int jf_first(const char *dir, char *name, int *isdir)
{
    int h = jf_dopen(dir), r;

    if (h < 0) return -1;
    r = jf_dnext(h, name, isdir);
    jf_dclose(h);
    return r;
}

int jf_rename(const char *from, const char *to) { if (FAULT()) return -1; errno = 0; esx_f_rename(from, to); return errno ? -1 : 0; }
int jf_unlink(const char *path) { if (FAULT()) return -1; errno = 0; esx_f_unlink(path); return errno ? -1 : 0; }
int jf_mkdir(const char *path) { if (FAULT()) return -1; errno = 0; esx_f_mkdir(path); return errno ? -1 : 0; }
int jf_rmdir(const char *path) { if (FAULT()) return -1; errno = 0; esx_f_rmdir(path); return errno ? -1 : 0; }
