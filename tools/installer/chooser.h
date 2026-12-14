/* chooser.h - the file chooser (docs/investigations/installer-c.md, "How it is built" and "The file chooser"):
   one folder listed, a page at a time; plain C on the jf_* file layer (journal.h), no Next calls.  GPLv3. */
#ifndef CHOOSER_H
#define CHOOSER_H
#include <stdint.h>
#include "flow.h"

enum { CH_OPEN, CH_DONE, CH_CANCEL, CH_QUIT };      /* c->out: still open / slots filled / nothing chosen / quit */
enum { D_LIST, D_QUIT, D_USE, D_SWAP, D_OTHER, D_SIZE, D_NOZIP, D_NONE, D_LONG };

struct chooser {
    struct choice *ct;          /* the choices: a file taken goes into ct->file/member/kept (flow_rom sets use); 0 = closed */
    int r;                      /* the ROM slot asked for */
    int out;                    /* CH_* */
    int dlg;                    /* D_LIST or the dialog on screen */
    int prev;                   /* the dialog under "Quit the installer?" */
    int after;                  /* OK on a dialog: 0 back to the list, else done */
    int hasd, nctl;             /* D: can be opened; items before the entries (switch drive, use this folder) */
    int nent, bar;              /* entries on this page; the item the bar starts on */
    unsigned taken, mask;       /* slots (bit = 1 << R_) filled by this action; slots still wanted */
    int skip;                   /* files not used: path longer than 39 characters */
    int kind;                   /* the last plain file tested: its ROM kind (rom.h), -1 = none */
    uint32_t size;              /* its size */
    unsigned nd, nf, page;      /* folders and files here; the page shown (0-based) */
    char dir[64];               /* the folder shown: "X:/..." (from jf_cwd; "" = the folder INSTALL.NEX started from, if the card cannot say) */
    char home[40];              /* the start folder without its closing / ("" = none, or over 39 characters): files in or below it are stored by their relative path */
    char path[80];              /* the file being tested: dir + / + name */
    char name[9][14];           /* this page's entries */
};

/* open for ROM slot r (a flow's f->want - 1) in the folder INSTALL.NEX started from */
void ch_open(struct choice *ct, int r);
/* the screen: into the work page's view (winmap.h) */
void ch_view(void);
/* an answer (1-9, A_DELETE, A_BREAK, A_UP / A_DOWN past the first / last item = turn the page); 0 = nothing
   happened.  c->out says when it is over: CH_DONE: c->taken names the slots filled (call flow_rom for each) */
int ch_answer(int a);
#endif
