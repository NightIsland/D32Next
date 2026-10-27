// menu.c - OSD media menu.  Main screen: drives 1-4, tape, cartridge with
// their files, and "Rewind tape"; Enter on a slot opens the browser, Back
// (Backspace / Delete / Left) ejects it.  Browser: a card list (the mounted
// volumes, labels from board_cfg.h), then directories and files on a card;
// up/down, page up/down, enter (open; a file is mounted on the slot), back
// (parent; from the card list to the main screen).  Escape closes the menu.
#include "menu.h"
#include "media.h"
#include "blockdev.h"
#include "board_cfg.h"
#include "osd.h"
#include "con.h"
#include <string.h>

#define MAX_ENT  96
#define ROWS     19             // list rows 3..21
#define NAME_W   31
#define MAX_PATH 160
#define MAX_DEPTH 8

struct ent { char name[NAME_W + 1]; char sfn[13]; uint8_t dir; uint32_t size; };
static struct ent ents[MAX_ENT];
static int n_ent, sel, top, more;
static int vol = -1;                         // -1: card list
static char path[MAX_PATH];                  // "<vol>:/SFN/SFN" (opens)
static char disp[MAX_PATH];                  // "/long name/long name" (shown)
static int depth;
static struct { int sel, top; } stack[MAX_DEPTH + 1];
static uint8_t mounted[BOARD_VOLUMES];
static const char *status = "";
static int slot = -1;                        // browsing for this slot; -1: main screen
static int msel;                             // main screen row
#define MROWS (M_SLOTS + 1)
static const char *mlabel[MROWS] = { "Drive 1", "Drive 2", "Drive 3", "Drive 4", "Tape", "Cart", "Rewind tape" };

static const uint8_t A_BG = ATTR(C_WHITE, C_BLUE), A_DIR = ATTR(C_YELLOW, C_BLUE),
                     A_CUR = ATTR(C_BLACK, C_CYAN), A_BAR = ATTR(C_BLACK, C_YELLOW),
                     A_INFO = ATTR(C_CYAN, C_BLUE);

static int lower(int c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
static int before(const struct ent *a, const struct ent *b)   // dirs first, then by name
{
    if (a->dir != b->dir) return a->dir > b->dir;
    const char *p = a->name, *q = b->name;
    while (*p && lower(*p) == lower(*q)) p++, q++;
    return lower(*p) < lower(*q);
}

static int add(void *ctx, const char *name, const char *sfn, uint32_t size, int isdir)
{
    (void)ctx;
    if (n_ent == MAX_ENT) { more = 1; return 1; }
    struct ent e;
    strncpy(e.name, name, NAME_W);
    e.name[NAME_W] = 0;
    if (strlen(name) > NAME_W) e.name[NAME_W - 1] = '~';
    strncpy(e.sfn, sfn, 12);
    e.sfn[12] = 0;
    e.dir = isdir;
    e.size = size;
    int i = n_ent++;                         // insertion sort
    while (i > (depth ? 1 : 0) && before(&e, &ents[i - 1])) { ents[i] = ents[i - 1]; i--; }
    ents[i] = e;
    return 0;
}

static void load(void)
{
    n_ent = more = 0;
    if (vol < 0) {
        for (int v = 0; v < BOARD_VOLUMES; v++)
            if (mounted[v]) {
                struct ent *e = &ents[n_ent++];
                strcpy(e->name, board_vols[v].label);
                e->sfn[0] = '0' + v;
                e->dir = 1; e->size = 0;
            }
        return;
    }
    if (depth) {                             // parent entry, kept first
        strcpy(ents[0].name, "..");
        ents[0].dir = 1;
        n_ent = 1;
    }
    if (bd_list(path, add, 0) < 0) status = "Cannot read directory";
}

static void size_str(char *b, uint32_t s)
{
    char u = 'B';
    if (s >= 10000) { s = (s + 1023) >> 10; u = 'K'; }
    if (s >= 10000) { s = (s + 1023) >> 10; u = 'M'; }
    char t[8], *p = t + 7;
    *p = 0;
    *--p = u;
    do { *--p = '0' + s % 10; s /= 10; } while (s);
    strcpy(b, p);
}

static void main_draw(void)
{
    osd_clear(A_BG);
    osd_text(0, 0, OSD_W, " D32Next media", A_BAR);
    osd_rtext(30, 0, 10, "F11 close ", A_BAR);
    for (int r = 0; r < MROWS; r++) {
        uint8_t a = r == msel ? A_CUR : A_BG;
        osd_text(1, 3 + r, 11, mlabel[r], a);
        if (r < M_SLOTS) {
            const struct mslot *m = &mslot[r];
            osd_text(12, 3 + r, 27, m->path[0] ? m->name : "-", r == msel ? A_CUR : A_DIR);
            if (m->path[0] && m->ro && r < 4) osd_text(36, 3 + r, 3, "RO", r == msel ? A_CUR : A_INFO);
        } else osd_text(12, 3 + r, 27, "", a);
    }
    if (status[0]) osd_text(1, 22, 38, status, A_INFO);
    osd_text(1, 23, 38, "Enter choose  Bksp eject  Esc close", A_INFO);
    con_puts("osd ready\n");
}

void menu_draw(void)
{
    if (slot < 0) { main_draw(); return; }
    osd_clear(A_BG);
    osd_text(0, 0, OSD_W, " D32Next media", A_BAR);
    osd_rtext(30, 0, 10, "F11 close ", A_BAR);
    if (vol < 0) osd_text(1, 1, 38, "Cards", A_BG);
    else {
        char b[OSD_W + 1];
        const char *l = board_vols[vol].label;
        int n = strlen(l), d = strlen(disp);
        memcpy(b, l, n);
        b[n++] = ':';
        const char *s = disp[0] ? disp : "/";
        if (!disp[0]) d = 1;
        if (n + d > 38) { s += n + d - 38 + 2; b[n++] = '.'; b[n++] = '.'; }
        strcpy(b + n, s);
        osd_text(1, 1, 38, b, A_BG);
    }
    for (int r = 0; r < ROWS; r++) {
        int i = top + r;
        if (i >= n_ent) break;
        const struct ent *e = &ents[i];
        uint8_t a = i == sel ? A_CUR : e->dir ? A_DIR : A_BG;
        char b[NAME_W + 2];
        strcpy(b, e->name);
        if (e->dir && vol >= 0 && strcmp(e->name, "..")) strcat(b, "/");
        osd_text(1, 3 + r, 32, b, a);
        if (!e->dir && vol >= 0) { size_str(b, e->size); osd_rtext(33, 3 + r, 6, b, a); }
        else osd_text(33, 3 + r, 6, "", a);
    }
    if (!n_ent) osd_text(2, 3, 30, "(empty)", A_INFO);
    if (more) osd_text(2, 22, 36, "(more files not shown)", A_INFO);
    if (status[0]) osd_text(1, 22, 38, status, A_INFO);
    osd_text(1, 23, 38, "Up/Down  Enter open  Bksp back  Esc", A_INFO);
    con_puts("osd ready\n");
}

static void enter(void)
{
    if (sel >= n_ent) return;
    struct ent *e = &ents[sel];
    status = "";
    if (vol < 0) {                           // a card
        stack[0].sel = sel; stack[0].top = top;
        vol = e->sfn[0] - '0';
        path[0] = e->sfn[0]; path[1] = ':'; path[2] = '/'; path[3] = 0;
        disp[0] = 0;
        depth = 0;
    } else if (!strcmp(e->name, "..")) {
        menu_key(K_BACK);
        return;
    } else if (e->dir) {
        if (depth == MAX_DEPTH || strlen(path) + 14 >= MAX_PATH || strlen(disp) + NAME_W + 2 >= MAX_PATH) {
            status = "Too deep";
            menu_draw();
            return;
        }
        stack[++depth].sel = sel; stack[depth].top = top;
        if (path[strlen(path) - 1] != '/') strcat(path, "/");
        strcat(path, e->sfn);
        strcat(disp, "/");
        strcat(disp, e->name);
    } else {                                 // a file: mount it on the slot
        static char f[MAX_PATH + 14];
        strcpy(f, path);
        if (f[strlen(f) - 1] != '/') strcat(f, "/");
        strcat(f, e->sfn);
        con_puts("select ");
        con_puts(f);
        con_putc('\n');
        osd_text(1, 22, 38, "Loading...", A_INFO);
        if (!media_mount(slot, f, e->name, 1)) slot = -1;   // back to the main screen
        status = media_msg;
        menu_draw();
        return;
    }
    sel = top = 0;
    load();
    menu_draw();
}

static void main_key(int k)
{
    switch (k) {
    case K_UP:    if (msel > 0) msel--; break;
    case K_DOWN:  if (msel + 1 < MROWS) msel++; break;
    case K_BACK:  if (msel < M_SLOTS) { media_eject(msel, 1); status = media_msg; } break;
    case K_ENTER:
        status = "";
        if (msel == M_SLOTS) { media_rewind(); status = media_msg; break; }
        slot = msel;
        menu_open();
        return;
    default: return;
    }
    main_draw();
}

void menu_key(int k)
{
    if (slot < 0) { main_key(k); return; }
    switch (k) {
    case K_UP:    if (sel > 0) sel--; break;
    case K_DOWN:  if (sel + 1 < n_ent) sel++; break;
    case K_PGUP:  sel = sel > ROWS ? sel - ROWS : 0; break;
    case K_PGDN:  sel = sel + ROWS < n_ent ? sel + ROWS : n_ent - 1; break;
    case K_ENTER: enter(); return;
    case K_BACK:
        status = "";
        if (vol < 0) { slot = -1; break; }
        if (depth == 0) { vol = -1; sel = stack[0].sel; top = stack[0].top; }
        else {
            char *s = strrchr(path, '/');
            if (s == path + 2) s++;          // keep "<v>:/"
            *s = 0;
            *strrchr(disp, '/') = 0;
            sel = stack[depth].sel; top = stack[depth].top;
            depth--;
        }
        load();
        if (sel >= n_ent) sel = n_ent ? n_ent - 1 : 0;
        break;
    default: return;
    }
    if (sel < top) top = sel;
    if (sel >= top + ROWS) top = sel - ROWS + 1;
    menu_draw();
}

void menu_open(void)
{
    if (slot < 0) { main_draw(); return; }
    for (int v = 0; v < BOARD_VOLUMES; v++)
        if (!mounted[v]) mounted[v] = bd_mount(v) == 0;
    if (vol >= 0 && !mounted[vol]) vol = -1;
    if (vol < 0 && mounted[BOARD_START_VOL] && !path[0]) {     // first open: the external card
        sel = 0;
        for (int i = 0, k = 0; i < BOARD_VOLUMES; i++)
            if (mounted[i]) { if (i == BOARD_START_VOL) sel = k; k++; }
        load();
        enter();
        return;
    }
    load();
    if (sel >= n_ent) sel = n_ent ? n_ent - 1 : 0;
    menu_draw();
}

void menu_set_mounted(int v, int m) { mounted[v] = m; }

void menu_show(void)
{
    slot = -1;
    status = "";
    main_draw();
}
