/* flow.c - the installer's screens and what leads where (plain C, no Next
   calls; docs/investigations/installer-c.md).  GPLv3. */
#include <string.h>
#include <ctype.h>
#include "flow.h"

/* the one flow, inputs, choices and screen text: absolute addresses in the work page on the Next (much smaller code
   than pointers), the arguments' objects on the host (the same objects: main.c passes the work page's) */
#ifdef __Z88DK
#include "winmap.h"
#define F (*(struct flow *)WIN_AT(f))
#define IN (*(struct inputs *)WIN_AT(in))
#define CH (*(struct choice *)WIN_AT(ch))
#define V (*(struct view *)WIN_AT(v))
#define SET(f_, v_)
#else
static struct flow *fp;
static struct view *vp;
#define F (*fp)
#define IN (*fp->in)
#define CH (*fp->ch)
#define V (*vp)
#define SET(f_, v_) (fp = (f_), vp = (v_))
#endif

static const char *cname[2] = { "Dragon 32/64", "Tandy CoCo 1/2" };
const char *const rom_file[R_COUNT] = { "d32.rom", "d64_1.rom", "d64_2.rom",
    "ddos10.rom", "bas13.rom", "extbas11.rom", "disk11.rom" };
/* the order the choice screens come in, and which core each belongs to */
static const int ord_core[6] = { CORE_DRAGON, CORE_DRAGON, CORE_COCO, CORE_COCO, CORE_COCO, CORE_COCO };
static const int ord_scr[6] = { S_NEWER, S_DRAGON, S_NEWER, S_COLOR, S_EXT, S_DISK };

/* append s to d, padded to w characters (w 0: no padding) */
static void put(char *d, const char *s, int w)
{
    int n = strlen(s);
    d += strlen(d);
    strcpy(d, s);
    d += n;
    while (n++ < w) *d++ = ' ';
    *d = 0;
}

/* append a name to a comma list */
static void addn(char *d, const char *s)
{
    if (*d) strcat(d, ", ");
    strcat(d, s);
}

static int dragon_complete(const unsigned char *r)
{
    return r[R_D32] || (r[R_D64A] && r[R_D64B]);
}

void flow_init(struct flow *f, struct inputs *in, struct choice *ch)
{
    static int c, nj, nunpack;

    SET(f, 0);
    nj = nunpack = 0;
    memset(&F, 0, sizeof (struct flow));
    F.in = in;
    F.ch = ch;
    CH.job[0] = CH.job[1] = JOB_NONE;
    F.screen = S_INTRO;
    memcpy(CH.use, IN.rom, R_COUNT);
    for (c = 0; c < 2; c++) {
        if (IN.pkg[c] != P_GOOD) continue;
        if (IN.inst[c] != I_NONE && !isdigit((unsigned char)IN.instver[c][0])) strcpy(IN.instver[c], "1.1");   /* never "v" alone on a screen */
        switch (IN.inst[c]) {
        case I_NONE: F.job[c] = JOB_INSTALL; break;
        case I_OLDER: F.job[c] = JOB_UPDATE; break;
        case I_SAME_DIFFERS: F.job[c] = JOB_REPAIR; break;
        case I_NEWER: F.job[c] = JOB_NEWER; break;
        default:
            if (c == CORE_DRAGON ? !dragon_complete(CH.kept) : !CH.kept[R_COLOR]) F.job[c] = JOB_ROMS;   /* none set (found files do not count) */
        }
        if (F.job[c] == JOB_NONE) continue;
        nj++;
        /* a core that unpacks must fit; one that only sets up ROMs needs no room */
        if (F.job[c] != JOB_ROMS) nunpack++;
        F.offer[c] = F.job[c] == JOB_ROMS || IN.space == SP_BOTH || IN.space == SP_EITHER ||
                      IN.space == (c == CORE_DRAGON ? SP_DRAGON : SP_COCO);
    }
    if (!IN.os_ok) F.stop = STOP_OS;
    else if (!IN.machines) F.stop = STOP_MACHINES;
    else if (IN.journal == J_UNDO_FAILS) F.stop = STOP_UNDO;
    else if (IN.pkg[0] != P_GOOD && IN.pkg[1] != P_GOOD) F.stop = STOP_PKG;
    else if (nunpack && !F.offer[0] && !F.offer[1]) F.stop = STOP_SPACE;
    /* the cores screen 3a lists, in order */
    F.nofr = 0;
    for (c = 0; c < 2; c++) if (F.offer[c]) F.ofr[F.nofr++] = c;
    F.njobs = nj;
}

/* move to a screen, remembering where DELETE goes back to */
static void go(int s, int c)
{
    if (F.nh < 8) { F.hs[F.nh] = F.screen; F.hc[F.nh] = F.core; F.nh++; }
    F.screen = s;
    F.core = c;
}

/* the next choice screen after position i (-1: the first), or the work, or 2n */
static void step(int i)
{
    static int c, r, ok, any;
    any = CH.job[0] || CH.job[1];
    while (++i < 6) {
        c = ord_core[i];
        if (!CH.job[c]) continue;
        switch (i) {
        case 0: case 2: ok = IN.inst[c] == I_NEWER; break;
        case 1: ok = !dragon_complete(IN.rom); break;
        case 3: ok = !IN.rom[R_COLOR]; break;
        /* the optional CoCo ROMs only when the CoCo is set up for the first time
           (a new install, or no Color BASIC yet): an update never asks again */
        case 4: ok = (F.job[c] == JOB_INSTALL || !IN.rom[R_COLOR]) && !CH.use[R_EXT]; break;
        default: ok = (F.job[c] == JOB_INSTALL || !IN.rom[R_COLOR]) && CH.use[R_EXT] && !CH.use[R_DISK];
        }
        if (ok) { go(ord_scr[i], c); return; }
    }
    if (any)        /* the ROMs of a core that is not in the run are not for the work stage (nothing comes back from screen 4) */
        for (r = 0; r < R_COUNT; r++) if (!CH.job[r < R_COLOR ? 0 : 1]) CH.use[r] = 0;
    /* Disk BASIC needs Extended BASIC (the core's ROM page: DOS needs Ext. BASIC): it is not set up without it, unless
       it is already set in d32next.cfg */
    if (!CH.use[R_EXT] && !CH.kept[R_DISK]) CH.use[R_DISK] = 0;
    go(any ? S_WORK : S_NOTHING, 0);
}

int flow_answer(struct flow *f, int a)
{
    static int s, c, r;

    SET(f, 0);
    s = F.screen; c = F.core;
    switch (s) {
    case S_QUIT:
        return 0;
    case S_STOP: case S_NOTHING: case S_SUMMARY:
        F.screen = S_QUIT;
        return 1;
    case S_INTRO:
        if (a == A_ENTER) go(F.stop ? S_STOP : F.njobs ? S_CHECKS : S_NOTHING, 0);
        else if (a == A_BREAK) F.screen = S_QUIT;
        else return 0;
        return 1;
    case S_QUIT_ASK:
        if (a == 1) F.screen = S_QUIT;
        else if (a == 2 || a == A_DELETE) { F.screen = F.rs; F.core = F.rc; }
        else return 0;
        return 1;
    case S_STOP_ASK:
        if (a == 1) {
            F.outcome = IN.undo_fails || IN.work == W_UNDO_FAILS ? O_UNDO_FAILED : O_STOPPED;
            F.screen = S_SUMMARY;
        } else if (a == 2 || a == A_DELETE) F.screen = S_WORK;
        else return 0;
        return 1;
    case S_WORK:
        if (a != A_BREAK) return 0;
        F.rs = S_WORK;
        F.screen = S_STOP_ASK;
        return 1;
    }
    /* screens 2 and 3a-3f */
    if (a == A_BREAK) { F.rs = s; F.rc = c; F.screen = S_QUIT_ASK; return 1; }
    if (a == A_DELETE) {
        if (!F.nh) return 0;
        F.nh--;
        F.screen = F.hs[F.nh];
        F.core = F.hc[F.nh];
        return 1;
    }
    switch (s) {
    case S_CHECKS:
        if (a != A_ENTER) return 0;
        CH.job[0] = CH.job[1] = JOB_NONE;
        if (F.nofr >= 2) go(S_WHICH, 0);   /* a menu of one is no choice: the checks say why the other core is out */
        else {
            CH.job[F.ofr[0]] = F.job[F.ofr[0]];
            step(-1);
        }
        return 1;
    case S_WHICH:
        if (a < 1 || a > F.nofr + (F.nofr == 2 && IN.space != SP_EITHER)) return 0;
        CH.job[0] = CH.job[1] = JOB_NONE;
        if (a <= F.nofr) CH.job[F.ofr[a - 1]] = F.job[F.ofr[a - 1]];
        else { CH.job[0] = F.job[0]; CH.job[1] = F.job[1]; }
        step(-1);
        return 1;
    case S_NEWER:
        if (a != 1 && a != 2) return 0;
        CH.job[c] = a == 1 ? F.job[c] : JOB_NONE;
        step(c == CORE_DRAGON ? 0 : 2);
        return 1;
    case S_DRAGON:
        if (a >= 1 && a <= 4) { F.want = R_D32 + a; return 1; }      /* the file chooser (R_D32 is 0, so rows 1-4 are slots 0-3) */
        if (a != 5 || !dragon_complete(CH.use)) return 0;
        step(1);
        return 1;
    case S_COLOR:
        if (a != 1) return 0;
        F.want = R_COLOR + 1;
        return 1;
    case S_EXT:
        if (a == 1) F.want = R_EXT + 1;
        else if (a == 2) {      /* skipped: what was chosen here and on 3f is dropped (what C7 found stays) */
            for (r = R_EXT; r <= R_DISK; r++) if (!IN.rom[r]) CH.use[r] = 0;
            step(5);
        } else return 0;
        return 1;
    case S_DISK:
        if (a == 1) F.want = R_DISK + 1;
        else if (a == 2) {
            if (!IN.rom[R_DISK]) CH.use[R_DISK] = 0;
            step(5);
        } else return 0;
        return 1;
    }
    return 0;
}

void flow_rom(struct flow *f, int r, int ok)
{
    SET(f, 0);
    if (ok) CH.use[r] = 1;
    if (r != F.want - 1) return;           /* another slot the chooser filled: only the slot asked for ends the chooser */
    F.want = 0;
    if (ok && F.screen >= S_COLOR && F.screen <= S_DISK) step(r - 1);      /* 3d-3f: on to the screen after this ROM's */
}

int flow_event(struct flow *f, int ev)
{
    SET(f, 0);
    if (F.screen != S_WORK) return 0;
    if (ev == EV_DONE) F.outcome = O_OK;
    else if (ev == EV_FAIL) F.outcome = IN.undo_fails || IN.work == W_UNDO_FAILS ? O_UNDO_FAILED : O_FAILED;
    else return 0;
    F.screen = S_SUMMARY;
    return 1;
}

const char *flow_name(int s)
{
    static const char *n[S_COUNT] = { "1", "2", "2s", "2n", "3a", "3b", "3c", "3d", "3e", "3f",
        "4", "5", "quit?", "stop?", "quit" };
    return n[s];
}

void flow_view(const struct flow *f, struct view *v)
{
    static char *b, *t, d[10];
    static const char *reason, *p;
    static int c, i, k, n;

    SET((struct flow *)f, v);
    b = V.body; reason = 0;
    memset(&V, 0, sizeof (struct view));
    V.footer = "ENTER choose  DELETE back";
    switch (F.screen) {
    case S_INTRO:
        strcpy(V.title, "D32Next "); strcat(V.title, IN.ver); strcat(V.title, " installer");
        if (IN.pkg[0] == P_GOOD && IN.pkg[1] == P_GOOD)
            strcpy(b, "This installs the Dragon 32/64 and Tandy CoCo 1/2 cores on this Next.");
        else {
            strcpy(b, "This installs the ");
            strcat(b, IN.pkg[1] == P_GOOD && IN.pkg[0] != P_GOOD ? cname[1] : cname[0]);
            strcat(b, " core on this Next.");
        }
        V.footer = "ENTER start   BREAK quit";
        break;
    case S_CHECKS: case S_STOP:
        strcpy(V.title, "Checking this Next");
        V.footer = F.screen == S_STOP ? "Press any key to quit" : "ENTER continue   BREAK quit";
        do {
            if (!IN.os_ok) {
                put(b, "NextZXOS ", 0); put(b, IN.osver, 19); strcat(b, "old\n");
                reason = "This installer needs NextZXOS 2.07 or later. Update the Next's system first.";
                break;
            }
            put(b, "NextZXOS ", 0); put(b, IN.osver, 19); strcat(b, "ok\n");
            if (!IN.machines) {
                reason = "This card has no machines folder, so the Next cannot start cores from it. Start the Next from the card you use for cores, then run the installer again.";
                break;
            }
            if (IN.journal == J_UNFINISHED) for (c = 0; c < 2; c++) if (IN.jver[c][0]) {
                put(b, c ? "Restored Tandy CoCo 1/2 " : "Restored Dragon 32/64 ", 0);
                put(b, IN.jver[c][0] == '-' ? "" : IN.jver[c], c ? 4 : 6); strcat(b, "ok\n");
            }
            if (IN.journal == J_UNDO_FAILS) {
                reason = "An earlier install did not finish and could not be undone. Details are in C:/tmp/d32next/journal.txt.";
                break;
            }
            for (c = 0; c < 2; c++) if (IN.pkg[c] == P_DAMAGED) {
                strcat(b, c ? "D32Next-\1-CoCo.zip is damaged: download it again\n" : "D32Next-\1-Dragon.zip is damaged: download it again\n");
            }
            if (F.stop == STOP_PKG) {
                for (c = 0; c < 2; c++) if (IN.pkg[c] == P_OTHER) {
                    strcat(b, "D32Next-1.1-"); strcat(b, c ? "CoCo" : "Dragon");
                    strcat(b, ".zip is for 1.1: use the installer that came with it.\n");
                }
                reason = "The D32Next \1 package is not in this folder. Put D32Next-\1-Dragon.zip or -CoCo.zip beside INSTALL.NEX.";
                break;
            }
            put(b, IN.pkg[0] == P_GOOD && IN.pkg[1] == P_GOOD ? "Packages: Dragon, CoCo" :
                IN.pkg[0] == P_GOOD ? "Package: Dragon" : "Package: CoCo", 28);
            strcat(b, "ok\n\n");
            for (c = 0; c < 2; c++) {
                if (IN.pkg[c] != P_GOOD) continue;
                strcat(b, cname[c]); strcat(b, "\n ");
                switch (IN.inst[c]) {
                case I_NONE: strcat(b, "No previous install"); break;
                case I_OLDER: strcat(b, "v"); strcat(b, IN.instver[c]); strcat(b, " is already installed"); break;
                case I_SAME_OK: strcat(b, "v\1 is already installed"); break;
                case I_SAME_DIFFERS: strcat(b, "v\1 is installed: repair"); break;
                default: strcat(b, "v"); strcat(b, IN.instver[c]); strcat(b, " is already installed and newer");
                }
                strcat(b, "\n ROMs: ");
                t = b + strlen(b);
                *t = 0;
                if (c == CORE_DRAGON) {
                    if (IN.rom[R_D32]) addn(t, "Dragon 32");
                    if (IN.rom[R_D64A] && IN.rom[R_D64B]) addn(t, "Dragon 64");
                    else if (IN.rom[R_D64A]) addn(t, "D64 ROM 1");
                    else if (IN.rom[R_D64B]) addn(t, "D64 ROM 2");
                    if (IN.rom[R_DDOS]) addn(t, "DragonDOS");
                } else {
                    if (IN.rom[R_COLOR]) addn(t, "Color BASIC");
                    if (IN.rom[R_EXT]) addn(t, "Ext. BASIC");
                    if (IN.rom[R_DISK]) addn(t, "Disk BASIC");
                }
                strcat(b, *t ? "\n\n" : "none yet\n\n");
            }
            if (F.stop == STOP_SPACE) {
                strcat(b, "C: needs ");
                for (i = 0; i < 2; i++) {       /* MB with one decimal: the need rounded up, the free space down */
                    k = i ? IN.space_free * 5 / 512 : (IN.space_need * 5 + 511) / 512;
                    d[0] = '0' + k / 10; d[1] = '.'; d[2] = '0' + k % 10; d[3] = 0;
                    strcat(b, d);
                    strcat(b, i ? " MB." : IN.space_core ? " MB free for the CoCo core and has " : " MB free for the Dragon core and has ");
                }
                break;
            }
            for (c = 0, n = 0; c < 2; c++) if (F.job[c] && F.job[c] != JOB_ROMS && !F.offer[c]) {
                strcat(b, "Free space: no room for "); strcat(b, c ? "CoCo\n" : "Dragon\n"); n = 1;
            }
            if (IN.space == SP_EITHER) { strcat(b, "Free space: one core only\n"); n = 1; }
            if (!n) { put(b, "Free space", 28); strcat(b, "ok\n"); }
        } while (0);
        if (reason) { strcat(b, "\n"); strcat(b, reason); }
        break;
    case S_NOTHING:
        strcpy(V.title, "Nothing to do");
        for (c = 0; c < 2; c++) {
            if (IN.pkg[c] != P_GOOD || (F.job[c] && F.job[c] != JOB_NEWER)) continue;   /* a core that still has a job is not "already installed" */
            strcat(b, cname[c]);
            strcat(b, " "); strcat(b, IN.inst[c] == I_NEWER ? IN.instver[c] : IN.ver);
            strcat(b, IN.inst[c] == I_NEWER ? " is already installed (newer): left as it is.\n\n" :
                " is already installed and set up.\n\n");
        }
        V.footer = "Press any key to quit";
        break;
    case S_WHICH:
        strcpy(V.title, "Which core would you like to install?");
        for (i = 0; i < F.nofr; i++) {
            c = F.ofr[i];
            t = V.item[i].text;
            strcpy(t, "1 "); t[0] = '1' + i;
            put(t, cname[c], 18);
            switch (F.job[c]) {
            case JOB_INSTALL: strcat(t, "new"); break;
            case JOB_UPDATE: strcat(t, "update "); strcat(t, IN.instver[c]); break;
            case JOB_REPAIR: strcat(t, "repair "); strcat(t, IN.ver); break;
            case JOB_NEWER: strcat(t, "newer "); strcat(t, IN.instver[c]); break;
            default: strcat(t, "set up ROMs");
            }
        }
        V.nitem = F.nofr;
        if (F.nofr == 2 && IN.space != SP_EITHER) { strcpy(V.item[2].text, "3 Both"); V.nitem = 3; V.bar = 2; }
        break;
    case S_NEWER:
        strcpy(V.title, "v");
        strcat(V.title, IN.instver[F.core]);
        strcat(V.title, " of ");
        strcat(V.title, cname[F.core]);
        strcat(V.title, " is already installed. Replace it with v");
        strcat(V.title, IN.ver);
        strcat(V.title, "?");
        strcpy(V.item[0].text, "1 Yes, replace it");
        strcpy(V.item[1].text, "2 No, keep v");
        strcat(V.item[1].text, IN.instver[F.core]);
        V.nitem = 2; V.bar = 1;
        break;
    case S_DRAGON:
        strcpy(V.title, "Dragon ROM files");
        strcpy(b, "Fill in one machine, or both.");
        for (i = 0; i < 4; i++) {
            t = V.item[i].text;
            strcpy(t, " 1 "); t[1] = '1' + i;
            put(t, i == 0 ? "BASIC ROM" : i == 1 ? "BASIC ROM 1" : i == 2 ? "BASIC ROM 2" : "DragonDOS", 12);
            if (CH.use[R_D32 + i]) {       /* the file's name (of a zip member: the zip's), cut at the screen's edge */
                p = strrchr(CH.file[R_D32 + i], '/');
                strncat(t, p ? p + 1 : CH.file[R_D32 + i], 32 - strlen(t));
            }
            else { put(t, i == 3 ? "optional" : "needed", 9); strcat(t, "not set"); }
        }
        strcpy(V.item[0].pre, "Dragon 32");
        strcpy(V.item[1].pre, "\nDragon 64");
        strcpy(V.item[3].pre, "\nBoth");
        V.nitem = 4;
        if (dragon_complete(CH.use)) { strcpy(V.item[4].pre, "\n"); strcpy(V.item[4].text, " 5 Done"); V.nitem = 5; V.bar = 4; }
        break;
    case S_COLOR:
        strcpy(V.title, "Tandy CoCo ROM files");
        strcpy(b, "Color BASIC is needed.");
        strcpy(V.item[0].text, "1 Choose the Color BASIC ROM");
        V.nitem = 1;
        break;
    case S_EXT: case S_DISK:
        strcpy(V.title, F.screen == S_EXT ? "Extended BASIC is optional." : "Disk BASIC is optional.");
        if (F.screen == S_EXT) strcpy(b, "Disk BASIC needs it.");
        strcpy(V.item[0].text, F.screen == S_EXT ? "1 Choose the Extended BASIC ROM" : "1 Choose the Disk BASIC ROM");
        strcpy(V.item[1].text, "2 Skip");
        V.nitem = 2;
        break;
    case S_WORK:
        strcpy(V.title, "Installing");
        for (c = 0; c < 2; c++) {
            if (!CH.job[c] || CH.job[c] == JOB_ROMS) continue;
            strcat(b, "Unpacking "); strcat(b, cname[c]);
            strcat(b, "\nInstalling the core\n");
        }
        for (i = 0, n = 0; i < R_COUNT; i++) n |= CH.use[i] && !CH.kept[i];
        if (n) strcat(b, "Setting up ROM files\n");
        strcat(b, "Tidying up\n");
        V.footer = "BREAK stop";
        break;
    case S_SUMMARY:
        strcpy(V.title, F.outcome == O_OK ? "Done" : "Not finished");
        if (F.outcome == O_OK) {
            for (c = 0, k = 0, n = 0; c < 2; c++) {
                if (!CH.job[c]) continue;
                k++;
                n |= CH.job[c] != JOB_ROMS;
                strcat(b, cname[c]);
                switch (CH.job[c]) {
                case JOB_INSTALL: strcat(b, " \1 installed.\n"); break;
                case JOB_UPDATE: case JOB_NEWER: strcat(b, " updated to \1.\n"); break;
                case JOB_REPAIR: strcat(b, " \1 repaired.\n"); break;
                default: strcat(b, " ROM files set up.\n");
                }
            }
            if (n) strcat(b, "FIXCAS is in C:/dot.\n");        /* the unpacked package's FIXCAS.DOT */
            t = b + strlen(b);
            for (c = 0; c < 2; c++) {
                if (!CH.job[c]) continue;
                if (c == CORE_DRAGON) {
                    if (CH.use[R_D32]) addn(t, "Dragon 32");
                    if (CH.use[R_D64A] && CH.use[R_D64B]) addn(t, "Dragon 64");
                    if (CH.use[R_DDOS]) addn(t, "DragonDOS");
                } else {
                    if (CH.use[R_COLOR]) addn(t, "Color BASIC");
                    if (CH.use[R_EXT]) addn(t, "Ext. BASIC");
                    if (CH.use[R_DISK]) addn(t, "Disk BASIC");
                }
            }
            if (*t) { memmove(t + 11, t, strlen(t) + 1); memcpy(t, "ROM files: ", 11); strcat(t, ".\n"); }
            strcat(b, "\nNext: open the Cores menu and choose ");
            if (k == 2) strcat(b, "the core.");
            else { strcat(b, cname[CH.job[0] ? 0 : 1]); strcat(b, "."); }
        } else if (F.outcome == O_UNDO_FAILED)
            strcpy(b, "The install stopped and could not be undone. Run the installer again: it will finish putting the old core back.");
        else {
            strcpy(b, "The install did not finish. The old core is back as it was.\n\n");
            strcat(b, F.outcome == O_STOPPED ? "You stopped it." : "A file could not be written.");
        }
        V.footer = "Press any key to quit";
        break;
    case S_QUIT_ASK: case S_STOP_ASK:
        strcpy(V.title, F.screen == S_QUIT_ASK ? "Quit the installer?" : "Stop, and put the old core back?");
        strcpy(V.item[0].text, "1 Yes");
        strcpy(V.item[1].text, "2 No");
        V.nitem = 2; V.bar = 1;
        V.footer = "ENTER choose";
        break;
    }
    /* \1 in the body = this installer's version */
    for (t = b; *t; t++)
        if (*t == 1) {
            n = strlen(IN.ver);
            memmove(t + n, t + 1, strlen(t));
            memcpy(t, IN.ver, n);
            t += n - 1;
        }
}
