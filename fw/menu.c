// menu.c - OSD media menu.  Main screen: drives 1-4, tape, cartridge with
// their files, and "Rewind tape"; Enter on a slot opens the browser, Back
// (Backspace / Delete / Left) ejects it.  Browser: a card list (the mounted
// volumes, "C: boot card" / "D: other card": main.c), then directories and files on a card;
// up/down, page up/down, enter (open; a file is mounted on the slot), back
// (parent; from the card list to the main screen).  Escape closes the menu.
// cardsw (28 Nov): with both cards mounted, a card's root (and the ROM folder) lists "<D: other card>"
// (or "<C: boot card>") first, and Tab in any folder of a card goes to the
// other card's root (the footer says "Tab/EXTEND card"; bootcard, 1 Dec: the
// footers name the Next keys too: Bksp/DELETE, Esc/BREAK; EXTEND = Tab, main.c).
// "New blank disk" (M5e): a form (name typed A-Z 0-9, Back deletes; tracks
// 40/80, sides 1/2, drive 1-4: Enter cycles; Create) makes <name>.VDK on the
// other card (D:; C: without one) and mounts it.  M5f: "Record" (a .CAS that tape output is
// recorded to: Enter picks a file to append to, Back stops and writes it
// back) and "New tape" (the same form with the name only: <name>.CAS on the
// other card, recorded to).  M5d: "ROMs" shows the BASIC and DOS ROMs
// (media.c "Machine ROMs"); the ROM status: warnings on row 21, a missing
// BASIC ROM opens the ROM page (below).  romsel (14 Nov; 6 Dec): Enter opens the ROM page, one machine's
// sockets (the file list shows its folder): "Machine" (Enter: Dragon 32 <-> 64, as the main
// screen's row; fixed on the CoCo), then Dragon: "BASIC ROM" (16 KiB, rom=; a Dragon 64:
// "BASIC ROMs", IC17 + IC18, 16 KiB each, d64rom1= d64rom2=), "DOS ROM" (8 KiB, dos=); CoCo
// "Color BASIC" (rom=), "Ext. BASIC" (ext=), "DOS ROM" (dos=), 8 KiB each.  The other Dragon's
// ROM settings are kept.  An empty line says "not set: needed to start" / "optional" etc.
// Enter on a ROM line lists (DOS: "none" and) the folders and the files of that
// size in ROM_DIR; Backspace goes on to the card list (then the page), so a
// ROM can come from any folder of either card (romsimp: saved as its name
// in ROM_DIR, "/SFN/SFN" elsewhere on C:, "1:/SFN/SFN" on D:; the page shows
// "D:" before a ROM on the other card).  No ROM entries are set at first:
// without a BASIC ROM the menu opens on this page ("Choose your ROM files"
// in its title bar; the footer "ENTER: choose  DELETE: go back"; menu_show; it mounts D: too, the first
// time the menu opens).  Enter on one saves it, reloads the ROMs with a cold reset (as a DOS choice did) and
// returns to the page.  Dragon:
// the IC18 file is the chosen IC17 name with its last '1' made '2' (d64_1.rom
// -> d64_2.rom).  Back: the page -> the main screen.  M6: "Machine"
// shows Dragon 32 / 64 (the setting); Enter switches to the other
// (saved as machine=, ROMs loaded, cold reset).  Main screen rows: the six
// media slots, Rewind tape, New disk, Record, New tape, ROMs, Machine.
// M7 (CoCo bitstream): "Machine" shows the CoCo (no choice), an extra row
// "Artefacts" cycles off / KBRW / KRBW (HW_VIDEO, saved as artefact=); "New
// disk" makes <name>.DSK (JVC: 35/40/80 tracks; double-sided with the
// 2-byte header) instead of a VDK.  M10.2: the last row "Turbo" cycles the
// CPU turbo 1x/2x/4x/8x/16x (HW_TURBO, saved as turbo=, per family).
// M9.2: the row after it, "MMU", cycles off / i-MMU-nity 512K / 2 MB (HW_MMU, saved as
// mmu=); drives whose SRAM slot the MMU RAM takes are ejected (written back)
// first, then the ROMs are reloaded with a cold reset (the core takes HW_MMU
// there).  Not in the standalone build.  M10.3: the row after it, "Fast disk",
// toggles fast media (no rotational latency for the FDC, at any turbo;
// HW_TURBO bit 3, saved as fastdisk=).  Power cycle (15 Nov): the last row
// reloads the ROMs with a cold reset (RAM cleared), changing nothing.
// tapefast (1 Dec): the row after "Fast disk", "Fast tape", toggles fast tape
// loading (media.c tape_fast; saved as fasttape=; default off).
// P1 (17 Nov): the row before it, "Becker", toggles the Becker port off / Pi
// (DriveWire on the DOS cartridge, to the Pi's UART; HW_BECKER, saved as
// becker=; at once, no reset).
// snap2 (6 Dec): the row "Snapshots", drawn at row 2 above Drive 1 (Up from
// Drive 1; its index is the last), opens the overlay's Snapshots page
// (mon.h snap; fw/snap.c); the tape row ends with the tape counter the
// overlay leaves at SLOT_TCTR when the menu opens.
#include "menu.h"
#include "media.h"
#include "blockdev.h"
#include "board_cfg.h"
#include "osd.h"
#include "con.h"
#include "hw.h"
#include "mon.h"
#include <string.h>

#define MAX_ENT  96
#define ROWS     19             // list rows 3..21
#define NAME_W   31
#define MAX_PATH 160
#define MAX_DEPTH 8

struct ent { char name[NAME_W + 1]; char sfn[13]; uint8_t dir; uint32_t size; };
#define ents ((struct ent *)(SRAM + SLOT_ENTS))   // in SRAM (M5h), in reading order;
static uint8_t ord[MAX_ENT];                 // the list order (sorted): ents[ord[i]]
#define ENT(i) (&ents[ord[i]])
_Static_assert(MAX_ENT * sizeof(struct ent) <= 0x3000, "menu entries exceed their SRAM area");
_Static_assert(MAX_PATH + 14 <= sizeof scratch, "enter(): the path does not fit media.c's scratch");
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
#define MROWS (M_SLOTS + 12 + coco)
#define R_TURBO (M_SLOTS + 5 + coco)
#define R_MMU  (M_SLOTS + 6 + coco)
#define R_FAST (M_SLOTS + 7 + coco)
#define R_FTAP (M_SLOTS + 8 + coco)
#define R_BECK (M_SLOTS + 9 + coco)
#define R_PWR  (M_SLOTS + 10 + coco)         // the last row shown in order
#define R_SNAP (M_SLOTS + 11 + coco)         // snap2: drawn at row 2
#define R_ROMS (M_SLOTS + 3)
#define R_MACH (M_SLOTS + 4)
#define R_ART  (M_SLOTS + 5)                 // CoCo only
#define S_ROM  M_SLOTS                       // browsing for ROM page line rl (from ROM_DIR)
#define S_ROMS (M_SLOTS + 1)                 // the ROM page
static int rl = 1, nfix;                     // ROM page line (0 Machine, 1 BASIC, 2 DOS; CoCo 1 Color BASIC, 2 Ext., 3 DOS); list entries kept first
#define D64 (machine64 && !coco)
static const char *rlab[8] = { "Machine", "BASIC ROM", "DOS ROM", "", "Machine", "Color BASIC", "Ext. BASIC", "DOS ROM" };
static const char *rnone[8] = { "", "not set: needed to start", "not set: optional", "", "", "not set: needed to start",
                                "not set: optional", "optional, needs Ext. BASIC" };   // (the last: 26 columns)
#define RNAME(l) ((l) == 2 + coco ? dos_name : (l) == 2 ? ext_name : (l) == 1 && D64 ? d64_name[0] : rom_name)   // the setting of line l
static const char *mlabel[M_SLOTS + 13] = { "Drive 1", "Drive 2", "Drive 3", "Drive 4", "Tape", "Cart", "Rewind tape",
                                            "New disk", "Record", "New tape", "ROMs", "Machine", "Artefacts",
                                            "Turbo", "MMU", "Fast disk", "Fast tape", "Becker", "Power cycle", "Snapshots" };
static const char *art_txt[3] = { "off", "on, blue/red (KBRW)", "on, red/blue (KRBW)" };
static const char *mmu_txt[3] = { "off", "i-MMU-nity, 512K", "i-MMU-nity, 2 MB" };
static const char *turbo_txt[5] = { "1x (0.9 MHz)", "2x (1.8 MHz)", "4x (3.6 MHz)", "8x (7.1 MHz)", "16x (14.2 MHz)" };
#define ROW_SLOT(r) ((r) < M_REC ? (r) : (r) == M_REC + 2 ? M_REC : -1)   // main row -> media slot
// new blank disk / tape form: open (1 disk, 2 tape), row, name, tracks 40/80, sides 1/2, drive 0-3
static int nf, nrow, ntr = 40, nsd = 1, ndrv;
static char nname[9];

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
    if (slot == S_ROM && !isdir && size != (!coco && rl == 1 ? 16384u : 8192u)) return 0;   // ROMs: folders and files of the size
    if (n_ent == MAX_ENT) { more = 1; return 1; }
    int i = n_ent++, k = i;
    struct ent *e = &ents[k];
    strncpy(e->name, name, NAME_W);
    e->name[NAME_W] = 0;
    if (strlen(name) > NAME_W) e->name[NAME_W - 1] = '~';
    strncpy(e->sfn, sfn, 12);
    e->sfn[12] = 0;
    e->dir = isdir;
    e->size = size;
    while (i > nfix && before(e, ENT(i - 1))) { ord[i] = ord[i - 1]; i--; }   // insertion sort
    ord[i] = k;
    return 0;
}

static void load(void)
{
    n_ent = more = 0;
    if (vol < 0) {
        for (int v = 0; v < BOARD_VOLUMES; v++)
            if (mounted[v]) {
                struct ent *e = &ents[n_ent];
                ord[n_ent] = n_ent;
                n_ent++;
                strcpy(e->name, board_vols[v].label);
                e->sfn[0] = '0' + v;
                e->dir = 1; e->size = 0;
            }
        return;
    }
    if (!depth && mounted[1 - vol]) {        // a card's root: "<D: other card>" first (Enter, or Tab anywhere)
        struct ent *e = &ents[0];
        strcat(strcat(strcpy(e->name, "<"), board_vols[1 - vol].label), ">");
        e->sfn[0] = '1' - vol; e->sfn[1] = 0;
        e->dir = 1; e->size = 0;
        ord[0] = 0;
        n_ent++;
    }
    if (depth || (slot == S_ROM && rl == 2 + coco)) {   // parent entry / DOS "none": kept first
        struct ent *e = &ents[n_ent];
        strcpy(e->name, depth ? ".." : "none");
        e->dir = depth != 0;
        e->sfn[0] = 0;
        e->size = 0;
        ord[n_ent] = n_ent;
        n_ent++;
    }
    nfix = n_ent;
    if (bd_list(path, add, 0) < 0) status = "Cannot read directory";
    if (!sel && n_ent > 1 && ENT(0)->name[0] == '<') sel = 1;   // a root opened: the cursor on its first entry
}

static void head(void)                       // the title bar on a cleared screen
{
    osd_clear(A_BG);
    osd_text(0, 0, OSD_W, " D32Next media", A_BAR);
    osd_rtext(24, 0, 16, "NMI+M/F11 close ", A_BAR);
}

// the ROM choice changed (saved): reload with a cold reset; ok: the status
// line (0: the machine now running)
static void reload(const char *ok)
{
    osd_text(1, 22, 38, "Loading...", A_INFO);
    media_roms(1);
    status = rom_msg[0] ? rom_msg : ok ? ok : HW_ROM & ROM_D64 ? "Dragon 64, reset" : "Dragon 32, reset";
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

static void new_draw(void)
{
    static const char *lab[5] = { "Name", "Tracks", "Sides", "Drive", "Create" };
    char v[4][13];
    strcpy(v[0], nname); strcat(v[0], nrow == 0 ? "_" : "");
    v[1][0] = '0' + ntr / 10; v[1][1] = '0' + ntr % 10; v[1][2] = 0;
    v[2][0] = '0' + nsd; v[2][1] = 0;
    v[3][0] = '1' + ndrv; v[3][1] = 0;
    head();
    char t[32];                              // on the other card (D:), or C: if there is no other
    strcpy(t, nf == 2 ? "New tape to record (D:, .CAS)" : "New blank disk (D:, .VDK)");
    if (coco && nf != 2) t[21] = 'D', t[22] = 'S';   // .DSK
    strchr(t, '(')[1] = board_vols[other].label[0];
    osd_text(1, 1, 38, t, A_BG);
    for (int r = 0; r < 5; r++) {
        if (nf == 2 && r && r < 4) continue;
        uint8_t a = r == nrow ? A_CUR : A_BG;
        osd_text(1, 3 + r, 11, lab[r], a);
        osd_text(12, 3 + r, 27, r < 4 ? v[r] : "", r == nrow ? A_CUR : A_DIR);
    }
    if (status[0] || *cfg_err) osd_text(1, 22, 38, *cfg_err ? cfg_err : status, A_INFO);
    osd_text(1, 23, 38, "A-Z 0-9  Enter ok  Bksp/DELETE back", A_INFO);
    con_puts("osd ready\n");
}

static void main_draw(void)
{
    head();
    const char *mt = coco ? (HW_ROM & ROM_COCOPAL ? "Tandy CoCo 2, 64K (PAL)" : "Tandy CoCo 2, 64K (NTSC)") :
                     HW_ROM & ROM_SA ? "Dragon 32 (standalone)" : D64 ? "Dragon 64" : "Dragon 32";
    if (slot == S_ROMS) {                    // the ROM page: its lines with the chosen files
        osd_text(0, 0, 24, " Choose your ROM files", A_BAR);   // (over head()'s title; the close label stays)
        for (int r = 0; r < 3 + coco; r++) {   // this machine's sockets: Machine, then the ROM files
            char b[2 * ROMN + 4];
            strcpy(b, r && !strncmp(RNAME(r), "1:", 2) ? "D:" : "");   // a ROM on the other card ("1:/..")
            strcat(b, basename_(RNAME(r)));
            if (r == 1 && D64) strcat(strcat(b, " + "), basename_(d64_name[1]));
            int e = r && !*RNAME(r);
            osd_text(1, 2 + r, 12, r == 1 && D64 ? "BASIC ROMs" : rlab[r + 4 * coco], r == rl ? A_CUR : A_BG);
            osd_text(13, 2 + r, 26, !r ? mt : e ? r == 1 && D64 ? "not set: two files needed" : rnone[r + 4 * coco] : b,
                     r == rl ? A_CUR : e ? A_INFO : A_DIR);
        }
        osd_text(1, 6 + coco, 38, "You only need ROMs for this machine.", A_INFO);
        if (!coco) osd_text(1, 7, 38, "ENTER on Machine: Dragon 32 or 64", A_INFO);
    } else {
        char b[40];
        if (xadc_text(b)) osd_text(1, 1, 38, b, A_INFO);   // hwfix: FPGA temperature and supplies
    }
    if (slot != S_ROMS) for (int r = 0; r < MROWS; r++) {
        uint8_t a = r == msel ? A_CUR : A_BG;
        char b[2 * ROMN + 4];
        const char *v = "";
        int y = r == R_SNAP ? 2 : 3 + r;
        osd_text(1, y, 11, mlabel[r + (!coco && r >= R_ART)], a);   // (the Dragon has no Artefacts row)
        if (ROW_SLOT(r) >= 0) v = mslot[ROW_SLOT(r)].path[0] ? mslot[ROW_SLOT(r)].name : "-";
        else if (r == R_MACH) v = mt;
        else if (r == R_TURBO) v = fastfp && turbo ? strcat(strcpy(b, turbo_txt[turbo]), " +FP") : turbo_txt[turbo];   // M10.4: the patched BASIC page
        else if (r == R_MMU) v = mmu_txt[mmu];
        else if (r == R_FAST) v = fastdisk ? "on" : "off";
        else if (r == R_FTAP) v = fasttape ? "on" : "off";
        else if (r == R_BECK) v = becker ? "Pi" : "off";
        else if (r == R_ART) v = art_txt[art_mode];
        else if (r == R_SNAP) v = "NMI+5 save  NMI+6 load";
        else if (r == R_ROMS)
            v = HW_ROM & ROM_SA ? "built in (standalone)" : strcat(strcat(strcpy(b, basename_(HW_ROM & ROM_D64 ? d64_name[0] : rom_name)), " + "), basename_(dos_name));
        osd_text(12, y, 27, v, *v || ROW_SLOT(r) >= 0 ? (r == msel ? A_CUR : A_DIR) : a);
        if (r < 4 && mslot[r].path[0] && mslot[r].ro) osd_text(36, y, 3, "RO", r == msel ? A_CUR : A_INFO);
        if (r == M_TAPE && mslot[r].path[0] && SRAM[SLOT_TCTR]) osd_rtext(33, y, 6, (const char *)(SRAM + SLOT_TCTR), r == msel ? A_CUR : A_INFO);
    }
    osd_text(1, 21 + coco, 38, rom_msg, A_INFO);   // (the CoCo's rows reach row 21: in the status row)
    if (status[0] || *cfg_err) osd_text(1, 22, 38, *cfg_err ? cfg_err : status, A_INFO);
    osd_text(1, 23, 38, slot == S_ROMS ? "ENTER: choose  DELETE: go back" : "Enter ok  Bksp/DELETE eject  Esc/BREAK", A_INFO);
    con_puts("osd ready\n");
}

void menu_draw(void)
{
    if (nf) { new_draw(); return; }
    if (slot < 0 || slot == S_ROMS) { main_draw(); return; }
    head();
    if (vol < 0) osd_text(1, 1, 38, "Cards", A_BG);
    else {
        char b[OSD_W + 1];
        int n = 2, d = strlen(disp);           // "C:/dir" (the card's letter)
        b[0] = board_vols[vol].label[0]; b[1] = ':';
        const char *s = disp[0] ? disp : "/";
        if (!disp[0]) d = 1;
        if (n + d > 38) { s += n + d - 38 + 2; b[n++] = '.'; b[n++] = '.'; }
        strcpy(b + n, s);
        osd_text(1, 1, 38, b, A_BG);
    }
    for (int r = 0; r < ROWS; r++) {
        int i = top + r;
        if (i >= n_ent) break;
        const struct ent *e = ENT(i);
        uint8_t a = i == sel ? A_CUR : e->dir ? A_DIR : A_BG;
        char b[NAME_W + 2];
        strcpy(b, e->name);
        if (e->dir && vol >= 0 && strcmp(e->name, "..") && e->name[0] != '<') strcat(b, "/");
        osd_text(1, 3 + r, 32, b, a);
        if (!e->dir && vol >= 0 && e->sfn[0]) { size_str(b, e->size); osd_rtext(33, 3 + r, 6, b, a); }
        else osd_text(33, 3 + r, 6, "", a);
    }
    if (!n_ent) osd_text(2, 3, 30, "(empty)", A_INFO);
    if (more) osd_text(2, 22, 36, "(more files not shown)", A_INFO);
    if (status[0] || *cfg_err) osd_text(1, 22, 38, *cfg_err ? cfg_err : status, A_INFO);
    osd_text(1, 23, 38, vol >= 0 && mounted[1 - vol] ? "Bksp/DELETE back  Tab/EXTEND card  Esc" : "Enter ok  Bksp/DELETE back  Esc/BREAK", A_INFO);
    con_puts("osd ready\n");
}

static void enter(void)
{
    if (sel >= n_ent) return;
    struct ent *e = ENT(sel);
    char *f = scratch;                       // path/sfn (a directory's or a file's; MAX_PATH + 14 <= 176)
    strcpy(f, path);
    if (*f && f[strlen(f) - 1] != '/') strcat(f, "/");
    strcat(f, e->sfn);
    status = "";
    if (vol < 0 || e->name[0] == '<') {      // a card (the card list, or "<D: other card>": its root)
        stack[0].sel = vol < 0 ? sel : e->sfn[0] - '0'; stack[0].top = vol < 0 ? top : 0;   // (two cards: list row = volume)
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
        strcpy(path, f);
        strcat(disp, "/");
        strcat(disp, e->name);
    } else if (slot == S_ROM) {              // a ROM (or none): saved, ROMs reloaded, cold reset
        // in ROM_DIR its name, elsewhere on C: "/SFN/SFN", on D: "1:/SFN/SFN"
        const char *n = !e->sfn[0] ? "none" : strcmp(path, ROM_DIR) ? f + 2 * (*f == '0') : e->sfn;
        char *d = RNAME(rl), *o;
        if (strlen(n) >= ROMN) { status = "Path too long"; menu_draw(); return; }
        strcpy(d, n);
        if (d == d64_name[0]) {              // IC18: the IC17 file name with its last '1' made '2' (none: missing)
            if ((o = strrchr(basename_(strcpy(d64_name[1], d)), '1'))) *o = '2';
            else d64_name[1][0] = 0;
        }
        reload("ROMs changed, reset");
        slot = S_ROMS;
        vol = -1;
        path[0] = 0;                         // the media browser starts afresh
        menu_draw();
        return;
    } else {                                 // a file: mount it on the slot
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
    int rp = slot == S_ROMS;                 // the ROM page
    switch (k) {
    case K_UP:    if (rp) { if (rl > coco) rl--; } else if (msel != R_SNAP) msel = msel ? msel - 1 : R_SNAP; break;
    case K_DOWN:  if (rp) { if (rl < 2 + coco) rl++; } else if (msel == R_SNAP) msel = 0; else if (msel + 2 < MROWS) msel++; break;
    case K_BACK:
        status = "";
        if (rp) slot = -1;
        else if (ROW_SLOT(msel) >= 0) { media_eject(ROW_SLOT(msel), 1); status = media_msg; }
        break;
    case K_ENTER:
        status = "";
        if (msel == M_REC) { media_rewind(); status = media_msg; break; }
        if (msel == M_REC + 1 || msel == M_REC + 3) { nf = msel == M_REC + 1 ? 1 : 2; nrow = 0; new_draw(); return; }
        if (msel == R_TURBO) {               // CPU turbo 1x .. 16x (saved; auto 1x for tape/disk in the core)
            HW_TURBO = (turbo = (turbo + 1) % 5) | fastdisk << 3;
            media_save();
            break;
        }
        if (msel == R_FAST || msel == R_FTAP || msel == R_BECK) {   // fast media (M10.3), fast tape, Becker port off / Pi (P1): saved
            if (msel == R_FAST) fastdisk ^= 1; else if (msel == R_FTAP) fasttape ^= 1; else becker ^= 1;
            tape_fast();
            HW_TURBO = turbo | fastdisk << 3;
            HW_BECKER = becker | BK_RATE;
            media_save();
            break;
        }
        if (msel == R_SNAP) { if (mon_ok) MON_HDR->snap(&mon_api, 1); else status = "Needs d32mon.bin"; break; }
        if (msel >= R_ROMS && (HW_ROM & ROM_SA)) break;
        if (msel == R_ART) {                 // CoCo: artefact colours off / KBRW / KRBW (saved)
            HW_VIDEO = art_mode = (art_mode + 1) % 3;
            media_save();
            break;
        }
        if (msel == R_MMU) {                 // MMU off / i-MMU-nity 512K / 2 MB: drives off, saved, ROMs reloaded, cold reset
            HW_MMU = mmu = (mmu + 1) % 3;
            for (int d = M_DRIVES; d < 4; d++) media_eject(d, 0);
            reload("MMU changed, reset");
            break;
        }
        if (msel == R_PWR) { reload("Power cycled"); break; }   // a cold reset, nothing changed
        if (msel == R_MACH && coco) break;   // one CoCo
        if (msel == R_MACH || rp && !rl) {   // the other machine (also the ROM page's Machine line): saved, ROMs loaded, cold reset
            machine64 = !machine64;
            reload(0);
            break;
        }
        if (msel == R_ROMS && !rp) { slot = S_ROMS; break; }   // (the page: msel stays R_ROMS, so it gets here)
        slot = rp ? S_ROM : ROW_SLOT(msel);
        menu_open();
        return;
    default: return;
    }
    main_draw();
}

void menu_key(int k)
{
    if (nf) {                                // new blank disk form
        int l = strlen(nname);
        status = "";
        if (k & K_CHR) { if (l < 8) { nname[l] = k & 0xff; nname[l + 1] = 0; } }
        else if (k == K_UP) { if (nrow > 0) nrow--; if (nf == 2 && nrow < 4) nrow = 0; }
        else if (k == K_DOWN) { if (nrow < 4) nrow++; if (nf == 2) nrow = 4; }
        else if (k == K_BACK) {
            if (nrow == 0 && l) nname[l - 1] = 0;
            else { nf = 0; main_draw(); return; }
        } else if (k == K_ENTER) {
            if (nrow == 0) nrow = nf == 2 ? 4 : 1;
            else if (nrow == 1) ntr = ntr == 40 ? 80 : ntr == 80 && coco ? 35 : 40;
            else if (nrow == 2) nsd = 3 - nsd;
            else if (nrow == 3) ndrv = (ndrv + 1) & 3;
            else if (!l) status = "Type a name";
            else {
                osd_text(1, 22, 38, "Creating...", A_INFO);
                int r = media_new(nf == 2 ? M_REC : ndrv, nname, ntr, nsd);
                status = media_msg;
                if (!r) { msel = nf == 2 ? M_REC + 2 : ndrv; nf = 0; main_draw(); return; }
            }
        } else return;
        new_draw();
        return;
    }
    if (slot < 0 || slot == S_ROMS) { main_key(k); return; }
    switch (k) {
    case K_UP:    if (sel > 0) sel--; break;
    case K_DOWN:  if (sel + 1 < n_ent) sel++; break;
    case K_PGUP:  sel = sel > ROWS ? sel - ROWS : 0; break;
    case K_PGDN:  sel = sel + ROWS < n_ent ? sel + ROWS : n_ent - 1; break;
    case K_ENTER: enter(); return;
    case K_TAB:                              // the other card's root, from any folder
        if (vol < 0 || !mounted[1 - vol]) return;
        path[3] = 0; depth = 0;              // its own root first: "<..>" is row 0 there
        load();
        sel = 0;
        enter();
        return;
    case K_BACK:
        status = "";
        if (slot == S_ROM && vol < 0) { path[0] = 0; slot = S_ROMS; break; }   // ROMs: folder, card list, page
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
    if (slot == S_ROM) {                     // ROM_DIR on C:
        vol = 0;
        depth = stack[0].sel = stack[0].top = 0;
        strcpy(path, ROM_DIR);
        strcpy(disp, ROM_DIR + 2);
        sel = top = 0;
        load();
        menu_draw();
        return;
    }
    if (vol >= 0 && !mounted[vol]) vol = -1;
    if (vol < 0 && mounted[other] && !path[0]) {     // first open: the other card (D:, else C:)
        sel = 0;
        for (int i = 0, k = 0; i < BOARD_VOLUMES; i++)
            if (mounted[i]) { if (i == other) sel = k; k++; }
        load();
        enter();
        return;
    }
    load();
    if (sel >= n_ent) sel = n_ent ? n_ent - 1 : 0;
    menu_draw();
}

void menu_set_mounted(int v, int m) { mounted[v] = m; }

void menu_show(void)                         // the menu opens: D: is mounted now (romsimp)
{
    for (int v = 0; v < BOARD_VOLUMES; v++)
        if (!mounted[v]) mounted[v] = bd_mount(v, 1) == 0;
    other = mounted[1];
    slot = rom_err ? S_ROMS : -1;            // no BASIC ROM (first start): the ROM page
    nf = 0;
    status = "";
    main_draw();
}
