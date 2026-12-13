/* flow.c - the installer's screens and what leads where (plain C, no Next
   calls; docs/investigations/installer-c.md).  GPLv3. */
#include <string.h>
#include "flow.h"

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

void flow_init(struct flow *f, const struct inputs *in, struct choice *ch)
{
    int c, nj = 0, nunpack = 0;
    memset(f, 0, sizeof *f);
    f->in = in;
    f->ch = ch;
    ch->job[0] = ch->job[1] = JOB_NONE;
    f->screen = S_INTRO;
    memcpy(ch->use, in->rom, sizeof ch->use);
    for (c = 0; c < 2; c++) {
        if (in->pkg[c] != P_GOOD) continue;
        switch (in->inst[c]) {
        case I_NONE: f->job[c] = JOB_INSTALL; break;
        case I_OLDER: f->job[c] = JOB_UPDATE; break;
        case I_SAME_DIFFERS: f->job[c] = JOB_REPAIR; break;
        case I_NEWER: f->job[c] = JOB_NEWER; break;
        default:
            if (c == CORE_DRAGON ? !dragon_complete(in->rom) : !in->rom[R_COLOR]) f->job[c] = JOB_ROMS;
        }
        if (f->job[c] == JOB_NONE) continue;
        nj++;
        /* a core that unpacks must fit; one that only sets up ROMs needs no room */
        if (f->job[c] != JOB_ROMS) nunpack++;
        f->offer[c] = f->job[c] == JOB_ROMS || in->space == SP_BOTH || in->space == SP_EITHER ||
                      in->space == (c == CORE_DRAGON ? SP_DRAGON : SP_COCO);
    }
    if (!in->os_ok) f->stop = STOP_OS;
    else if (!in->machines) f->stop = STOP_MACHINES;
    else if (in->journal == J_UNDO_FAILS) f->stop = STOP_UNDO;
    else if (in->pkg[0] != P_GOOD && in->pkg[1] != P_GOOD) f->stop = STOP_PKG;
    else if (nunpack && !f->offer[0] && !f->offer[1]) f->stop = STOP_SPACE;
    /* the cores screen 3a lists, in order */
    f->nofr = 0;
    for (c = 0; c < 2; c++) if (f->offer[c]) f->ofr[f->nofr++] = c;
    f->njobs = nj;
}

/* move to a screen, remembering where DELETE goes back to */
static void go(struct flow *f, int s, int c)
{
    if (f->nh < 8) { f->hs[f->nh] = f->screen; f->hc[f->nh] = f->core; f->nh++; }
    f->screen = s;
    f->core = c;
}

/* the next choice screen after position i (-1: the first), or the work, or 2n */
static void step(struct flow *f, int i)
{
    const struct inputs *in = f->in;
    struct choice *ch = f->ch;
    int c, r, ok, any = 0;
    any = ch->job[0] || ch->job[1];
    while (++i < 6) {
        c = ord_core[i];
        if (!ch->job[c]) continue;
        switch (i) {
        case 0: case 2: ok = in->inst[c] == I_NEWER; break;
        case 1: ok = !dragon_complete(in->rom); break;
        case 3: ok = !in->rom[R_COLOR]; break;
        /* the optional CoCo ROMs only when the CoCo is set up for the first time
           (a new install, or no Color BASIC yet): an update never asks again */
        case 4: ok = (f->job[c] == JOB_INSTALL || !in->rom[R_COLOR]) && !in->rom[R_EXT]; break;
        default: ok = (f->job[c] == JOB_INSTALL || !in->rom[R_COLOR]) && ch->use[R_EXT] && !in->rom[R_DISK];
        }
        if (ok) { go(f, ord_scr[i], c); return; }
    }
    if (any)        /* the ROMs of a core that is not in the run are not for the work stage (nothing comes back from screen 4) */
        for (r = 0; r < R_COUNT; r++) if (!ch->job[r < R_COLOR ? 0 : 1]) ch->use[r] = 0;
    go(f, any ? S_WORK : S_NOTHING, 0);
}

int flow_answer(struct flow *f, int a)
{
    const struct inputs *in = f->in;
    struct choice *ch = f->ch;
    int s = f->screen, c = f->core, r;

    switch (s) {
    case S_QUIT:
        return 0;
    case S_STOP: case S_NOTHING: case S_SUMMARY:
        f->screen = S_QUIT;
        return 1;
    case S_INTRO:
        if (a == A_ENTER) go(f, f->stop ? S_STOP : f->njobs ? S_CHECKS : S_NOTHING, 0);
        else if (a == A_BREAK) f->screen = S_QUIT;
        else return 0;
        return 1;
    case S_QUIT_ASK:
        if (a == 1) f->screen = S_QUIT;
        else if (a == 2 || a == A_DELETE) { f->screen = f->rs; f->core = f->rc; }
        else return 0;
        return 1;
    case S_STOP_ASK:
        if (a == 1) {
            f->outcome = in->undo_fails || in->work == W_UNDO_FAILS ? O_UNDO_FAILED : O_STOPPED;
            f->screen = S_SUMMARY;
        } else if (a == 2 || a == A_DELETE) f->screen = S_WORK;
        else return 0;
        return 1;
    case S_WORK:
        if (a != A_BREAK) return 0;
        f->rs = S_WORK;
        f->screen = S_STOP_ASK;
        return 1;
    }
    /* screens 2 and 3a-3f */
    if (a == A_BREAK) { f->rs = s; f->rc = c; f->screen = S_QUIT_ASK; return 1; }
    if (a == A_DELETE) {
        if (!f->nh) return 0;
        f->nh--;
        f->screen = f->hs[f->nh];
        f->core = f->hc[f->nh];
        return 1;
    }
    switch (s) {
    case S_CHECKS:
        if (a != A_ENTER) return 0;
        ch->job[0] = ch->job[1] = JOB_NONE;
        if (f->nofr >= 2) go(f, S_WHICH, 0);   /* a menu of one is no choice: the checks say why the other core is out */
        else {
            ch->job[f->ofr[0]] = f->job[f->ofr[0]];
            step(f, -1);
        }
        return 1;
    case S_WHICH:
        if (a < 1 || a > f->nofr + (f->nofr == 2 && in->space != SP_EITHER)) return 0;
        ch->job[0] = ch->job[1] = JOB_NONE;
        if (a <= f->nofr) ch->job[f->ofr[a - 1]] = f->job[f->ofr[a - 1]];
        else { ch->job[0] = f->job[0]; ch->job[1] = f->job[1]; }
        step(f, -1);
        return 1;
    case S_NEWER:
        if (a != 1 && a != 2) return 0;
        ch->job[c] = a == 1 ? f->job[c] : JOB_NONE;
        step(f, c == CORE_DRAGON ? 0 : 2);
        return 1;
    case S_DRAGON:
        if (a >= 1 && a <= 4) { f->want = R_D32 + a; return 1; }      /* the file chooser (R_D32 is 0, so rows 1-4 are slots 0-3) */
        if (a != 5 || !dragon_complete(ch->use)) return 0;
        step(f, 1);
        return 1;
    case S_COLOR:
        if (a != 1) return 0;
        f->want = R_COLOR + 1;
        return 1;
    case S_EXT:
        if (a == 1) f->want = R_EXT + 1;
        else if (a == 2) {      /* skipped: what was chosen here and on 3f is dropped (what C7 found stays) */
            for (r = R_EXT; r <= R_DISK; r++) if (!in->rom[r]) ch->use[r] = 0;
            step(f, 5);
        } else return 0;
        return 1;
    case S_DISK:
        if (a == 1) f->want = R_DISK + 1;
        else if (a == 2) {
            if (!in->rom[R_DISK]) ch->use[R_DISK] = 0;
            step(f, 5);
        } else return 0;
        return 1;
    }
    return 0;
}

void flow_rom(struct flow *f, int r, int ok)
{
    f->want = 0;
    if (!ok) return;
    f->ch->use[r] = 1;
    if (f->screen >= S_COLOR && f->screen <= S_DISK) step(f, r - 1);      /* 3d-3f: on to the screen after this ROM's */
}

int flow_event(struct flow *f, int ev)
{
    if (f->screen != S_WORK) return 0;
    if (ev == EV_DONE) f->outcome = O_OK;
    else if (ev == EV_FAIL) f->outcome = f->in->undo_fails || f->in->work == W_UNDO_FAILS ? O_UNDO_FAILED : O_FAILED;
    else return 0;
    f->screen = S_SUMMARY;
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
    const struct inputs *in = f->in;
    const struct choice *ch = f->ch;
    char *b = v->body, *t;
    const char *reason = 0, *p;
    char d[10];
    int c, i, k, n;

    memset(v, 0, sizeof *v);
    v->footer = "ENTER choose  DELETE back";
    switch (f->screen) {
    case S_INTRO:
        strcpy(v->title, "D32Next "); strcat(v->title, in->ver); strcat(v->title, " installer");
        if (in->pkg[0] == P_GOOD && in->pkg[1] == P_GOOD)
            strcpy(b, "This installs the Dragon 32/64 and Tandy CoCo 1/2 cores on this Next.");
        else {
            strcpy(b, "This installs the ");
            strcat(b, in->pkg[1] == P_GOOD && in->pkg[0] != P_GOOD ? cname[1] : cname[0]);
            strcat(b, " core on this Next.");
        }
        v->footer = "ENTER start   BREAK quit";
        break;
    case S_CHECKS: case S_STOP:
        strcpy(v->title, "Checking this Next");
        v->footer = f->screen == S_STOP ? "Press any key to quit" : "ENTER continue   BREAK quit";
        do {
            if (!in->os_ok) {
                put(b, "NextZXOS ", 0); put(b, in->osver, 19); strcat(b, "old\n");
                reason = "This installer needs NextZXOS 2.07 or later. Update the Next's system first.";
                break;
            }
            put(b, "NextZXOS ", 0); put(b, in->osver, 19); strcat(b, "ok\n");
            if (!in->machines) {
                reason = "This card has no machines folder, so the Next cannot start cores from it. Start the Next from the card you use for cores, then run the installer again.";
                break;
            }
            if (in->journal == J_UNFINISHED) for (c = 0; c < 2; c++) if (in->jver[c][0]) {
                put(b, c ? "Restored Tandy CoCo 1/2 " : "Restored Dragon 32/64 ", 0);
                put(b, in->jver[c][0] == '-' ? "" : in->jver[c], c ? 4 : 6); strcat(b, "ok\n");
            }
            if (in->journal == J_UNDO_FAILS) {
                reason = "An earlier install did not finish and could not be undone. Details are in C:/tmp/d32next/journal.txt.";
                break;
            }
            for (c = 0; c < 2; c++) if (in->pkg[c] == P_DAMAGED) {
                strcat(b, c ? "D32Next-\1-CoCo.zip is damaged: download it again\n" : "D32Next-\1-Dragon.zip is damaged: download it again\n");
            }
            if (f->stop == STOP_PKG) {
                for (c = 0; c < 2; c++) if (in->pkg[c] == P_OTHER) {
                    strcat(b, "D32Next-1.1-"); strcat(b, c ? "CoCo" : "Dragon");
                    strcat(b, ".zip is for 1.1: use the installer that came with it.\n");
                }
                reason = "The D32Next \1 package is not in this folder. Put D32Next-\1-Dragon.zip or -CoCo.zip beside INSTALL.NEX.";
                break;
            }
            put(b, in->pkg[0] == P_GOOD && in->pkg[1] == P_GOOD ? "Packages: Dragon, CoCo" :
                in->pkg[0] == P_GOOD ? "Package: Dragon" : "Package: CoCo", 28);
            strcat(b, "ok\n");
            for (c = 0; c < 2; c++) {
                if (in->pkg[c] != P_GOOD) continue;
                strcat(b, cname[c]); strcat(b, "\n ");
                switch (in->inst[c]) {
                case I_NONE: strcat(b, "No previous install"); break;
                case I_OLDER: strcat(b, "v"); strcat(b, in->instver[c]); strcat(b, " is already installed"); break;
                case I_SAME_OK: strcat(b, "v\1 is already installed"); break;
                case I_SAME_DIFFERS: strcat(b, "v\1 is installed: repair"); break;
                default: strcat(b, "v"); strcat(b, in->instver[c]); strcat(b, " is already installed and newer");
                }
                strcat(b, "\n ROMs: ");
                t = b + strlen(b);
                *t = 0;
                if (c == CORE_DRAGON) {
                    if (in->rom[R_D32]) addn(t, "Dragon 32");
                    if (in->rom[R_D64A] && in->rom[R_D64B]) addn(t, "Dragon 64");
                    else if (in->rom[R_D64A]) addn(t, "D64 ROM 1");
                    else if (in->rom[R_D64B]) addn(t, "D64 ROM 2");
                    if (in->rom[R_DDOS]) addn(t, "DragonDOS");
                } else {
                    if (in->rom[R_COLOR]) addn(t, "Color BASIC");
                    if (in->rom[R_EXT]) addn(t, "Ext. BASIC");
                    if (in->rom[R_DISK]) addn(t, "Disk BASIC");
                }
                strcat(b, *t ? "\n" : "none yet\n");
            }
            if (f->stop == STOP_SPACE) {
                strcat(b, "\nC: needs ");
                for (i = 0; i < 2; i++) {       /* MB with one decimal: the need rounded up, the free space down */
                    k = i ? in->space_free * 5 / 512 : (in->space_need * 5 + 511) / 512;
                    d[0] = '0' + k / 10; d[1] = '.'; d[2] = '0' + k % 10; d[3] = 0;
                    strcat(b, d);
                    strcat(b, i ? " MB." : in->space_core ? " MB free for the CoCo core and has " : " MB free for the Dragon core and has ");
                }
                break;
            }
            for (c = 0, n = 0; c < 2; c++) if (f->job[c] && f->job[c] != JOB_ROMS && !f->offer[c]) {
                strcat(b, "Free space: no room for "); strcat(b, c ? "CoCo\n" : "Dragon\n"); n = 1;
            }
            if (in->space == SP_EITHER) { strcat(b, "Free space: one core only\n"); n = 1; }
            if (!n) { put(b, "Free space", 28); strcat(b, "ok\n"); }
        } while (0);
        if (reason) { strcat(b, "\n"); strcat(b, reason); }
        break;
    case S_NOTHING:
        strcpy(v->title, "Nothing to do");
        for (c = 0; c < 2; c++) {
            if (in->pkg[c] != P_GOOD || (f->job[c] && f->job[c] != JOB_NEWER)) continue;   /* a core that still has a job is not "already installed" */
            strcat(b, cname[c]);
            strcat(b, " "); strcat(b, in->inst[c] == I_NEWER ? in->instver[c] : in->ver);
            strcat(b, in->inst[c] == I_NEWER ? " is already installed (newer): left as it is.\n" :
                " is already installed and set up.\n");
        }
        v->footer = "Press any key to quit";
        break;
    case S_WHICH:
        strcpy(v->title, "Which core would you like to install?");
        for (i = 0; i < f->nofr; i++) {
            c = f->ofr[i];
            t = v->item[i].text;
            strcpy(t, "1 "); t[0] = '1' + i;
            put(t, cname[c], 18);
            switch (f->job[c]) {
            case JOB_INSTALL: strcat(t, "new"); break;
            case JOB_UPDATE: strcat(t, "update "); strcat(t, in->instver[c]); break;
            case JOB_REPAIR: strcat(t, "repair "); strcat(t, in->ver); break;
            case JOB_NEWER: strcat(t, "newer "); strcat(t, in->instver[c]); break;
            default: strcat(t, "set up ROMs");
            }
        }
        v->nitem = f->nofr;
        if (f->nofr == 2 && in->space != SP_EITHER) { strcpy(v->item[2].text, "3 Both"); v->nitem = 3; v->bar = 2; }
        break;
    case S_NEWER:
        strcpy(v->title, "v");
        strcat(v->title, in->instver[f->core]);
        strcat(v->title, " of ");
        strcat(v->title, cname[f->core]);
        strcat(v->title, " is already installed. Replace it with v");
        strcat(v->title, in->ver);
        strcat(v->title, "?");
        strcpy(v->item[0].text, "1 Yes, replace it");
        strcpy(v->item[1].text, "2 No, keep v");
        strcat(v->item[1].text, in->instver[f->core]);
        v->nitem = 2; v->bar = 1;
        break;
    case S_DRAGON:
        strcpy(v->title, "Dragon ROM files");
        strcpy(b, "Fill in one machine, or both.");
        for (i = 0; i < 4; i++) {
            t = v->item[i].text;
            strcpy(t, " 1 "); t[1] = '1' + i;
            put(t, i == 0 ? "BASIC ROM" : i == 1 ? "BASIC ROM 1" : i == 2 ? "BASIC ROM 2" : "DragonDOS", 12);
            if (ch->use[R_D32 + i]) {       /* the file's name (of a zip member: the zip's), cut at the screen's edge */
                p = strrchr(ch->file[R_D32 + i], '/');
                strncat(t, p ? p + 1 : ch->file[R_D32 + i], 32 - strlen(t));
            }
            else { put(t, i == 3 ? "optional" : "needed", 9); strcat(t, "not set"); }
        }
        strcpy(v->item[0].pre, "Dragon 32");
        strcpy(v->item[1].pre, "Dragon 64");
        strcpy(v->item[3].pre, "Both");
        v->nitem = 4;
        if (dragon_complete(ch->use)) { strcpy(v->item[4].text, " 5 Done"); v->nitem = 5; v->bar = 4; }
        break;
    case S_COLOR:
        strcpy(v->title, "Tandy CoCo ROM files");
        strcpy(b, "Color BASIC is needed.");
        strcpy(v->item[0].text, "1 Choose the Color BASIC ROM");
        v->nitem = 1;
        break;
    case S_EXT: case S_DISK:
        strcpy(v->title, f->screen == S_EXT ? "Extended BASIC is optional." : "Disk BASIC is optional.");
        if (f->screen == S_EXT) strcpy(b, "Disk BASIC needs it.");
        strcpy(v->item[0].text, f->screen == S_EXT ? "1 Choose the Extended BASIC ROM" : "1 Choose the Disk BASIC ROM");
        strcpy(v->item[1].text, "2 Skip");
        v->nitem = 2;
        break;
    case S_WORK:
        strcpy(v->title, "Installing");
        for (c = 0; c < 2; c++) {
            if (!ch->job[c] || ch->job[c] == JOB_ROMS) continue;
            strcat(b, "Unpacking "); strcat(b, cname[c]);
            strcat(b, "\nInstalling the core\n");
        }
        for (i = 0, n = 0; i < R_COUNT; i++) n |= ch->use[i] && !ch->kept[i];
        if (n) strcat(b, "Setting up ROM files\n");
        strcat(b, "Tidying up\n");
        v->footer = "BREAK stop";
        break;
    case S_SUMMARY:
        strcpy(v->title, f->outcome == O_OK ? "Done" : "Not finished");
        if (f->outcome == O_OK) {
            for (c = 0, k = 0; c < 2; c++) {
                if (!ch->job[c]) continue;
                k++;
                strcat(b, cname[c]);
                switch (ch->job[c]) {
                case JOB_INSTALL: strcat(b, " \1 installed.\n"); break;
                case JOB_UPDATE: case JOB_NEWER: strcat(b, " updated to \1.\n"); break;
                case JOB_REPAIR: strcat(b, " \1 repaired.\n"); break;
                default: strcat(b, " ROM files set up.\n");
                }
            }
            t = b + strlen(b);
            for (c = 0; c < 2; c++) {
                if (!ch->job[c]) continue;
                if (c == CORE_DRAGON) {
                    if (ch->use[R_D32]) addn(t, "Dragon 32");
                    if (ch->use[R_D64A] && ch->use[R_D64B]) addn(t, "Dragon 64");
                    if (ch->use[R_DDOS]) addn(t, "DragonDOS");
                } else {
                    if (ch->use[R_COLOR]) addn(t, "Color BASIC");
                    if (ch->use[R_EXT]) addn(t, "Ext. BASIC");
                    if (ch->use[R_DISK]) addn(t, "Disk BASIC");
                }
            }
            if (*t) { memmove(t + 11, t, strlen(t) + 1); memcpy(t, "ROM files: ", 11); strcat(t, ".\n"); }
            strcat(b, "\nNext: open the Cores menu and choose ");
            if (k == 2) strcat(b, "the core.");
            else { strcat(b, cname[ch->job[0] ? 0 : 1]); strcat(b, "."); }
        } else if (f->outcome == O_UNDO_FAILED)
            strcpy(b, "The install stopped and could not be undone. Run the installer again: it will finish putting the old core back.");
        else {
            strcpy(b, "The install did not finish. The old core is back as it was.\n");
            strcat(b, f->outcome == O_STOPPED ? "You stopped it." : "A file could not be written.");
        }
        v->footer = "Press any key to quit";
        break;
    case S_QUIT_ASK: case S_STOP_ASK:
        strcpy(v->title, f->screen == S_QUIT_ASK ? "Quit the installer?" : "Stop, and put the old core back?");
        strcpy(v->item[0].text, "1 Yes");
        strcpy(v->item[1].text, "2 No");
        v->nitem = 2; v->bar = 1;
        v->footer = "ENTER choose";
        break;
    }
    /* \1 in the body = this installer's version */
    for (t = b; *t; t++)
        if (*t == 1) {
            n = strlen(in->ver);
            memmove(t + n, t + 1, strlen(t));
            memcpy(t, in->ver, n);
            t += n - 1;
        }
}
