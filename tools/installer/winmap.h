/* winmap.h - the work page (docs/investigations/installer-c.md, "Memory map"): the big buffers in one 8 KiB
   page that the Next build maps into slot 3 (0x6000); on the host it is a plain array. GPLv3. */
#ifndef WINMAP_H
#define WINMAP_H
#include "flow.h"
#include "chooser.h"
#ifdef __Z88DK
#include <arch/zxn/esxdos.h>
#endif

#define IOBUF 2048

struct win {
    unsigned char crctab[1024];     /* crc_zxn.asm: at 0x6000, page aligned */
    char jrec[21], jpa[80], jpb[48];/* journal.c: a record, two paths (the journal block: the same offsets in work.h's struct uwin) */
#ifdef __Z88DK
    struct esx_stat jst;            /* jfile_zxn.c */
    struct esx_dirent jde;
#endif
    struct view v;                  /* the screen being shown */
    struct inputs in;               /* main.c: the check results (flow.h) */
    struct flow f;                  /* main.c: the screens' state */
    struct choice ch;               /* the user's choices (flow.h): C7's ROM sources, then the choice screens' */
    struct chooser cs;              /* chooser.c: the file chooser's state */
    unsigned char iobuf[IOBUF];      /* file reads: CRC, zip directory, ROM tests */
    char path[72], line[40], pcts[40]; /* main.c: path being built, a name, the progress line */
#ifdef __Z88DK
    struct esx_stat st, sf;         /* main.c */
    struct esx_dirent de;
#endif
};

#ifdef __Z88DK
#include <stddef.h>
#define WIN_PAGE 80                 /* 16 KiB bank 40 of win.asm = pages 80 and 81 */
#define WIN_CODE 0x1650             /* the C files' code in section PAGE_80 follows struct win from here (win.asm: keep equal) */
/* struct win is at 6000 in slot 3: win_mem is an absolute symbol (win.asm).  Not "0x6000 + offset" as a constant: sccz80
   folds a subscript or a dereference of such a pointer constant into the constant itself (no load) */
extern struct win win_mem;
enum { WO_crctab = offsetof(struct win, crctab), WO_v = offsetof(struct win, v), WO_in = offsetof(struct win, in),
    WO_f = offsetof(struct win, f), WO_ch = offsetof(struct win, ch), WO_cs = offsetof(struct win, cs),
    WO_iobuf = offsetof(struct win, iobuf), WO_jrec = offsetof(struct win, jrec), WO_jpa = offsetof(struct win, jpa),
    WO_jpb = offsetof(struct win, jpb), WO_path = offsetof(struct win, path), WO_line = offsetof(struct win, line),
    WO_pcts = offsetof(struct win, pcts), WO_st = offsetof(struct win, st), WO_sf = offsetof(struct win, sf),
    WO_jst = offsetof(struct win, jst), WO_de = offsetof(struct win, de), WO_jde = offsetof(struct win, jde) };
#define WIN_AT(m) ((void *)((char *)&win_mem + WO_##m))     /* (the enumerators: a macro named like the member, as in main.c, must not be expanded) */
typedef char win_fits[sizeof(struct win) <= WIN_CODE ? 1 : -1];
#else
extern struct win win_mem;
#define WIN_AT(m) (&win_mem.m)
typedef char win_fits[sizeof(struct win) <= 8192 ? 1 : -1];
#endif
#endif
