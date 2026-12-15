/* chooser.c - the file chooser (chooser.h).  One instance, in the work page (C).  GPLv3. */
#include <string.h>
#include <arch/zxn/esxdos.h>
#include <ctype.h>
#include "chooser.h"
#include "rom.h"
#include "journal.h"
#include "winmap.h"
#include "ui.h"

#define C (*(struct chooser *)WIN_AT(cs))
#define V (*(struct view *)WIN_AT(v))
#define PER ((unsigned)(9 - C.nctl))                /* entries on a page */

/* each slot's name with its article (the name alone is after the first space) */
static const char *const rname[R_COUNT] = { "a Dragon 32 BASIC ROM", "a Dragon 64 BASIC ROM 1", "a Dragon 64 BASIC ROM 2",
    "a DragonDOS ROM", "a Color BASIC ROM", "an Extended BASIC ROM", "a Disk BASIC ROM" };

#ifdef __Z88DK
#pragma codeseg PAGE_80         /* the work page's free end (winmap.h, WIN_CODE): kindof ... scan_file; the rest stays in the main code */
#endif

/* 0: not a listed file; 1: .ROM or .BIN; 2: .ZIP */
static int kindof(const char *n)
{
    static int l, i;
    static char e[4];

    l = strlen(n);
    if (l < 5 || n[l - 4] != '.') return 0;
    for (i = 0; i < 3; i++) e[i] = tolower(n[l - 3 + i]);
    return !strcmp(e, "zip") ? 2 : !strcmp(e, "rom") || !strcmp(e, "bin");
}

/* append a number */
static void num(char *d, unsigned n)
{
    static char t[6];
    static int i;

    i = 0;
    do t[i++] = '0' + n % 10; while (n /= 10);
    d += strlen(d);
    while (i) *d++ = t[--i];
    *d = 0;
}

/* C.path = the folder's path + / + name */
static void join(const char *name)
{
    strcpy(C.path, C.dir);
    if (C.dir[0] && C.dir[strlen(C.dir) - 1] != '/') strcat(C.path, "/");
    strcat(C.path, name);
}

/* C.path as the choice stores it: relative to the start folder if it is in or below it, else whole */
static const char *rel(void)
{
    static int n;

    n = strlen(C.home);
    return n && !strncmp(C.path, C.home, n) && C.path[n] == '/' ? C.path + n + 1 : C.path;
}

/* this page's entries: folders first, then the listed files, in the order the card gives them.  count: only
   count them (C.nd, C.nf); otherwise fill C.name with entries C.page * PER on */
static void list(int count)
{
    static int h, isdir;
    static unsigned e, di, fi, lo;
    static char nm[14];

    C.nent = 0;
    if (count) C.nd = C.nf = 0;
    lo = C.page * PER;
    di = fi = 0;
    h = jf_dopen(C.dir[0] ? C.dir : ".");
    if (h < 0) return;
    while (jf_dnext(h, nm, &isdir)) {
        if (!isdir && !kindof(nm)) continue;
        if (count) { if (isdir) C.nd++; else C.nf++; continue; }
        e = isdir ? di++ : C.nd + fi++;
        if (e >= lo && e < lo + PER) { strcpy(C.name[e - lo], nm); C.nent++; }
    }
    jf_dclose(h);
}

/* a new folder: from its first page */
static void relist(void)
{
    C.page = 0;
    list(1);
    list(0);
    C.bar = C.nent ? C.nctl : C.nctl - 1;       /* no entries: on "Use this folder" */
}

/* test the file in C.path (a zip: each member) for the slots in C.mask; a ROM recognised for one of them
   (not set yet, unless over) is taken: its source goes into the choices */
static void scan_file(int over)
{
    static int h, k, zip;
    static unsigned m;
    static struct zdir z;

    C.kind = -1;
    if (strlen(rel()) > 39) { C.skip++; return; }
    h = jf_open(C.path, JF_READ);
    if (h < 0) return;
    C.size = jf_size(h);
    zip = kindof(C.path) == 2;
    if (zip) zip_open(h, C.size, &z);
    for (;;) {
        m = ZIP_NONE;
        if (zip) {
            if (!C.mask || !zip_next(h, &z)) break;
            k = rom_crc(z.crc, z.size);
            m = z.i - 1;
        } else k = C.kind = C.size == 0x2000 || C.size == 0x4000 ? rom_scan(h, C.size) : -1;
        if (k >= 0 && !(k & RBAD) && (C.mask >> k & 1) && (over || !C.ct->use[k])) {
            strcpy(C.ct->file[k], rel());
            C.ct->member[k] = m;
            C.ct->kept[k] = 0;
            C.taken |= 1 << k;
            C.mask &= ~(1 << k);
        }
        if (!zip) break;
    }
    jf_close(h);
}

#ifdef __Z88DK
#pragma codeseg code_compiler
#endif

/* test every listed file of this folder for the slots in C.mask (only rows not set yet) */
static void scan_dir(void)
{
    static int h, isdir;
    static char nm[14];

    h = jf_dopen(C.dir[0] ? C.dir : ".");
    if (h < 0) return;
    while (C.mask && jf_dnext(h, nm, &isdir)) {
        if (isdir || !kindof(nm)) continue;
        join(nm);
        strcpy(((char *)WIN_AT(pcts)), "Testing "); strcat(((char *)WIN_AT(pcts)), nm);
        ui_status(2, ((char *)WIN_AT(pcts)));
        scan_file(0);
    }
    jf_dclose(h);
}

static unsigned char od, dnone;

void ch_open(struct choice *ct, int r)
{
    static int h;

    memset(&C, 0, sizeof C);
    C.ct = ct;
    C.r = r;
    od = esx_m_getdrv();
#asm
    ld  a,25                ; set the default drive to D: (bits 7..3 = 3)
    rst 8
    defb $89
    sbc a,a                 ; carry = no D:
    ld  (_dnone),a
    ld  a,(_od)
    or  1
    rst 8
    defb $89
#endasm
    C.hasd = !dnone;
    C.nctl = C.hasd + 1;
    if (jf_cwd(C.dir) < 0) C.dir[0] = 0;
    else if (strlen(C.dir) < 40) { strcpy(C.home, C.dir); if (!C.home[3]) C.home[2] = 0; }
    relist();
}

/* the texts of the dialogs: \1 = the slot's name with its article, \2 = the file's size in KiB, \3 = the size a ROM of
   the slot is (KiB), \4 = the slot's name, \5 = the number of the Dragon 64 BASIC ROM the file is */
static const char *const dtext[] = { "", "Quit the installer?",
    "This file is not \1 that the installer can recognise. Use it anyway?", "That is BASIC ROM \5; set there.",
    "That ROM is for the other core.", "That file is \2 KiB; \1 is \3 KiB.", "No \4 in that zip.",
    "No ROM files recognised in this folder.", "That path is too long (39 characters at most). Use a shorter one." };

void ch_view(void)
{
    static int i;
    static char *t;
    static const char *s;

    memset(&V, 0, sizeof (struct view));
    V.footer = "ENTER pick DELETE up BREAK quit";
    if (C.dlg) {
        for (s = dtext[C.dlg], t = V.title; *s; s++) {
            if (*s > 5) { *t++ = *s; continue; }
            *t = 0;
            if (*s == 2) num(t, (unsigned)((C.size + 1023) >> 10));
            else if (*s == 5) { t[0] = '1' + (C.r == R_D64A); t[1] = 0; }
            else strcat(t, *s == 3 ? C.r < R_DDOS ? "16" : "8" : *s == 4 ? strchr(rname[C.r], ' ') + 1 : rname[C.r]);
            t += strlen(t);
        }
        *t = 0;
        V.footer = "ENTER choose";
        strcpy(V.item[0].text, C.dlg == D_QUIT || C.dlg == D_USE ? "1 Yes" : "1 OK");
        V.nitem = 1;
        if (C.dlg == D_QUIT || C.dlg == D_USE) { strcpy(V.item[1].text, "2 No"); V.nitem = 2; V.bar = 1; }
        return;
    }
    strcpy(V.title, strchr(rname[C.r], ' ') + 1);
    s = C.dir[0] ? C.dir : "(INSTALL.NEX's folder)";
    if (strlen(s) > 30) { strcpy(V.body, ".."); s += strlen(s) - 28; }
    strcat(V.body, s);
    if (C.nd + C.nf > PER) {
        strcat(V.body, "\nPage "); num(V.body, C.page + 1);
        strcat(V.body, " of "); num(V.body, (C.nd + C.nf + PER - 1) / PER);
    } else if (!C.nent) strcat(V.body, "\nNo folders or ROM files here.");
    for (i = 0; i < C.nctl + C.nent; i++) {
        t = V.item[i].text;
        t[0] = '1' + i; t[1] = ' ';
        if (i >= C.nctl) {
            strcpy(t + 2, C.name[i - C.nctl]);
            if (C.page * PER + i - C.nctl < C.nd) strcat(t, "/");
        } else strcpy(t + 2, i == C.nctl - 1 ? "Use this folder" : C.dir[1] == ':' && C.dir[0] == 'D' ? "Switch to C:" : "Switch to D:");
    }
    V.nitem = C.nctl + C.nent;
    V.bar = C.bar;
}

/* the file named nm was chosen for slot C.r */
static void pick(const char *nm)
{
    static int r, o, t;

    r = C.r;
    o = r == R_D64A ? R_D64B : r == R_D64B ? R_D64A : r;      /* a swapped Dragon 64 pair is set on the right row */
    join(nm);
    C.taken = C.skip = C.after = 0;
    C.mask = 1 << r | 1 << o;
    scan_file(1);
    if (C.skip) C.dlg = D_LONG;
    else if (C.taken) {
        t = C.taken & 1 << r ? r : o;
        if (t == R_D64A || t == R_D64B) {       /* the other Dragon 64 ROM from the same zip or folder */
            C.mask = 1 << (t ^ 3);              /* R_D64A ^ 3 = R_D64B */
            if (!C.ct->use[t ^ 3]) { if (kindof(C.path) == 2) scan_file(0); else scan_dir(); }
        }
        C.after = 1;
        if (t != r) C.dlg = D_SWAP;
        else C.out = CH_DONE;
    } else if (kindof(C.path) == 2) C.dlg = D_NOZIP;
    else if (C.size != (r < R_DDOS ? 0x4000 : 0x2000) && !(r == R_DDOS && C.size == 0x4000)) C.dlg = D_SIZE;
    else if (C.kind >= 0 && !(C.kind & RBAD) && (C.kind < R_COLOR) != (r < R_COLOR)) C.dlg = D_OTHER;
    else C.dlg = D_USE;
}

int ch_answer(int a)
{
    static int k, i;
    static char *p;

    k = a;
    if (k == A_BREAK) {
        if (C.dlg == D_QUIT) return 0;
        C.prev = C.dlg;
        C.dlg = D_QUIT;
        return 1;
    }
    if (C.dlg == D_QUIT || C.dlg == D_USE) {            /* Yes / No */
        if (k == 1) {
            if (C.dlg == D_QUIT) C.out = CH_QUIT;
            else {                      /* the file is set though nothing recognised it */
                strcpy(C.ct->file[C.r], rel());
                C.ct->member[C.r] = ZIP_NONE;
                C.ct->kept[C.r] = 0;
                C.taken = 1 << C.r;
                C.out = CH_DONE;
            }
        } else if (k == 2 || k == A_DELETE) C.dlg = C.dlg == D_QUIT ? C.prev : D_LIST;
        else return 0;
        return 1;
    }
    if (C.dlg) {                        /* an OK */
        if (k != 1 && k != A_DELETE) return 0;
        if (C.after) C.out = CH_DONE; else C.dlg = D_LIST;
        return 1;
    }
    if (k == A_DELETE) {
        if (!C.dir[0] || (C.dir[1] == ':' && !C.dir[3])) C.out = CH_CANCEL;      /* the top: back to the screen */
        else {
            p = strrchr(C.dir, '/');
            if (!p) C.dir[0] = 0;
            else if (p == C.dir + 2 && C.dir[1] == ':') C.dir[3] = 0;
            else *p = 0;
            relist();
        }
        return 1;
    }
    if (k == A_DOWN || k == A_UP) {     /* past the last / first item: turn the page */
        if (k == A_DOWN ? (C.page + 1) * PER >= C.nd + C.nf : !C.page) return 0;
        C.page += k == A_DOWN ? 1 : -1;
        list(0);
        C.bar = k == A_DOWN ? C.nctl : C.nctl + C.nent - 1;
        return 1;
    }
    if (k < 1 || k > C.nctl + C.nent) return 0;
    i = k - 1;
    C.bar = i;
    if (C.hasd && !i) {                 /* the other card's top folder */
        strcpy(C.dir, C.dir[1] == ':' && C.dir[0] == 'D' ? "C:/" : "D:/");
        relist();
    } else if (i == C.nctl - 1) {       /* Use this folder */
        C.taken = C.skip = 0;
        C.mask = C.r < R_COLOR ? 0x0F : 0x70;
        scan_dir();
        C.after = C.taken;
        C.dlg = C.skip ? D_LONG : C.taken ? D_LIST : D_NONE;
        if (C.taken && !C.skip) C.out = CH_DONE;
    } else if (C.page * PER + i - C.nctl < C.nd) {      /* a folder: open it */
        join(C.name[i - C.nctl]);
        if (strlen(C.path) > 63) { C.dlg = D_LONG; C.after = 0; }
        else { strcpy(C.dir, C.path); relist(); }
    } else pick(C.name[i - C.nctl]);
    return 1;
}
