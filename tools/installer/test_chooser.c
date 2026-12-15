/* test_chooser.c - host test of chooser.c and rom.c against a fake file system: the listing (order, filter, pages),
   folders and drives, every way a chosen file or "Use this folder" ends, the dialogs, the key handling. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "flow.h"
#include "chooser.h"
#include "rom.h"
#include "journal.h"
#include "winmap.h"
#include "crc.h"
#include "ui.h"

/* the real screen code on a host array, as in test_flow.c: every chooser view must fit rows 0-22 + footer */
#define TEST
#define UISCR host_scr
#define UIATT (host_scr + 6144)
#define z80_outp(a, b) ((void)0)
#define z80_inp(a) 0
#define ZXN_WRITE_REG(r, v) ((void)0)
#define ZXN_READ_REG(r) 0
#define ui_status ui_status_real
#define ui_init ui_init_real
#define ui_draw ui_draw_real
#define ui_tick ui_tick_real
#define ui_key ui_key_real
unsigned char host_scr[6912 + 256], font_8x8_clairsys[96 * 8];
#include "ui_zxn.c"
#include "test_ui.h"
#undef ui_status
#undef ui_init
#undef ui_draw
#undef ui_tick
#undef ui_key

struct win win_mem;

/* ---- the fake card: "C:/start" is the folder INSTALL.NEX started from; entries in the order they were made ---- */
#define NF 200
static struct { char path[96]; int dir; unsigned char *data; long size; } fs[NF];
static int nfs, hasd;
static const char *cwdp;                 /* what jf_cwd says (0: it cannot) */
static struct { int idx; long pos; int used; } hd[8];
static struct { int idx, n, used; char dir[96]; } dh[4];
static int checks, failed, statuses;

static void resolve(const char *p, char *out)
{
    if (!strcmp(p, ".")) strcpy(out, "C:/start");
    else if (p[1] == ':') strcpy(out, p);
    else sprintf(out, "C:/start/%s", p);
    if (strlen(out) > 3 && out[strlen(out) - 1] == '/') out[strlen(out) - 1] = 0;
}
static int find(const char *p) { int i; for (i = 0; i < nfs; i++) if (!strcmp(fs[i].path, p)) return i; return -1; }
static void mk(const char *path, const unsigned char *data, long size)    /* path: relative to the start folder, or X:/... ; data NULL = a folder */
{
    char t[96];
    resolve(path, t);
    strcpy(fs[nfs].path, t); fs[nfs].dir = !data; fs[nfs].size = size;
    fs[nfs].data = malloc(size + 1); if (data) memcpy(fs[nfs].data, data, size);
    nfs++;
}
static void reset(void)
{
    int i;
    for (i = 0; i < nfs; i++) free(fs[i].data);
    nfs = 0; hasd = 1; cwdp = 0;
    memset(hd, 0, sizeof hd); memset(dh, 0, sizeof dh);
    mk("C:/", 0, 0); mk("C:/start", 0, 0);       /* mk of a folder: data NULL */
    mk("D:/", 0, 0);
}

int jf_open(const char *p, int mode)
{
    char t[96]; int i, x;
    (void)mode;
    resolve(p, t);
    x = find(t);
    if (x < 0 || fs[x].dir) return -1;
    for (i = 0; i < 8 && hd[i].used; i++);
    hd[i].used = 1; hd[i].idx = x; hd[i].pos = 0;
    return i;
}
int jf_read(int h, void *b, unsigned n)
{
    long r = fs[hd[h].idx].size - hd[h].pos;
    if (r > (long)n) r = n;
    if (r < 0) r = 0;
    memcpy(b, fs[hd[h].idx].data + hd[h].pos, r); hd[h].pos += r;
    return (int)r;
}
int jf_seek(int h, long pos) { hd[h].pos = pos; return 0; }
void jf_close(int h) { hd[h].used = 0; }
long jf_size(int h) { return fs[hd[h].idx].size; }
int jf_cwd(char *d) { if (!cwdp) return -1; strcpy(d, cwdp); return 0; }
int jf_hasd(void) { return hasd; }
int jf_dopen(const char *p)
{
    char t[96]; int i, x;
    resolve(p, t);
    if (!strncmp(t, "D:", 2) && !hasd) return -1;
    x = find(t);
    if (x < 0 || !fs[x].dir) return -1;
    for (i = 0; i < 4 && dh[i].used; i++);
    dh[i].used = 1; dh[i].n = 0; strcpy(dh[i].dir, t);
    return i;
}
int jf_dnext(int h, char *name, int *isdir)
{
    char pre[96];
    int n;
    strcpy(pre, dh[h].dir);
    if (pre[strlen(pre) - 1] != '/') strcat(pre, "/");
    n = strlen(pre);
    while (dh[h].n < nfs) {
        int i = dh[h].n++;
        if (!strncmp(fs[i].path, pre, n) && fs[i].path[n] && !strchr(fs[i].path + n, '/')) {
            strncpy(name, fs[i].path + n, 13); name[13] = 0; *isdir = fs[i].dir;
            return 1;
        }
    }
    return 0;
}
void jf_dclose(int h) { dh[h].used = 0; }
void ui_status(int row, const char *s) { (void)row; (void)s; statuses++; }

/* ---- ROM files ---- */
static uint32_t tab[256];
/* make the last 4 bytes of b (n bytes) such that its CRC-32 is target */
static void forge(unsigned char *b, unsigned n, uint32_t target)
{
    uint32_t reg, r = ~target, c;
    unsigned i, k, idx[4];
    if (!tab[1]) for (i = 0; i < 256; i++) { for (c = i, k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320UL ^ (c >> 1) : c >> 1; tab[i] = c; }
    for (k = 4; k--; ) {
        for (i = 0; i < 256 && (tab[i] >> 24) != (r >> 24); i++);
        idx[k] = i;
        r = (r ^ tab[i]) << 8;
    }
    reg = ~crc32_update(0, b, n - 4);
    for (k = 0; k < 4; k++) { b[n - 4 + k] = idx[k] ^ (reg & 255); reg = tab[idx[k]] ^ (reg >> 8); }
}
static unsigned char rbuf[0x8000];
/* a ROM of the table: size bytes with the CRC of table entry crc */
static unsigned char *known(uint32_t crc, unsigned size)
{
    unsigned i;
    for (i = 0; i < size; i++) rbuf[i] = (i * 5 + crc) & 255;
    forge(rbuf, size, crc);
    return rbuf;
}
#define T_D32   0xe3879310UL
#define T_D64A  0x84f68bf9UL
#define T_D64B  0x17893a42UL
#define T_D64BAD 0x60a4634cUL
#define T_DDOS  0xb44536f6UL
#define T_COLOR 0x00b50aaaUL
#define T_EXT   0xe031d076UL
#define T_DISK  0xb4f9968eUL
static void mkrom(const char *p, uint32_t crc, unsigned size) { mk(p, known(crc, size), size); }
/* content-recognised files */
static void mkdk(const char *p, int color) { memset(rbuf, 0x11, 0x2000); memcpy(rbuf, "DK", 2); if (color) memcpy(rbuf + 20, "COLOR", 5); mk(p, rbuf, 0x2000); }
static void mkjunk(const char *p, unsigned size) { unsigned i; for (i = 0; i < size; i++) rbuf[i] = 0x40 + (i & 15); mk(p, rbuf, size); }
/* a zip of n members: only the central directory and the end record (all the chooser reads) */
static void mkzip(const char *p, int n, const uint32_t *crc, const uint32_t *size)
{
    static unsigned char z[1000]; int i, o = 0;
    memset(z, 0, sizeof z);
    for (i = 0; i < n; i++) {
        memcpy(z + o, "PK\1\2", 4); memcpy(z + o + 16, &crc[i], 4); memcpy(z + o + 24, &size[i], 4); z[o + 28] = 5; memcpy(z + o + 46, "m.rom", 5);
        o += 46 + 5;
    }
    memcpy(z + o, "PK\5\6", 4); z[o + 10] = n; memcpy(z + o + 16, &(uint32_t){0}, 4);
    mk(p, z, o + 22);
}

#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)
static struct choice ct;
static char items[800];
static void show(void)
{
    int i;
    ch_view();
    memset(host_scr, 0, sizeof host_scr);
    ui_draw_real(&win_mem.v, win_mem.v.bar);
    { int i; for (i = 6912; i < (int)sizeof host_scr; i++) if (host_scr[i]) ui_over = 1; }
    checks++;
    if (ui_over) { failed++; printf("FAIL: chooser view \"%s\" does not fit in 24 rows\n", win_mem.v.title); ui_over = 0; }
    { const char *gm = gapcheck(&win_mem.v); checks++; if (gm) { failed++; printf("FAIL: chooser view \"%s\": %s\n", win_mem.v.title, gm); } }
    items[0] = 0;
    for (i = 0; i < win_mem.v.nitem; i++) { if (i) strcat(items, "|"); strcat(items, win_mem.v.item[i].text); }
}
#define ITEMS(s) do { show(); checks++; if (strcmp(items, s)) { failed++; printf("FAIL line %d: items [%s] want [%s]\n", __LINE__, items, s); } } while (0)
#define TITLE(s) do { show(); checks++; if (strcmp(win_mem.v.title, s)) { failed++; printf("FAIL line %d: title [%s] want [%s]\n", __LINE__, win_mem.v.title, s); } } while (0)
#define BODY(s) do { show(); checks++; if (strcmp(win_mem.v.body, s)) { failed++; printf("FAIL line %d: body [%s] want [%s]\n", __LINE__, win_mem.v.body, s); } } while (0)
#define BAR(n) do { show(); checks++; if (win_mem.v.bar != (n)) { failed++; printf("FAIL line %d: bar %d want %d\n", __LINE__, win_mem.v.bar, n); } } while (0)
#define OUT(o) CHECK(win_mem.cs.out == (o))
#define TAKEN(m) CHECK(win_mem.cs.taken == (m))
#define FILE_(r, s) do { checks++; if (strcmp(ct.file[r], s)) { failed++; printf("FAIL line %d: file %d [%s] want [%s]\n", __LINE__, r, ct.file[r], s); } } while (0)
#define B(r) (1 << (r))
/* keys: digits are items, d DELETE, b BREAK, u / n page up / down (A_UP / A_DOWN); returns the last answer */
static int keys(const char *k)
{
    int a = 0;
    for (; *k; k++) a = ch_answer(*k == 'd' ? A_DELETE : *k == 'b' ? A_BREAK : *k == 'u' ? A_UP : *k == 'n' ? A_DOWN : *k - '0');
    return a;
}
static void open_(int r) { memset(&ct, 0, sizeof ct); memset(&win_mem.cs, 0, sizeof win_mem.cs); ch_open(&ct, r); }

/* choose the item whose text (after the number) is name */
static int pick_(const char *name)
{
    int i;
    show();
    for (i = 0; i < win_mem.v.nitem; i++) if (!strcmp(win_mem.v.item[i].text + 2, name)) return ch_answer(i + 1);
    failed++; printf("FAIL line ?: no item [%s] in [%s]\n", name, items);
    return -1;
}
static void setrow(int r, const char *f) { ct.use[r] = 1; strcpy(ct.file[r], f); ct.member[r] = ZIP_NONE; }

int main(void)
{
    int i, r;
    memset(font_8x8_clairsys + 8, 0xFF, sizeof font_8x8_clairsys - 8);
    char n[96];
    uint32_t zc[4], zs[4];

    /* ---- the listing: folders first, then .ROM/.BIN/.ZIP files only, in the card's order; the first items ---- */
    reset();
    mk("B", 0, 0); mkjunk("z.rom", 0x4000); mk("A", 0, 0); mkjunk("a.BIN", 0x4000); mkjunk("c.zip", 0x4000); mkjunk("n.txt", 10);
    mkjunk("d.RoM", 0x4000); mkjunk(".rom", 3); mkjunk("x.rom.bak", 5); mkjunk("rom", 5); mkjunk("e.zi", 5);
    open_(R_D32);
    ITEMS("1 Switch to D:|2 Use this folder|3 B/|4 A/|5 z.rom|6 a.BIN|7 c.zip|8 d.RoM");
    TITLE("Dragon 32 BASIC ROM"); BODY("(INSTALL.NEX's folder)"); BAR(2); OUT(CH_OPEN);
    open_(R_D64A); TITLE("Dragon 64 BASIC ROM 1");
    open_(R_D64B); TITLE("Dragon 64 BASIC ROM 2");
    open_(R_DDOS); TITLE("DragonDOS ROM");
    open_(R_COLOR); TITLE("Color BASIC ROM");
    open_(R_EXT); TITLE("Extended BASIC ROM");
    open_(R_DISK); TITLE("Disk BASIC ROM");
    hasd = 0; open_(R_D32);          /* no D:: no switch item (a menu offers only what can be done) */
    ITEMS("1 Use this folder|2 B/|3 A/|4 z.rom|5 a.BIN|6 c.zip|7 d.RoM"); BAR(1);
    hasd = 1;

    /* ---- an empty folder, a folder that cannot be opened ---- */
    reset(); mk("E", 0, 0);
    open_(R_D32); ITEMS("1 Switch to D:|2 Use this folder|3 E/");
    CHECK(keys("3")); BODY("E\nNo folders or ROM files here."); ITEMS("1 Switch to D:|2 Use this folder"); BAR(1);
    CHECK(keys("2")); TITLE("No ROM files recognised in this folder."); CHECK(keys("1")); BODY("E\nNo folders or ROM files here.");

    /* ---- pages: 2 folders and 25 files, 7 entries a page (5 with no D: switch... 8) ---- */
    reset(); mkjunk("F00.ROM", 100); mk("D1", 0, 0); for (i = 1; i < 25; i++) { sprintf(n, "F%02d.ROM", i); mkjunk(n, 100); } mk("D2", 0, 0);
    open_(R_D32);
    ITEMS("1 Switch to D:|2 Use this folder|3 D1/|4 D2/|5 F00.ROM|6 F01.ROM|7 F02.ROM|8 F03.ROM|9 F04.ROM");
    BODY("(INSTALL.NEX's folder)\nPage 1 of 4"); BAR(2);
    CHECK(!keys("u"));                                /* the first page: nothing before it */
    CHECK(keys("n")); BODY("(INSTALL.NEX's folder)\nPage 2 of 4"); BAR(2);
    ITEMS("1 Switch to D:|2 Use this folder|3 F05.ROM|4 F06.ROM|5 F07.ROM|6 F08.ROM|7 F09.ROM|8 F10.ROM|9 F11.ROM");
    keys("nn"); BODY("(INSTALL.NEX's folder)\nPage 4 of 4"); ITEMS("1 Switch to D:|2 Use this folder|3 F19.ROM|4 F20.ROM|5 F21.ROM|6 F22.ROM|7 F23.ROM|8 F24.ROM");
    CHECK(!keys("n")); BODY("(INSTALL.NEX's folder)\nPage 4 of 4");         /* the last page: nothing after it */
    CHECK(keys("u")); BODY("(INSTALL.NEX's folder)\nPage 3 of 4"); BAR(8);    /* back: the bar on the last entry */
    CHECK(keys("9")); /* F18.ROM, the last item of page 3: only 100 bytes */ TITLE("That file is 1 KiB; a Dragon 32 BASIC ROM is 16 KiB."); CHECK(keys("1")); BODY("(INSTALL.NEX's folder)\nPage 3 of 4");
    keys("uu"); CHECK(!keys("u")); BODY("(INSTALL.NEX's folder)\nPage 1 of 4");
    hasd = 0; open_(R_D32); BODY("(INSTALL.NEX's folder)\nPage 1 of 4");     /* 8 a page: 27 files and folders, 4 pages (8, 8, 8, 3) */
    ITEMS("1 Use this folder|2 D1/|3 D2/|4 F00.ROM|5 F01.ROM|6 F02.ROM|7 F03.ROM|8 F04.ROM|9 F05.ROM"); hasd = 1;
    reset(); for (i = 0; i < 7; i++) { sprintf(n, "G%d.ROM", i); mkjunk(n, 100); } open_(R_D32);      /* exactly one page: no page line */
    BODY("(INSTALL.NEX's folder)");
    mkjunk("G7.ROM", 100); open_(R_D32); BODY("(INSTALL.NEX's folder)\nPage 1 of 2");

    /* ---- folders, DELETE up, the top, the other card ---- */
    reset(); mk("ROMS", 0, 0); mk("ROMS/DEEP", 0, 0); mk("ROMS/DEEP/X.ROM", (unsigned char *)"x", 1); mkjunk("ROMS/a.rom", 100);
    mk("D:/PICS", 0, 0); mkjunk("D:/top.rom", 100); mk("D:/PICS/DEEPER", 0, 0);
    open_(R_D32);
    CHECK(keys("3")); BODY("ROMS"); ITEMS("1 Switch to D:|2 Use this folder|3 DEEP/|4 a.rom"); BAR(2);
    CHECK(keys("3")); BODY("ROMS/DEEP"); ITEMS("1 Switch to D:|2 Use this folder|3 X.ROM" "");  /* x.rom has 1 byte: still listed */
    CHECK(keys("d")); BODY("ROMS"); OUT(CH_OPEN);
    CHECK(keys("d")); BODY("(INSTALL.NEX's folder)"); OUT(CH_OPEN);
    CHECK(keys("d")); OUT(CH_CANCEL); TAKEN(0);                  /* the top: back to the screen, nothing chosen */
    open_(R_D32); CHECK(keys("1")); BODY("D:/"); ITEMS("1 Switch to C:|2 Use this folder|3 PICS/|4 top.rom");
    CHECK(keys("3")); BODY("D:/PICS"); CHECK(keys("3")); BODY("D:/PICS/DEEPER\nNo folders or ROM files here.");
    CHECK(keys("d")); BODY("D:/PICS"); CHECK(keys("d")); BODY("D:/"); OUT(CH_OPEN);
    CHECK(keys("d")); OUT(CH_CANCEL);                            /* the top of the other card */
    open_(R_D32); keys("1"); CHECK(keys("1")); BODY("C:/"); ITEMS("1 Switch to D:|2 Use this folder|3 start/");
    CHECK(keys("3")); BODY("C:/start");                          /* C: top: the folder INSTALL.NEX is in, by its path */
    CHECK(keys("1")); BODY("D:/");
    CHECK(keys("d")); OUT(CH_CANCEL);
    /* a long path is cut at the left in the body; a folder path of 64 characters is not entered */
    reset(); mk("AAAAAAAAAAAA", 0, 0); mk("AAAAAAAAAAAA/BBBBBBBBBBBB", 0, 0); mk("AAAAAAAAAAAA/BBBBBBBBBBBB/CCCCCCCCCCCC", 0, 0);
    mk("AAAAAAAAAAAA/BBBBBBBBBBBB/CCCCCCCCCCCC/DDDDDDDDDDDD", 0, 0); mk("AAAAAAAAAAAA/BBBBBBBBBBBB/CCCCCCCCCCCC/DDDDDDDDDDDD/EEEEEEEEEEEE", 0, 0);
    open_(R_D32); keys("3333"); BODY("..BB/CCCCCCCCCCCC/DDDDDDDDDDDD");                          /* 51 characters: the last 28 */
    CHECK(keys("3")); TITLE("That path is too long (39 characters at most). Use a shorter one."); CHECK(keys("1")); BODY("..BB/CCCCCCCCCCCC/DDDDDDDDDDDD");

    /* ---- choosing a file ---- */
    reset(); mk("ROMS", 0, 0); mk("ODD", 0, 0); mk("ZIPS", 0, 0);
    mkrom("ROMS/D32.ROM", T_D32, 0x4000); mkrom("ROMS/D64_1.ROM", T_D64A, 0x4000); mkrom("ROMS/D64_2.ROM", T_D64B, 0x4000);
    mkrom("ROMS/DDOS10.ROM", T_DDOS, 0x2000); mkrom("ROMS/BAS13.ROM", T_COLOR, 0x2000); mkrom("ROMS/EXT.ROM", T_EXT, 0x2000);
    mkrom("ROMS/DISK.ROM", T_DISK, 0x2000);
    mkrom("ODD/BADDUMP.ROM", T_D64BAD, 0x4000); mkjunk("ODD/JUNK16.ROM", 0x4000); mkjunk("ODD/JUNK8.ROM", 0x2000); mkjunk("ODD/TINY.ROM", 0x1000);
    mkdk("ODD/DK8.ROM", 0); mkdk("ODD/DKC.ROM", 1);
    /* ... recognised: the row's file, member NONE, kept cleared; the partner Dragon 64 ROM from the same folder */
    open_(R_D32); ct.kept[R_D32] = 1; keys("3");
    CHECK(pick_("D32.ROM")); OUT(CH_DONE); TAKEN(B(R_D32)); FILE_(R_D32, "ROMS/D32.ROM"); CHECK(ct.member[R_D32] == ZIP_NONE && !ct.kept[R_D32]);
    CHECK(!ct.use[R_D32]);                                       /* flow_rom sets use */
    open_(R_D64A); keys("3"); pick_("D64_1.ROM"); OUT(CH_DONE); TAKEN(B(R_D64A) | B(R_D64B)); FILE_(R_D64A, "ROMS/D64_1.ROM"); FILE_(R_D64B, "ROMS/D64_2.ROM");
    open_(R_D64B); keys("3"); pick_("D64_2.ROM"); OUT(CH_DONE); TAKEN(B(R_D64A) | B(R_D64B));         /* ROM 2 chosen: ROM 1 from the same folder */
    open_(R_D64A); ct.use[R_D64B] = 1; strcpy(ct.file[R_D64B], "mine.rom"); keys("3"); pick_("D64_1.ROM"); TAKEN(B(R_D64A)); FILE_(R_D64B, "mine.rom");   /* a ROM 2 already set stays */
    open_(R_DDOS); keys("3"); pick_("DDOS10.ROM"); TAKEN(B(R_DDOS));
    open_(R_COLOR); keys("3"); pick_("BAS13.ROM"); TAKEN(B(R_COLOR));
    open_(R_EXT); keys("3"); pick_("EXT.ROM"); TAKEN(B(R_EXT)); open_(R_DISK); keys("3"); pick_("DISK.ROM"); TAKEN(B(R_DISK));
    /* ... recognised by content: DK start = DragonDOS, DK + COLOR = Disk BASIC */
    open_(R_DDOS); keys("4"); pick_("DK8.ROM"); TAKEN(B(R_DDOS)); open_(R_DISK); keys("4"); pick_("DKC.ROM"); TAKEN(B(R_DISK));
    /* ... the wrong size: a dialog, OK goes back to the list, nothing set */
    open_(R_D32); keys("3"); pick_("DDOS10.ROM"); TITLE("That file is 8 KiB; a Dragon 32 BASIC ROM is 16 KiB."); ITEMS("1 OK"); OUT(CH_OPEN);
    CHECK(keys("1")); BODY("ROMS"); TAKEN(0); CHECK(!ct.file[R_D32][0]);
    open_(R_COLOR); keys("3"); pick_("D32.ROM"); TITLE("That file is 16 KiB; a Color BASIC ROM is 8 KiB.");
    open_(R_DDOS); keys("4"); pick_("TINY.ROM"); TITLE("That file is 4 KiB; a DragonDOS ROM is 8 KiB."); CHECK(keys("d")); BODY("ODD");  /* DELETE = OK */
    open_(R_D64A); keys("4"); pick_("JUNK8.ROM"); TITLE("That file is 8 KiB; a Dragon 64 BASIC ROM 1 is 16 KiB.");
    /* ... a file nothing recognises: Use it anyway? (bar on No); No: back; Yes: set */
    open_(R_D32); keys("4"); pick_("JUNK16.ROM"); TITLE("This file is not a Dragon 32 BASIC ROM that the installer can recognise. Use it anyway?");
    ITEMS("1 Yes|2 No"); BAR(1); OUT(CH_OPEN); CHECK(keys("2")); BODY("ODD"); TAKEN(0); CHECK(!ct.file[R_D32][0]);
    pick_("JUNK16.ROM"); CHECK(keys("d")); BODY("ODD");                                       /* DELETE = No */
    pick_("JUNK16.ROM"); CHECK(keys("1")); OUT(CH_DONE); TAKEN(B(R_D32)); FILE_(R_D32, "ODD/JUNK16.ROM"); CHECK(ct.member[R_D32] == ZIP_NONE);
    open_(R_EXT); keys("4"); pick_("JUNK8.ROM"); TITLE("This file is not an Extended BASIC ROM that the installer can recognise. Use it anyway?");
    open_(R_D64A); keys("4"); pick_("BADDUMP.ROM"); TITLE("This file is not a Dragon 64 BASIC ROM 1 that the installer can recognise. Use it anyway?");   /* a known bad dump: only if confirmed */
    keys("1"); OUT(CH_DONE); TAKEN(B(R_D64A));
    open_(R_D32); keys("3"); pick_("D64_1.ROM"); TITLE("This file is not a Dragon 32 BASIC ROM that the installer can recognise. Use it anyway?");   /* another row's ROM of the same core */
    /* ... a ROM of the other core is never used */
    open_(R_COLOR); keys("3"); pick_("DDOS10.ROM"); TITLE("That ROM is for the other core."); ITEMS("1 OK"); CHECK(keys("1")); BODY("ROMS"); TAKEN(0);
    open_(R_DDOS); keys("3"); pick_("BAS13.ROM"); TITLE("That ROM is for the other core.");

    /* ---- the Dragon 64 pair swapped ---- */
    reset(); mk("ONE", 0, 0); mk("BOTH", 0, 0);
    mkrom("ONE/IC18.ROM", T_D64B, 0x4000); mkrom("BOTH/IC17.ROM", T_D64A, 0x4000); mkrom("BOTH/IC18.ROM", T_D64B, 0x4000);
    open_(R_D64A); keys("3"); pick_("IC18.ROM"); TITLE("That is BASIC ROM 2; set there."); ITEMS("1 OK"); OUT(CH_OPEN);
    CHECK(keys("1")); OUT(CH_DONE); TAKEN(B(R_D64B)); FILE_(R_D64B, "ONE/IC18.ROM"); FILE_(R_D64A, "");        /* set on the right row; no ROM 1 in the folder */
    open_(R_D64B); keys("4"); pick_("IC17.ROM"); TITLE("That is BASIC ROM 1; set there."); keys("1"); OUT(CH_DONE); TAKEN(B(R_D64A) | B(R_D64B));   /* ROM 2 from the folder too */
    FILE_(R_D64A, "BOTH/IC17.ROM"); FILE_(R_D64B, "BOTH/IC18.ROM");
    open_(R_D64A); keys("4"); pick_("IC17.ROM"); OUT(CH_DONE); TAKEN(B(R_D64A) | B(R_D64B));                   /* right row: no dialog */
    open_(R_D64A); keys("4"); pick_("IC18.ROM"); TITLE("That is BASIC ROM 2; set there."); keys("d"); OUT(CH_DONE);       /* DELETE = OK */

    /* ---- a zip: only its directory is read (size + CRC-32 per member) ---- */
    reset(); mk("Z", 0, 0);
    zc[0] = 0x12345678UL; zs[0] = 100; zc[1] = T_D64A; zs[1] = 0x4000; zc[2] = T_DDOS; zs[2] = 0x2000; zc[3] = T_D64B; zs[3] = 0x4000;
    mkzip("Z/ALL.ZIP", 4, zc, zs); mkzip("Z/ONE.ZIP", 3, zc, zs); mk("Z/BAD.ZIP", (unsigned char *)"not a zip, ten", 14); mk("Z/EMPTY.ZIP", (unsigned char *)"", 0);
    open_(R_D64A); keys("3"); pick_("ONE.ZIP"); OUT(CH_DONE); TAKEN(B(R_D64A)); FILE_(R_D64A, "Z/ONE.ZIP"); CHECK(ct.member[R_D64A] == 1);   /* member number in the directory */
    open_(R_DDOS); keys("3"); pick_("ONE.ZIP"); OUT(CH_DONE); TAKEN(B(R_DDOS)); CHECK(ct.member[R_DDOS] == 2);
    open_(R_D64B); keys("3"); pick_("ALL.ZIP"); OUT(CH_DONE); TAKEN(B(R_D64A) | B(R_D64B)); CHECK(ct.member[R_D64B] == 3 && ct.member[R_D64A] == 1);    /* ROM 1 from the same zip */
    open_(R_D64B); keys("3"); pick_("ONE.ZIP"); TITLE("That is BASIC ROM 1; set there."); keys("1"); TAKEN(B(R_D64A)); CHECK(ct.member[R_D64A] == 1);   /* swapped, in a zip */
    open_(R_COLOR); keys("3"); pick_("ALL.ZIP"); TITLE("No Color BASIC ROM in that zip."); ITEMS("1 OK"); OUT(CH_OPEN); CHECK(keys("1")); BODY("Z"); TAKEN(0);
    open_(R_EXT); keys("3"); pick_("BAD.ZIP"); TITLE("No Extended BASIC ROM in that zip.");                    /* not a zip at all */
    open_(R_D32); keys("3"); pick_("EMPTY.ZIP"); TITLE("No Dragon 32 BASIC ROM in that zip.");
    open_(R_D32); keys("3"); pick_("ONE.ZIP"); TITLE("No Dragon 32 BASIC ROM in that zip.");

    /* ---- Use this folder: every ROM-size file here and in the zips, set on its own row; rows already set stay ---- */
    reset(); mk("F", 0, 0);
    mkrom("F/A_D32.ROM", T_D32, 0x4000); mkrom("F/B_D32.ROM", 0xff7bf41eUL, 0x4000); mkrom("F/D64_1.BIN", T_D64A, 0x4000); mkrom("F/D64_2.BIN", T_D64B, 0x4000);
    mkrom("F/DDOS10.ROM", T_DDOS, 0x2000); mkrom("F/BAS13.ROM", T_COLOR, 0x2000); mkjunk("F/JUNK.ROM", 0x4000); mkjunk("F/NOTES.TXT", 0x4000);
    zc[0] = T_EXT; zs[0] = 0x2000; zc[1] = T_DISK; zs[1] = 0x2000; zc[2] = T_D64B; zs[2] = 0x4000; mkzip("F/MORE.ZIP", 3, zc, zs);
    open_(R_D32); keys("3"); statuses = 0;
    CHECK(keys("2")); OUT(CH_DONE); TAKEN(B(R_D32) | B(R_D64A) | B(R_D64B) | B(R_DDOS));                 /* the Dragon's rows, not the CoCo's */
    FILE_(R_D32, "F/A_D32.ROM"); FILE_(R_D64A, "F/D64_1.BIN"); FILE_(R_D64B, "F/D64_2.BIN"); FILE_(R_DDOS, "F/DDOS10.ROM"); FILE_(R_COLOR, "");
    CHECK(statuses > 0);                                                                          /* progress shown */
    open_(R_D64A); setrow(R_D32, "mine.rom"); keys("3"); CHECK(keys("2")); TAKEN(B(R_D64A) | B(R_D64B) | B(R_DDOS)); FILE_(R_D32, "mine.rom");   /* a row already set stays */
    open_(R_COLOR); keys("3"); CHECK(keys("2")); OUT(CH_DONE); TAKEN(B(R_COLOR) | B(R_EXT) | B(R_DISK));      /* the CoCo's rows; a zip's members too */
    FILE_(R_COLOR, "F/BAS13.ROM"); FILE_(R_EXT, "F/MORE.ZIP"); CHECK(ct.member[R_EXT] == 0 && ct.member[R_DISK] == 1 && ct.member[R_COLOR] == ZIP_NONE);
    open_(R_DISK); keys("3"); CHECK(keys("2")); TAKEN(B(R_COLOR) | B(R_EXT) | B(R_DISK));
    mk("F2", 0, 0); mkjunk("F2/J.ROM", 0x4000); mkjunk("F2/T.TXT", 0x4000); open_(R_D32); keys("4"); CHECK(keys("2")); TITLE("No ROM files recognised in this folder.");   /* nothing recognised */
    ITEMS("1 OK"); OUT(CH_OPEN); TAKEN(0); CHECK(keys("1")); BODY("F2"); CHECK(!ct.file[R_D32][0]);
    /* a zip that is not recognised, a file that is not 8 or 16 KiB: nothing */
    reset(); mkjunk("EIGHT.ROM", 0x2000); mkjunk("BIG.BIN", 0x8000); mk("EMPTY.ROM", (unsigned char *)"", 0); mk("T.ZIP", (unsigned char *)"short", 5);
    open_(R_D32); CHECK(keys("2")); TITLE("No ROM files recognised in this folder.");
    /* an empty folder, a folder that cannot be opened */
    reset(); open_(R_COLOR); CHECK(keys("2")); TITLE("No ROM files recognised in this folder.");

    /* ---- paths: the file's path must fit the 39 characters of the choice (never cut), a folder over 63 is not entered ---- */
    reset(); mk("AAAAAAAA", 0, 0); mk("AAAAAAAA/BBBBBBBB", 0, 0); mk("AAAAAAAA/BBBBBBBB/CCCCCCCC", 0, 0);       /* 26 characters */
    mkrom("AAAAAAAA/BBBBBBBB/CCCCCCCC/ABCDEFGH.ROM", T_D32, 0x4000);     /* 26 + 1 + 12 = 39: fits */
    mkrom("AAAAAAAA/BBBBBBBB/CCCCCCCC/ABCDEFGHI.ROM", T_D32, 0x4000);    /* 40: too long (not a short name, but the layer gives what the card gives) */
    mkrom("AAAAAAAA/BBBBBBBB/CCCCCCCC/A.ROM", 0xff7bf41eUL, 0x4000);
    open_(R_D32); keys("3333"); BODY("AAAAAAAA/BBBBBBBB/CCCCCCCC");
    ITEMS("1 Switch to D:|2 Use this folder|3 ABCDEFGH.ROM|4 ABCDEFGHI.ROM|5 A.ROM");
    pick_("ABCDEFGH.ROM"); OUT(CH_DONE); CHECK(strlen(ct.file[R_D32]) == 39); FILE_(R_D32, "AAAAAAAA/BBBBBBBB/CCCCCCCC/ABCDEFGH.ROM");
    open_(R_D32); keys("333"); pick_("ABCDEFGHI.ROM"); TITLE("That path is too long (39 characters at most). Use a shorter one."); OUT(CH_OPEN); TAKEN(0); CHECK(!ct.file[R_D32][0]);
    CHECK(keys("1")); BODY("AAAAAAAA/BBBBBBBB/CCCCCCCC");
    /* Use this folder: the file that fits is set, the other is reported */
    CHECK(keys("2")); TITLE("That path is too long (39 characters at most). Use a shorter one."); OUT(CH_OPEN); CHECK(keys("1")); OUT(CH_DONE); TAKEN(B(R_D32));
    FILE_(R_D32, "AAAAAAAA/BBBBBBBB/CCCCCCCC/ABCDEFGH.ROM");
    /* only long ones: back to the list */
    reset(); mk("AAAAAAAAA", 0, 0); mk("AAAAAAAAA/BBBBBBBBB", 0, 0); mk("AAAAAAAAA/BBBBBBBBB/CCCCCCCCC", 0, 0); mk("AAAAAAAAA/BBBBBBBBB/CCCCCCCCC/DDDDDDD", 0, 0);
    mkrom("AAAAAAAAA/BBBBBBBBB/CCCCCCCCC/DDDDDDD/ABCDEFGH.ROM", T_D32, 0x4000);        /* the folder is 37 characters: entered; the file 51 */
    open_(R_D32); keys("3333"); BODY("../BBBBBBBBB/CCCCCCCCC/DDDDDDD");
    CHECK(keys("2")); TITLE("That path is too long (39 characters at most). Use a shorter one."); CHECK(keys("1")); OUT(CH_OPEN); TAKEN(0); BODY("../BBBBBBBBB/CCCCCCCCC/DDDDDDD");

    /* ---- jf_cwd: the start folder is a place in the tree: DELETE goes up folder by folder to the card's root ---- */
    reset(); cwdp = "C:/start"; mk("SUB", 0, 0); mkrom("SUB/S.ROM", T_D32, 0x4000); mkrom("IN.ROM", T_D32, 0x4000); mkrom("C:/ROOT.ROM", T_D32, 0x4000);
    mkrom("D:/DD.ROM", T_D32, 0x4000); mk("C:/startx", 0, 0); mkrom("C:/startx/X.ROM", T_D32, 0x4000);
    open_(R_D32); BODY("C:/start"); ITEMS("1 Switch to D:|2 Use this folder|3 SUB/|4 IN.ROM");
    CHECK(keys("d")); BODY("C:/"); OUT(CH_OPEN); CHECK(keys("d")); OUT(CH_CANCEL);          /* start, the root, then back to the screen */
    open_(R_D32); keys("3"); BODY("C:/start/SUB"); pick_("S.ROM"); OUT(CH_DONE); FILE_(R_D32, "SUB/S.ROM");   /* below the start folder: relative */
    open_(R_D32); pick_("IN.ROM"); OUT(CH_DONE); FILE_(R_D32, "IN.ROM");
    open_(R_D32); keys("d"); pick_("ROOT.ROM"); OUT(CH_DONE); FILE_(R_D32, "C:/ROOT.ROM");  /* above it: whole */
    open_(R_D32); keys("d"); keys("1"); BODY("D:/"); pick_("DD.ROM"); OUT(CH_DONE); FILE_(R_D32, "D:/DD.ROM");
    open_(R_D32); keys("d"); pick_("startx/"); BODY("C:/startx"); pick_("X.ROM"); OUT(CH_DONE); FILE_(R_D32, "C:/startx/X.ROM");   /* not below C:/start */
    open_(R_D32); keys("d"); keys("2"); OUT(CH_DONE); TAKEN(B(R_D32)); FILE_(R_D32, "C:/ROOT.ROM");     /* Use this folder in the root */
    /* the start folder is the root: its files are relative; a start folder of 40 characters or more: whole paths (and the 39 rule) */
    reset(); cwdp = "C:/"; mkrom("C:/ROOT.ROM", T_D32, 0x4000); open_(R_D32); BODY("C:/"); pick_("ROOT.ROM"); FILE_(R_D32, "ROOT.ROM");
    OUT(CH_DONE);
    reset(); cwdp = "C:/AAAAAAAAAAAAAAAAAAAA/BBBBBBBBBBBBBBBBBBB"; mk("C:/AAAAAAAAAAAAAAAAAAAA", 0, 0); mk(cwdp, 0, 0); mkrom("C:/AAAAAAAAAAAAAAAAAAAA/BBBBBBBBBBBBBBBBBBB/A.ROM", T_D32, 0x4000);
    open_(R_D32); BODY("..AAAAAAAA/BBBBBBBBBBBBBBBBBBB"); pick_("A.ROM"); TITLE("That path is too long (39 characters at most). Use a shorter one."); OUT(CH_OPEN);
    reset(); cwdp = "C:/AAAAAAAAAAAAAAAAAAAA/BBBBBBBBBBBBBB"; mk("C:/AAAAAAAAAAAAAAAAAAAA", 0, 0); mk(cwdp, 0, 0); mkrom("C:/AAAAAAAAAAAAAAAAAAAA/BBBBBBBBBBBBBB/A.ROM", T_D32, 0x4000);
    open_(R_D32); pick_("A.ROM"); OUT(CH_DONE); FILE_(R_D32, "A.ROM");        /* the folder is 38 characters, the whole path 44: relative, it fits */

    /* ---- BREAK asks first; DELETE is No / OK; keys that do nothing ---- */
    reset(); mk("S", 0, 0); mkjunk("S/J.ROM", 0x4000);
    open_(R_D32); keys("3");
    CHECK(keys("b")); TITLE("Quit the installer?"); ITEMS("1 Yes|2 No"); BAR(1); OUT(CH_OPEN);
    CHECK(!keys("b")); CHECK(!keys("3")); CHECK(!keys("n"));
    CHECK(keys("2")); BODY("S"); ITEMS("1 Switch to D:|2 Use this folder|3 J.ROM"); BAR(2);       /* No: the list as it was */
    keys("b"); CHECK(keys("d")); BODY("S"); OUT(CH_OPEN);                                       /* DELETE = No */
    keys("b"); CHECK(keys("1")); OUT(CH_QUIT);
    open_(R_D32); keys("3"); pick_("J.ROM"); TITLE("This file is not a Dragon 32 BASIC ROM that the installer can recognise. Use it anyway?");
    keys("b"); TITLE("Quit the installer?"); CHECK(keys("2")); TITLE("This file is not a Dragon 32 BASIC ROM that the installer can recognise. Use it anyway?");   /* back under it */
    CHECK(!keys("3")); CHECK(!ch_answer(A_ENTER)); CHECK(!ch_answer(A_ANY)); CHECK(!keys("n")); CHECK(!keys("u"));
    keys("2"); open_(R_D32); keys("3");
    CHECK(!ch_answer(0)); CHECK(!keys("4")); CHECK(!keys("9")); CHECK(!ch_answer(A_ENTER)); CHECK(!ch_answer(A_ANY)); CHECK(!ch_answer(A_UP));    /* ENTER is the bar's number: the caller maps it */
    pick_("J.ROM"); keys("1"); OUT(CH_DONE);
    open_(R_D32); keys("3"); pick_("J.ROM"); CHECK(!keys("n")); CHECK(!ch_answer(A_ANY));                   /* the question waits for 1, 2 or DELETE */
    keys("b"); keys("b"); TITLE("Quit the installer?");

    /* ---- rom.c: the table by size, the content tests, a zip's directory ---- */
    CHECK(rom_crc(T_D32, 0x4000) == R_D32); CHECK(rom_crc(T_D32, 0x2000) == -1); CHECK(rom_crc(0, 0x4000) == -1);
    CHECK(rom_crc(T_D64BAD, 0x4000) == (R_D64A | RBAD)); CHECK(rom_crc(0x6111a086UL, 0x2000) == (R_EXT | RBAD));
    CHECK(rom_crc(T_DDOS, 0x2000) == R_DDOS); CHECK(rom_crc(T_COLOR, 0x2000) == R_COLOR); CHECK(rom_crc(T_DISK, 0x2000) == R_DISK);
    reset(); { static unsigned char b[0x4000]; int h;
#define SCAN(size, k) do { h = jf_open("f", 1); CHECK(rom_scan(h, size) == (k)); jf_close(h); } while (0)
        memset(b, 0x22, sizeof b);
        b[0x1FFE] = 0xB0; mk("f", b, 0x2000); SCAN(0x2000, -1); fs[nfs - 1].path[0] = 'x';
        memcpy(b, "EX", 2); mk("f", b, 0x2000); SCAN(0x2000, R_EXT); fs[nfs - 1].path[0] = 'x';
        memcpy(b, "DK", 2); mk("f", b, 0x2000); SCAN(0x2000, R_DDOS); fs[nfs - 1].path[0] = 'x';
        mk("f", b, 0x4000); SCAN(0x4000, R_DDOS); fs[nfs - 1].path[0] = 'x';                       /* DragonDOS up to 16 KiB */
        memcpy(b + 30, "COLOR", 5); mk("f", b, 0x2000); SCAN(0x2000, R_DISK); fs[nfs - 1].path[0] = 'x';
        memcpy(b, "XX", 2); mk("f", b, 0x2000); SCAN(0x2000, R_COLOR); fs[nfs - 1].path[0] = 'x';      /* COLOR in the first KiB, reset vector in 8000-FFFF: Color BASIC */
        b[0x1FFE] = 0x90; mk("f", b, 0x2000); SCAN(0x2000, -1); fs[nfs - 1].path[0] = 'x';              /* the vector outside A000-BFFF */
        b[0x1FFE] = 0xB0; memset(b + 30, 0x22, 5); memcpy(b + 1010, "COLOR", 5); mk("f", b, 0x2000); SCAN(0x2000, -1); fs[nfs - 1].path[0] = 'x';   /* COLOR after the first 1000 bytes */
        memset(b, 0x22, sizeof b); b[0x3FFE] = 0x7F; mk("f", b, 0x4000); SCAN(0x4000, -1); fs[nfs - 1].path[0] = 'x';   /* 16 KiB: vector below 8000 */
        b[0x3FFE] = 0x9F; mk("f", b, 0x4000); SCAN(0x4000, R_D32); fs[nfs - 1].path[0] = 'x';
        b[100] = 0xFF; b[101] = 6; mk("f", b, 0x4000); SCAN(0x4000, R_D64A); fs[nfs - 1].path[0] = 'x';      /* the Dragon 64's ACIA (FF 06) */
        b[100] = b[101] = 0x22; b[0x3FFE] = 0xC1; mk("f", b, 0x4000); SCAN(0x4000, R_D64B); fs[nfs - 1].path[0] = 'x';
        mkrom("f", T_D32, 0x4000); SCAN(0x4000, R_D32); fs[nfs - 1].path[0] = 'x';                       /* the table first */
        mkrom("f", T_D64BAD, 0x4000); SCAN(0x4000, R_D64A | RBAD);
    }
    { struct zdir z; int h;
        reset(); zc[0] = 7; zs[0] = 70; zc[1] = 8; zs[1] = 80; zc[2] = 9; zs[2] = 90; mkzip("z", 3, zc, zs); mk("e", (unsigned char *)"", 0);
        h = jf_open("z", 1); CHECK(zip_open(h, jf_size(h), &z) == 3);
        CHECK(zip_next(h, &z) && z.crc == 7 && z.size == 70 && z.i == 1); CHECK(zip_next(h, &z) && z.crc == 8 && z.size == 80);
        CHECK(zip_next(h, &z) && z.crc == 9 && z.size == 90 && z.i == 3); CHECK(!zip_next(h, &z)); jf_close(h);
        h = jf_open("e", 1); CHECK(zip_open(h, 0, &z) == 0); CHECK(!zip_next(h, &z)); jf_close(h);
    }
    printf("chooser: %d checks, %d failed\n", checks, failed);
    return failed ? 1 : 0;
}
