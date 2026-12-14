/* work.h - stage 4, the work (docs/investigations/installer-c.md, "Memory plan for stage 4"): two code pages and a window.
   Page 81, the unzip page (unzip.c): the inflate, the unzip of a package or of one member, the CRC-32 check.
   Page 82, the steps page (steps.c): the journal, the moves, the ROM copies, d32next.cfg, the order of the steps.
   Each has its state as a struct at constant addresses from 0x6000 (like winmap.h's struct win); both keep the esxDOS and
   journal buffers at the same offsets as struct win, so jfile_zxn.c and journal.c work with any of the three mapped.
   On the host the structs are plain arrays.  GPLv3. */
#ifndef WORK_H
#define WORK_H
#include <stdint.h>
#include "flow.h"
#include "winmap.h"

/* what main hands over to the steps page: a copy of the choices, then 5 strings: the old version of each core ("-" = none:
   the journal header), this installer's version, the two package file names */
struct order {
    struct choice ch;
    char str[5][32];
};

#define UBUF 768                /* page 81's staging buffer: recent output, the file write buffer, scratch between members */
#define UINB 256                /* the zip's input buffer */
#define SBUF 1024               /* page 82's buffer: d32next.cfg's new text, the ROM copy */
#define SINB 512                /* d32next.cfg as it is */

/* page 81.  buf comes first (it fills the place of struct win's CRC table); jst/jde at the offsets of struct win */
struct ustate {
    unsigned char buf[UBUF];
    unsigned char inb[UINB];
    char zip[32], dest[48];                     /* the command: the package or zip, and where a member goes */
    uint32_t crc, done, total, ecrc, esz, elho, cdpos, enext, msz;
    unsigned fill, wpos, inpos, incnt, emeth, nent, lastpct, member;
    int zh, oh;
    unsigned char bitbuf, bitcnt, full, err, brk, core;
#ifdef __Z88DK
    char pad[7];
    struct esx_stat jst;
    struct esx_dirent jde;
#endif
    unsigned lc[16], ls[288], dc[16], ds[30];   /* Huffman tables: counts and symbols of the literal/length and distance codes */
    unsigned char lens[320];                    /* code lengths while a table is built */
    char nm[80], p1[80], p2[80];                /* the zip entry's name; two paths */
};

/* page 82.  buf fills the place of the CRC table; the journal block follows at struct win's offsets */
struct sstate {
    unsigned char buf[SBUF];
    char jrec[21], jpa[80], jpb[48];
#ifdef __Z88DK
    struct esx_stat jst;
    struct esx_dirent jde;
#endif
    struct order ord;
    unsigned char inb[SINB];
    char p1[80], p2[80], p3[80];
    unsigned o;                                 /* roms(): the length of the new d32next.cfg text in buf */
    unsigned char brk;
};

#ifdef __Z88DK
#define U_PAGE 81
#define S_PAGE 82
#define W_FIRST 83              /* pages 83-86: the 32 KiB ring */
#define U_CODE 0xA00           /* work code in section PAGE_81 / PAGE_82 follows the struct from here (win.asm: keep equal) */
#define S_CODE 0xA00
#define OFF(s, m) offsetof(struct s, m)
enum { UO_buf = 0, UO_zip = OFF(ustate, zip), UO_dest = OFF(ustate, dest), UO_crc = OFF(ustate, crc), UO_done = OFF(ustate, done),
    UO_total = OFF(ustate, total), UO_ecrc = OFF(ustate, ecrc), UO_esz = OFF(ustate, esz), UO_elho = OFF(ustate, elho),
    UO_cdpos = OFF(ustate, cdpos), UO_enext = OFF(ustate, enext), UO_msz = OFF(ustate, msz), UO_fill = OFF(ustate, fill),
    UO_wpos = OFF(ustate, wpos), UO_inpos = OFF(ustate, inpos), UO_incnt = OFF(ustate, incnt), UO_emeth = OFF(ustate, emeth),
    UO_nent = OFF(ustate, nent), UO_lastpct = OFF(ustate, lastpct), UO_member = OFF(ustate, member), UO_zh = OFF(ustate, zh),
    UO_oh = OFF(ustate, oh), UO_bitbuf = OFF(ustate, bitbuf), UO_bitcnt = OFF(ustate, bitcnt), UO_full = OFF(ustate, full),
    UO_err = OFF(ustate, err), UO_brk = OFF(ustate, brk), UO_core = OFF(ustate, core), UO_lc = OFF(ustate, lc),
    UO_ls = OFF(ustate, ls), UO_dc = OFF(ustate, dc), UO_ds = OFF(ustate, ds), UO_lens = OFF(ustate, lens),
    UO_inb = OFF(ustate, inb), UO_nm = OFF(ustate, nm), UO_p1 = OFF(ustate, p1), UO_p2 = OFF(ustate, p2),
    SO_buf = 0, SO_ord = OFF(sstate, ord), SO_inb = OFF(sstate, inb), SO_p1 = OFF(sstate, p1), SO_p2 = OFF(sstate, p2),
    SO_p3 = OFF(sstate, p3), SO_o = OFF(sstate, o), SO_brk = OFF(sstate, brk) };
#define UA_AT(m) (0x6000 + UO_##m)
#define SA_AT(m) (0x6000 + SO_##m)
enum { UJ_jst = OFF(ustate, jst), WJ_jst = OFF(win, jst), UJ_jde = OFF(ustate, jde), WJ_jde = OFF(win, jde),
    SJ_jrec = OFF(sstate, jrec), WJ_jrec = OFF(win, jrec), SJ_jde = OFF(sstate, jde), U_SIZE = sizeof(struct ustate), S_SIZE = sizeof(struct sstate) };
typedef char u_fits[U_SIZE <= U_CODE ? 1 : -1];
typedef char u_jst[UJ_jst == WJ_jst ? 1 : -1];
typedef char u_jde[UJ_jde == WJ_jde ? 1 : -1];
typedef char s_fits[S_SIZE <= S_CODE ? 1 : -1];
typedef char s_jrec[SJ_jrec == WJ_jrec ? 1 : -1];
typedef char s_jde[SJ_jde == WJ_jde ? 1 : -1];
#else
extern struct ustate umem_u;
extern struct sstate umem_s;
#define UA_AT(m) (&umem_u.m)
#define SA_AT(m) (&umem_s.m)
#endif

/* member m of the unzip / steps page as a value of type t */
#define UWV(t, m) (*(t *)UA_AT(m))
#define SWV(t, m) (*(t *)SA_AT(m))

/* the work (page 82 code, called with page 82 in slot 3; the order is in SA_AT(ord)): 0 = W_OK, W_BREAK_YES (the user
   stopped it; the caller undoes), W_FAILURE (the caller undoes) */
int work_run(void);
/* page 81: the command in its zip/dest/core/member: member = 0xFFFF: unpack the package zip of `core` (its manifest's files
   into new/<core>/); else extract the central directory entry `member` of zip to dest.  0, -1 (failed), -2 (BREAK, Yes) */
int uz_run(void);

/* provided by main (the host test has its own) */
/* the same command from page 82: copies the strings, maps page 81, runs uz_run, maps page 82 back */
int uz_call(int core, unsigned member, const char *zip, const char *dest);
/* ask "Stop, and put the old core back?": 1 = Yes (nothing else is done), 0 = No (the screen is redrawn); the page that was
   mapped stays mapped */
int work_ask(void);
/* put (1) buf[0..n) into the 32 KiB ring at wpos, or get (0) n bytes from the ring at wpos into buf; the ring wraps; page 81 only */
void win_move(int put, unsigned wpos, unsigned char *buf, unsigned n);
extern unsigned char wline;     /* lines of screen 4 that are done (main redraws them after a No; the percentage line is this one) */
#endif
