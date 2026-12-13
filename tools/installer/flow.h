/* flow.h - the installer's screens and what leads where (plain C, no Next
   calls; docs/investigations/installer-c.md).  GPLv3. */
#ifndef FLOW_H
#define FLOW_H

enum screen {
    S_INTRO,    /* 1  */
    S_CHECKS,   /* 2  */
    S_STOP,     /* 2s */
    S_NOTHING,  /* 2n */
    S_WHICH,    /* 3a */
    S_NEWER,    /* 3b */
    S_DRAGON,   /* 3c */
    S_COLOR,    /* 3d */
    S_EXT,      /* 3e */
    S_DISK,     /* 3f */
    S_WORK,     /* 4  */
    S_SUMMARY,  /* 5  */
    S_QUIT_ASK, /* "Quit the installer?" */
    S_STOP_ASK, /* "Stop, and put the old core back?" */
    S_QUIT,     /* the installer ends */
    S_COUNT
};

enum { CORE_DRAGON, CORE_COCO };
enum { R_D32, R_D64A, R_D64B, R_DDOS, R_COLOR, R_EXT, R_DISK, R_COUNT };

enum { J_NONE_FOUND, J_FINISHED, J_UNFINISHED, J_UNDO_FAILS };         /* C3 */
enum { P_GOOD, P_NONE, P_DAMAGED, P_OTHER };                           /* C4 */
enum { I_NONE, I_OLDER, I_SAME_OK, I_SAME_DIFFERS, I_NEWER };          /* C5 */
enum { SP_BOTH, SP_DRAGON, SP_COCO, SP_NOTHING, SP_EITHER };           /* C6: which cores fit (EITHER: each alone, not both) */
enum { W_OK, W_BREAK_YES, W_BREAK_NO, W_FAILURE, W_UNDO_FAILS };       /* the work */

/* the check results (C1-C7) and the test switches */
struct inputs {
    int os_ok;                  /* C1: NextZXOS 2.07 or later */
    char osver[8];              /* C1: the version text, e.g. 2.10a */
    int machines;               /* C2: C:/machines exists */
    int journal;                /* C3 */
    char jver[2][14];           /* C3: the version put back, per core ("-" = a new install removed, "" = untouched) */
    int pkg[2];                 /* C4, per core */
    int inst[2];                /* C5, per core (only for a good package) */
    char instver[2][12];        /* C5: the version found (older / newer), "" = not known */
    int space;                  /* C6 */
    int space_core;             /* C6: the core named when nothing fits */
    unsigned space_need, space_free;  /* C6: KiB (need = unpacked + 64 KiB), for the stop text */
    char ver[8];                /* this installer's version, e.g. 1.2 */
    unsigned char rom[R_COUNT]; /* C7: set or found */
    int work;                   /* how stage 4 ends */
    int undo_fails;             /* an undo (BREAK-Yes or failure) fails */
};

/* the job of a core */
enum { JOB_NONE, JOB_INSTALL, JOB_UPDATE, JOB_REPAIR, JOB_NEWER, JOB_ROMS };
/* why the checks stop */
enum { STOP_NONE, STOP_OS, STOP_MACHINES, STOP_UNDO, STOP_PKG, STOP_SPACE };
/* how stage 4 ended */
enum { O_OK, O_STOPPED, O_FAILED, O_UNDO_FAILED };

/* keys / answers: 1-9 are the item numbers */
#define A_ENTER  10
#define A_DELETE 11
#define A_BREAK  12
#define A_ANY    13
/* events of the work, besides BREAK */
#define EV_DONE  1
#define EV_FAIL  2

/* The user's choices: the one struct the work stage (stage 4) reads.  flow.c fills .job and .use on the way into
   screen 4 (S_WORK) and the file chooser fills the slot of a chosen file (flow_rom); main.c's C7 fills file, member
   and kept for the ROMs it set or found, before flow_init.  Valid once f.screen == S_WORK. */
#define ZIP_NONE 0xFFFFu
struct choice {
    /* per core: JOB_NONE = left out of this run, else JOB_INSTALL, JOB_UPDATE, JOB_REPAIR, JOB_ROMS (only the ROM
       files), or JOB_NEWER = a newer version is installed and the user chose "Yes, replace it" (an update) */
    unsigned char job[2];
    /* per ROM slot (R_*): */
    unsigned char use[R_COUNT]; /* 1 = set this ROM up (a file was set or chosen, and its core is in the run) */
    unsigned char kept[R_COUNT];/* 1 = already set in d32next.cfg and present in the core folder: nothing to copy or set */
    unsigned member[R_COUNT];   /* ZIP_NONE: file is the ROM; else file is a zip and this is the member's number in its central directory */
    char file[R_COUNT][40];     /* the file as esxDOS opens it (relative to where INSTALL.NEX started, or a C: path) */
};

/* the standard file name of each ROM slot (d32.rom, d64_1.rom, d64_2.rom, ddos10.rom, bas13.rom, extbas11.rom, disk11.rom) */
extern const char *const rom_file[R_COUNT];

struct item { char pre[34]; char text[34]; unsigned char dim; };

struct view {
    char title[96];
    char body[700];             /* paragraphs separated by \n; wrapped by the screen code */
    struct item item[9];
    unsigned char nitem, bar;   /* bar: the item (0-based) the highlight starts on */
    const char *footer;
};

struct flow {
    const struct inputs *in;
    struct choice *ch;
    int want;                   /* the screen wants the file chooser for ROM slot want-1 (0 = no); answer with flow_rom */
    int screen, core;
    int hs[8], hc[8], nh;       /* where DELETE goes back to */
    int rs, rc;                 /* a confirm's return screen */
    int job[2], offer[2], stop, njobs, nofr, ofr[2];
    int outcome;
};

/* ch.rom: the ROMs C7 set or found (file, member, kept) must be in it before this call */
void flow_init(struct flow *f, const struct inputs *in, struct choice *ch);
/* an answer (1-9, A_ENTER, A_DELETE, A_BREAK, A_ANY); 0 = nothing happened */
int flow_answer(struct flow *f, int a);
/* the file chooser's answer (chooser.h) for ROM slot r: ok = 1: it wrote the slot's source into ch->file, member and
   kept (only then).  Call it for every other slot the chooser filled first (e.g. the other Dragon 64 ROM, or each ROM
   "Use this folder" found: they only set use), the slot asked for (f->want - 1) last: it ends the chooser (ok = 0:
   nothing chosen for it, nothing else changes; on 3d-3f a chosen file goes on to the next screen) */
void flow_rom(struct flow *f, int r, int ok);
int flow_event(struct flow *f, int ev);          /* EV_DONE / EV_FAIL on screen 4 */
void flow_view(const struct flow *f, struct view *v);
const char *flow_name(int screen);               /* "1", "2", "2s", ... */

#endif
