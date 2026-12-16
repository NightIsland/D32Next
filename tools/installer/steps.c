/* steps.c - page 82, the steps page: stage 4's order of work (docs/investigations/installer-c.md, "Screen 4: Work"): the
   journal, the moves into the core folder, the ROM copies, d32next.cfg.  The unzip is page 81 (unzip.c), reached
   through uz_call in main.  Plain C on the jf_* file layer (journal.h) and the journal.  GPLv3. */
#include <string.h>
#include <ctype.h>
#include "work.h"
#include "journal.h"
#include "ui.h"

#ifdef __Z88DK
#pragma codeseg PAGE_82
#pragma constseg PAGE_82
#endif

#define BUF ((unsigned char *)SA_AT(buf))
#define BUFC ((char *)SA_AT(buf))
#define INB ((unsigned char *)SA_AT(inb))
#define P1 ((char *)SA_AT(p1))
#define P2 ((char *)SA_AT(p2))
#define P3 ((char *)SA_AT(p3))
#define ORD (*(struct order *)SA_AT(ord))
#define OLD(c) ORD.str[c]
#define VER ORD.str[2]
#ifdef __Z88DK
extern const char *pkg_name[2];             /* main's (always mapped) */
#define ZIP(c) pkg_name[c]
#else
#define ZIP(c) ORD.str[3 + c]
#endif
extern unsigned dotm[2];                    /* main's (a host test's): 1 + the central directory entry of the zip's FIXCAS.DOT, 0 = none */
#define SO SWV(unsigned, o)
#define SBRK SWV(unsigned char, brk)

static const char *const cn[3] = { "dragon", "coco", "dot" };
static const char *const where[3] = { "C:/machines/", "C:/tmp/d32next/old/", "C:/tmp/d32next/new/" };
static const char *const ckey[R_COUNT] = { "rom", "d64rom1", "d64rom2", "dos", "rom", "ext", "dos" };

/* n characters (0: the whole strings) equal, ignoring case */
static int ieq(const char *a, const char *b, unsigned n)
{
    unsigned all = !n;

    while (all || n--) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) return 0;
        if (!*a) return 1;
        a++; b++;
    }
    return 1;
}

/* the path of name in the core folder (w = 0), old/ (1) or new/ (2); a blank name is the folder itself; core 2 is C:/dot (FIXCAS) */
static void pth(char *d, int w, int c, const char *name)
{
    if (c > 1 && !w) strcpy(d, "C:/dot");
    else { strcpy(d, where[w]); strcat(d, cn[c]); }
    if (*name) { strcat(d, "/"); strcat(d, name); }
}

/* BREAK: the question; -1 = the user said Yes (the work unwinds) */
static int poll(void)
{
    if (ui_key() == A_BREAK && work_ask()) { SBRK = 1; return -1; }
    return 0;
}

/* is name (a file; a folder if isd) named in the package's manifest, new/<core>/MANIFEST.TXT?  (the manifest itself is) */
static int listed(const char *name, int isd, int c)
{
    int h, n, nl = strlen(name);
    char *p;

    if (ieq(name, "MANIFEST.TXT", 0)) return 1;
    pth(P1, 2, c, "MANIFEST.TXT");
    h = jf_open(P1, JF_READ);
    if (h < 0) return 0;
    n = jf_read(h, BUF, SBUF - 1);
    jf_close(h);
    if (n <= 0) return 0;
    BUF[n] = 0;
    for (p = BUFC; *p; ) {
        if (ieq(p, name, nl) && p[nl] == (isd ? '/' : ' ')) return 1;
        while (*p && *p != '\n') p++;
        if (*p) p++;
    }
    return 0;
}

/* step 2: new/<core>/ into the core folder; what is there is moved aside first.  A folder (carts, disks, tapes)
   that the core folder does not have goes whole, with one add record; one it has is the user's and stays.
   Core 2: new/dot/FIXCAS into C:/dot (no manifest; C:/dot is made, journaled, when it is missing). */
static int install(int c)
{
    int h, i, k, got, isd, last;
    char nm[16];

    pth(P1, 0, c, "");
    if (!jf_exists(P1) && (j_log("dir", c, "") || jf_mkdir(P1))) return -1;
    for (last = 0, i = 0; last < 2; i++) {                     /* the manifest is moved last: the others are looked up in it */
        pth(P1, 2, c, "");
        h = jf_dopen(P1);
        if (h < 0) return -1;
        for (k = 0, got = 1; k <= i && got; k++) got = jf_dnext(h, nm, &isd);
        jf_dclose(h);
        if (!got) { last++; i = -1; continue; }
        if (ieq(nm, "MANIFEST.TXT", 0) != last) continue;
        if (poll()) return -1;
        pth(P1, 2, c, nm);
        pth(P2, 0, c, nm);
        if (c < 2 && !listed(nm, isd, c)) continue;
        pth(P1, 2, c, nm);
        if (jf_exists(P2) && (isd || ieq(nm, "d32next.cfg", 0))) continue;      /* the user's */
        if (jf_exists(P2)) {
            pth(P3, 1, c, nm);
            if (j_log("mv ", c, nm) || jf_rename(P2, P3)) return -1;
        }
        if (j_log("add", c, nm) || jf_rename(P1, P2)) return -1;
        i--;
    }
    return 0;
}

/* appends s to the new d32next.cfg text in buf (o = UBUF: it does not fit) */
static void emit(const char *s, unsigned n)
{
    if (SO + n >= SBUF) { SO = SBUF; return; }
    memcpy(BUF + SO, s, n);
    SO += n;
}

/* step 3 for one core: its ROMs copied (or unpacked from a zip) under their standard names and set in d32next.cfg */
static int roms(int c)
{
    int r, h, n, lo = c ? R_COLOR : 0, hi = c ? R_COUNT : R_COLOR, h2;
    unsigned mask = 0, done = 0, kl;
    char *p, *e;
    const char *src;

    for (r = lo; r < hi; r++) {
        if (!ORD.ch.use[r] || ORD.ch.kept[r]) continue;
        mask |= 1 << r;
        if (poll()) return -1;
        pth(P2, 0, c, rom_file[r]);
        src = ORD.ch.file[r];
        if (src[1] == ':') strcpy(P3, src);                     /* where the file is, in full (a name is relative to where INSTALL.NEX started) */
        else if (jf_cwd(P3) < 0) return -1;
        else if (strlen(P3) + strlen(src) + 2 > 80) return -1;      /* p3 is 80 bytes */
        else { if (P3[strlen(P3) - 1] != '/') strcat(P3, "/"); strcat(P3, src); }
        if (ieq(P3, P2, 0)) continue;                           /* the file is in the core folder already */
        if (jf_exists(P2)) {
            pth(P1, 1, c, rom_file[r]);
            if (j_log("mv ", c, rom_file[r]) || jf_rename(P2, P1)) return -1;
        }
        pth(P1, 0, c, "");                                      /* a file of the core folder that this run moved aside (a slot replaced before): read it from old/ */
        if (ieq(P3, P1, strlen(P1)) && P3[strlen(P1)] == '/') {
            pth(P1, 1, c, P3 + strlen(P1) + 1);
            if (jf_exists(P1)) strcpy(P3, P1);
        }
        if (j_log("rom", c, rom_file[r])) return -1;
        if (ORD.ch.member[r] == ZIP_NONE) {                     /* a file: copied */
            h = jf_open(P3, JF_READ);
            h2 = jf_open(P2, JF_APPEND);
            if (h < 0 || h2 < 0) return -1;
            while ((n = jf_read(h, BUF, SBUF)) > 0 && !jf_write(h2, BUF, n) && !poll());
            jf_close(h); jf_close(h2);
            if (n) return -1;
        } else {                                                /* a zip member: unpacked */
            n = uz_call(c, ORD.ch.member[r], src, P2);
            if (n == -2) SBRK = 1;
            if (n) return -1;
        }
    }
    if (!mask) return 0;
    pth(P1, 0, c, "d32next.cfg");                               /* d32next.cfg: the user's, else the package's, else none */
    h = jf_exists(P1);
    pth(P2, 2, c, "d32next.cfg");
    n = 0;
    h2 = jf_open(h ? P1 : P2, JF_READ);
    if (h2 >= 0) { n = jf_read(h2, INB, SINB - 1); jf_close(h2); }
    if (n < 0 || n >= SINB - 1) return -1;
    INB[n] = 0;
    SO = 0;
    for (p = (char *)INB; *p; p = *e ? e + 1 : e) {             /* every line kept, the keys we set replaced in place */
        for (e = p; *e && *e != '\n'; e++);
        for (r = lo; r < hi; r++) {
            kl = strlen(ckey[r]);
            if ((mask & ~done) >> r & 1 && !strncmp(p, ckey[r], kl) && p[kl] == '=') break;
        }
        if (r < hi) { done |= 1 << r; emit(ckey[r], strlen(ckey[r])); emit("=", 1); emit(rom_file[r], strlen(rom_file[r])); }
        else emit(p, e - p);
        emit("\n", 1);
    }
    for (r = lo; r < hi; r++)
        if ((mask & ~done) >> r & 1) { emit(ckey[r], strlen(ckey[r])); emit("=", 1); emit(rom_file[r], strlen(rom_file[r])); emit("\n", 1); }
    if (SO >= SBUF) return -1;
    if (h) {
        pth(P2, 1, c, "d32next.cfg");
        if (j_log("mv ", c, "d32next.cfg") || jf_rename(P1, P2)) return -1;
    }
    if (j_log("cfg", c, "d32next.cfg")) return -1;
    h2 = jf_open(P1, JF_APPEND);
    if (h2 < 0) return -1;
    n = jf_write(h2, BUF, SO);
    jf_close(h2);
    return n;
}

int work_run(void)
{
    static int c, rc, j, anyrom, dot;
    const char *old[3];

    SBRK = 0; wline = 0;
    for (c = 0, anyrom = 0; c < R_COUNT; c++) anyrom |= ORD.ch.use[c] && !ORD.ch.kept[c];
    for (c = 0; c < 2; c++) old[c] = ORD.ch.job[c] ? OLD(c) : 0;
    for (c = 0, dot = 0; c < 2; c++) dot |= ORD.ch.job[c] && ORD.ch.job[c] != JOB_ROMS && dotm[c];     /* FIXCAS goes in when a package is unpacked: from the first one that has it */
    old[2] = 0;
    if (dot) old[2] = "";
    rc = j_begin(VER, old);
    for (c = 0; c < 2 && !rc; c++) {
        j = ORD.ch.job[c];
        if (!j || j == JOB_ROMS) continue;
        if (dot && dotm[c]) {
            dot = 0;
            pth(P1, 2, 2, "FIXCAS");
            rc = uz_call(c, dotm[c] - 1, ZIP(c), P1);
            if (!rc) rc = install(2);
        }
        if (!rc) rc = uz_call(c, 0xFFFF, ZIP(c), "");
        if (rc == -2) SBRK = 1;
        if (!rc) { ui_tick(2 + wline); wline++; rc = install(c); }
        if (!rc) { ui_tick(2 + wline); wline++; }
    }
    if (!rc && anyrom) {
        for (c = 0; c < 2 && !rc; c++) if (ORD.ch.job[c]) rc = roms(c);
        if (!rc) { ui_tick(2 + wline); wline++; }
    }
    if (!rc && poll()) rc = -1;
    if (!rc) { j_finish(); ui_tick(2 + wline); wline++; }
    return !rc ? W_OK : SBRK ? W_BREAK_YES : W_FAILURE;
}
