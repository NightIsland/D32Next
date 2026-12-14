/* work.h - stage 4, the work (docs/investigations/installer-c.md, "Memory plan for stage 4"): unzip, inflate and the
   install steps, in page 81 (the unpack page).  The state is a struct in that page at constant addresses, like
   winmap.h's struct win; on the host it is a plain array.  GPLv3. */
#ifndef WORK_H
#define WORK_H
#include <stdint.h>
#include "flow.h"
#ifdef __Z88DK
#include <stddef.h>
#include <arch/zxn/esxdos.h>
#endif

/* what main hands over: a copy of the choices, the versions found (for the journal header), the package names */
struct order {
    struct choice ch;
    char old[2][14];            /* the version each core has now ("-" = none), for the journal header */
    char ver[8];                /* this installer's version */
    char zip[2][32];            /* the package file names (beside INSTALL.NEX) */
};

#define UBUF 1024               /* the staging buffer: recent output, the file write buffer, scratch between members */
#define UINB 512                /* the zip's input buffer */

struct uwin {
    unsigned char crctab[1024];     /* crc_zxn.asm builds it on the first call (it must stay at 0x6000, zero at start) */
    char jrec[21], jpa[80], jpb[48];/* the journal block: the same offsets as in struct win (winmap.h) */
#ifdef __Z88DK
    struct esx_stat jst;
    struct esx_dirent jde;
#endif
    unsigned lc[16], ls[288], dc[16], ds[30];   /* Huffman tables: counts and symbols of the literal/length and distance codes */
    unsigned char lens[320];        /* code lengths while a table is built */
    unsigned char inb[UINB];
    unsigned char buf[UBUF];
    struct order ord;
    char nm[80], p1[80], p2[80], p3[80]; /* the zip entry's name; three paths */
    uint32_t crc, done, total, ecrc, esz, elho, cdpos, enext, msz;
    unsigned fill, wpos, inpos, incnt, emeth, nent, lastpct;
    int zh, oh;
    unsigned char bitbuf, bitcnt, full, err, brk, ln, row;
};

#ifdef __Z88DK
#define UW_PAGE 81
#define UW_FIRST_WINDOW 82       /* pages 82-85: the 32 KiB ring */
enum { UO_ord = offsetof(struct uwin, ord), UO_buf = offsetof(struct uwin, buf), UO_inb = offsetof(struct uwin, inb),
    UO_lc = offsetof(struct uwin, lc), UO_ls = offsetof(struct uwin, ls), UO_dc = offsetof(struct uwin, dc),
    UO_ds = offsetof(struct uwin, ds), UO_lens = offsetof(struct uwin, lens), UO_nm = offsetof(struct uwin, nm),
    UO_p1 = offsetof(struct uwin, p1), UO_p2 = offsetof(struct uwin, p2), UO_p3 = offsetof(struct uwin, p3), UO_crc = offsetof(struct uwin, crc),
    UO_done = offsetof(struct uwin, done), UO_total = offsetof(struct uwin, total), UO_ecrc = offsetof(struct uwin, ecrc),
    UO_esz = offsetof(struct uwin, esz), UO_elho = offsetof(struct uwin, elho), UO_cdpos = offsetof(struct uwin, cdpos),
    UO_enext = offsetof(struct uwin, enext), UO_msz = offsetof(struct uwin, msz), UO_fill = offsetof(struct uwin, fill),
    UO_wpos = offsetof(struct uwin, wpos), UO_inpos = offsetof(struct uwin, inpos), UO_incnt = offsetof(struct uwin, incnt),
    UO_emeth = offsetof(struct uwin, emeth), UO_nent = offsetof(struct uwin, nent), UO_lastpct = offsetof(struct uwin, lastpct),
    UO_zh = offsetof(struct uwin, zh), UO_oh = offsetof(struct uwin, oh), UO_bitbuf = offsetof(struct uwin, bitbuf),
    UO_bitcnt = offsetof(struct uwin, bitcnt), UO_full = offsetof(struct uwin, full), UO_err = offsetof(struct uwin, err),
    UO_brk = offsetof(struct uwin, brk), UO_ln = offsetof(struct uwin, ln), UO_row = offsetof(struct uwin, row) };
#define UW_AT(m) (0x6000 + UO_##m)
typedef char uwin_fits[sizeof(struct uwin) <= 6144 ? 1 : -1];     /* the rest of the 8 KiB page is code */
#else
extern struct uwin umem;
#define UW_AT(m) (&umem.m)
#endif

/* member m as a value of type t / as a byte pointer */
#define UWV(t, m) (*(t *)UW_AT(m))
#define UWP(m) ((unsigned char *)UW_AT(m))

/* the work: 0 = W_OK, W_BREAK_YES (the user stopped it; the caller undoes), W_FAILURE (the caller undoes).  Page 81 code
   (called with page 81 in slot 3); the order is in UW_AT(ord) */
int work_run(void);

/* provided by main (the host test has its own) */
/* ask "Stop, and put the old core back?": 1 = Yes (nothing else is done), 0 = No (the screen is redrawn) */
int work_ask(void);
/* put (1) buf[0..n) into the 32 KiB ring at wpos, or get (0) n bytes from the ring at wpos into buf; the ring wraps */
void win_move(int put, unsigned wpos, unsigned char *buf, unsigned n);
extern unsigned char wline;     /* lines of screen 4 that are done (main redraws them after a No) */
#endif
