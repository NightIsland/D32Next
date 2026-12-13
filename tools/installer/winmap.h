/* winmap.h - the work page (docs/investigations/installer-c.md, "Memory map"): the big buffers in one 8 KiB
   page that the Next build maps into slot 3 (0x6000); on the host it is a plain array. GPLv3. */
#ifndef WINMAP_H
#define WINMAP_H
#include "flow.h"
#ifdef __Z88DK
#include <arch/zxn/esxdos.h>
#endif

struct win {
    unsigned char crctab[1024];     /* crc_zxn.asm: at 0x6000, page aligned */
    struct view v;                  /* the screen being shown */
    struct inputs in;               /* main.c: the check results (flow.h) */
    struct flow f;                  /* main.c: the screens' state */
    struct choice ch;               /* the user's choices (flow.h): C7's ROM sources, then the choice screens' */
    unsigned char iobuf[2048];      /* file reads: CRC, zip directory, ROM tests */
    char jrec[21], jpa[80], jpb[48];/* journal.c: a record, two paths */
    char path[72], line[40], pcts[40]; /* main.c: path being built, a name, the progress line */
#ifdef __Z88DK
    struct esx_stat st, sf, jst;    /* main.c, jfile_zxn.c */
    struct esx_dirent de, jde;
#endif
};

#ifdef __Z88DK
#define WIN_PAGE 80                 /* 16 KiB bank 40 of win.asm = pages 80 and 81 */
#define W ((struct win *)0x6000)
#else
extern struct win win_mem;
#define W (&win_mem)
#endif
typedef char win_fits[sizeof(struct win) <= 8192 ? 1 : -1];
#endif
