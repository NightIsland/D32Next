/* test_flow.c - host tests of flow.c: one test per row of every answer table
   in docs/investigations/installer-c.md, plus reachability and no dead ends. GPLv3. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "flow.h"

static struct inputs in;
static struct flow f;
static struct choice ch;
static struct view v;
static int count, fails;
static int seen[S_COUNT];

/* the happy path: both packages good, nothing installed, space, Dragon 32 +
   DragonDOS and Color BASIC found */
static void setup(void)
{
    int i;
    memset(&in, 0, sizeof in);
    in.os_ok = in.machines = in.browser_ok = 1;
    strcpy(in.osver, "2.10a");
    strcpy(in.ver, "1.2");
    strcpy(in.instver[0], "1.1"); strcpy(in.instver[1], "1.1");
    in.space_need = 1465; in.space_free = 635;
    in.space = SP_BOTH;
    in.rom[R_D32] = in.rom[R_DDOS] = in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 1;
    memset(&ch, 0, sizeof ch);
    for (i = 0; i < R_COUNT; i++) { strcpy(ch.file[i], rom_file[i]); ch.member[i] = ZIP_NONE; }
    flow_init(&f, &in, &ch);
}

/* feed keys: e ENTER, d DELETE, b BREAK, a any key, 1-9 items, D work done, F work fails */
static void keys(const char *k)
{
    for (; *k; k++) {
        if (*k == 'D') flow_event(&f, EV_DONE);
        else if (*k == 'F') flow_event(&f, EV_FAIL);
        else flow_answer(&f, *k == 'e' ? A_ENTER : *k == 'd' ? A_DELETE : *k == 'b' ? A_BREAK :
                         *k == 'a' ? A_ANY : *k - '0');
        if (f.want) {           /* the placeholder file chooser: the slot's standard file, or nothing */
            int r = f.want - 1;
            if (in.browser_ok) { strcpy(ch.file[r], rom_file[r]); ch.member[r] = ZIP_NONE; ch.kept[r] = 0; }
            flow_rom(&f, r, in.browser_ok);
        }
        seen[f.screen] = 1;
    }
}

static void fail(const char *what, int line, const char *got, const char *want)
{
    fails++;
    printf("FAIL line %d: %s: got [%s] want [%s]\n", line, what, got, want);
}

/* the screen the flow is on */
#define SCR(w) do { count++; if (strcmp(flow_name(f.screen), w)) fail("screen", __LINE__, flow_name(f.screen), w); } while (0)
/* the menu offered: items joined by |, a dimmed one with a leading ~ */
#define MENU(w) do { char m[400] = ""; int i; count++; flow_view(&f, &v); \
    for (i = 0; i < v.nitem; i++) { if (i) strcat(m, "|"); if (v.item[i].dim) strcat(m, "~"); strcat(m, v.item[i].text); } \
    if (strcmp(m, w)) fail("menu", __LINE__, m, w); } while (0)
/* the bar's item, the title and body text */
#define BAR(n) do { count++; flow_view(&f, &v); if (v.bar != n) fail("bar", __LINE__, "other", "expected"); } while (0)
#define HAS(s) do { count++; flow_view(&f, &v); if (!strstr(v.title, s) && !strstr(v.body, s)) fail("text", __LINE__, v.body, s); } while (0)
#define HASNOT(s) do { count++; flow_view(&f, &v); if (strstr(v.title, s) || strstr(v.body, s)) fail("text absent", __LINE__, v.body, s); } while (0)

static const char *M_YN = "1 Yes|2 No";

int main(void)
{
    int i, j, n, walk;
    unsigned seed = 1;

    /* ---- screen 1 ---- */
    setup(); SCR("1"); HAS("D32Next 1.2 installer"); HAS("Dragon 32/64 and Tandy CoCo 1/2");
    keys("e"); SCR("2");
    setup(); keys("b"); SCR("quit");
    setup(); keys("d"); SCR("1");
    setup(); in.pkg[1] = P_NONE; flow_init(&f, &in, &ch); HAS("installs the Dragon 32/64 core");
    setup(); in.pkg[0] = P_DAMAGED; flow_init(&f, &in, &ch); HAS("installs the Tandy CoCo 1/2 core");

    /* ---- screen 2: the checks ---- */
    setup(); keys("e"); HAS("NextZXOS 2.10a"); HAS("Packages: Dragon, CoCo"); HAS("No previous install");
    HAS("ROMs: Dragon 32, DragonDOS"); HAS("ROMs: Color BASIC"); HAS("Free space                  ok");
    /* C1 */
    setup(); in.os_ok = 0; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("needs NextZXOS 2.07 or later"); HASNOT("Packages");
    /* C2 */
    setup(); in.machines = 0; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("no machines folder"); HASNOT("Packages");
    /* C3: none/finished: no line; unfinished: restored line; undo fails: stop */
    setup(); in.journal = J_NONE_FOUND; flow_init(&f, &in, &ch); keys("e"); SCR("2"); HASNOT("Restored");
    setup(); in.journal = J_FINISHED; flow_init(&f, &in, &ch); keys("e"); SCR("2"); HASNOT("Restored");
    setup(); in.journal = J_UNFINISHED; strcpy(in.jver[0], "1.1"); flow_init(&f, &in, &ch); keys("e"); SCR("2"); HAS("Restored Dragon 32/64 1.1   ok"); HASNOT("Restored Tandy");
    setup(); in.journal = J_UNFINISHED; strcpy(in.jver[0], "1.1"); strcpy(in.jver[1], "-"); flow_init(&f, &in, &ch); keys("e"); HAS("Restored Dragon 32/64 1.1   ok"); HAS("Restored Tandy CoCo 1/2     ok");
    setup(); in.journal = J_UNDO_FAILS; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("could not be undone"); HAS("journal.txt"); HASNOT("Packages");
    /* C4 */
    setup(); in.pkg[1] = P_NONE; flow_init(&f, &in, &ch); keys("e"); SCR("2"); HAS("Package: Dragon"); HASNOT("Tandy CoCo");
    setup(); in.pkg[0] = P_NONE; flow_init(&f, &in, &ch); keys("e"); SCR("2"); HAS("Package: CoCo"); HASNOT("Dragon 32/64");
    setup(); in.pkg[0] = in.pkg[1] = P_NONE; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("package is not in this folder"); HASNOT("is for 1.1");
    setup(); in.pkg[0] = P_OTHER; in.pkg[1] = P_NONE; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("D32Next-1.1-Dragon.zip is for 1.1: use the installer that came with it.");
    setup(); in.pkg[1] = P_DAMAGED; flow_init(&f, &in, &ch); keys("e"); SCR("2"); HAS("D32Next-1.2-CoCo.zip is damaged: download it again"); HAS("Package: Dragon");
    setup(); in.pkg[0] = P_DAMAGED; in.pkg[1] = P_DAMAGED; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("Dragon.zip is damaged"); HAS("package is not in this folder");
    /* C5: every row of the table */
    setup(); in.inst[0] = I_NONE; flow_init(&f, &in, &ch); keys("e"); HAS("Dragon 32/64\n No previous install");
    setup(); in.inst[0] = I_OLDER; flow_init(&f, &in, &ch); keys("e"); HAS(" v1.1 is already installed");
    setup(); in.inst[0] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e"); HAS(" v1.2 is already installed");
    setup(); in.inst[0] = I_SAME_DIFFERS; flow_init(&f, &in, &ch); keys("e"); HAS(" v1.2 is installed: repair");
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); flow_init(&f, &in, &ch); keys("e"); HAS(" v1.3 is already installed and newer");
    /* C6 */
    setup(); in.space = SP_DRAGON; flow_init(&f, &in, &ch); keys("e"); HAS("Free space: no room for CoCo");
    setup(); in.space = SP_COCO; flow_init(&f, &in, &ch); keys("e"); HAS("Free space: no room for Dragon");
    setup(); in.space = SP_EITHER; flow_init(&f, &in, &ch); keys("e"); HAS("Free space: one core only"); HASNOT("no room"); keys("e"); SCR("3a");
    MENU("1 Dragon 32/64      new|2 Tandy CoCo 1/2    new"); BAR(0); keys("3"); SCR("3a"); keys("2"); SCR("4"); HAS("Unpacking Tandy"); HASNOT("Unpacking Dragon"); /* no Both */
    setup(); in.space = SP_NOTHING; flow_init(&f, &in, &ch); keys("e"); SCR("2s"); HAS("C: needs 1.5 MB free for the Dragon core and has 0.6 MB.");
    setup(); in.space = SP_NOTHING; in.space_core = CORE_COCO; in.space_need = 2200; in.space_free = 880; flow_init(&f, &in, &ch); keys("e"); HAS("C: needs 2.2 MB free for the CoCo core and has 0.8 MB.");
    setup(); strcpy(in.ver, "2.0"); strcpy(in.instver[0], "9.9"); in.inst[0] = I_NEWER; flow_init(&f, &in, &ch); SCR("1"); HAS("D32Next 2.0 installer"); keys("e"); HAS(" v9.9 is already installed and newer"); keys("ee1"); SCR("3b"); HAS("v9.9 of Dragon 32/64 is already installed. Replace it with v2.0?"); MENU("1 Yes, replace it|2 No, keep v9.9");
    setup(); strcpy(in.ver, "2.0"); in.inst[0] = I_SAME_DIFFERS; in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e"); HAS(" v2.0 is installed: repair"); HAS(" v2.0 is already installed"); keys("ee"); SCR("4"); keys("D"); HAS("Dragon 32/64 2.0 repaired.");
    setup(); strcpy(in.instver[0], "1.0"); in.inst[0] = I_OLDER; flow_init(&f, &in, &ch); keys("e"); HAS(" v1.0 is already installed"); keys("e"); MENU("1 Dragon 32/64      update 1.0|2 Tandy CoCo 1/2    new|3 Both");
    setup(); in.space = SP_COCO; in.inst[0] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e"); HAS("Free space                  ok"); /* only one core unpacks */
    /* C7: the ROM lines */
    setup(); in.rom[R_DDOS] = 0; in.rom[R_D64A] = in.rom[R_D64B] = 1; in.rom[R_EXT] = 1; flow_init(&f, &in, &ch); keys("e");
    HAS("ROMs: Dragon 32, Dragon 64"); HASNOT("DragonDOS"); HAS("ROMs: Color BASIC, Ext. BASIC");
    setup(); memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("e"); HAS("ROMs: none yet"); HASNOT("missing");
    setup(); memset(in.rom, 0, sizeof in.rom); in.rom[R_D64A] = 1; flow_init(&f, &in, &ch); keys("e"); HAS("ROMs: D64 ROM 1");

    /* ---- after the checks ---- */
    setup(); keys("e"); SCR("2"); keys("e"); SCR("3a");                      /* two cores have a job */
    setup(); in.space = SP_DRAGON; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); HAS("Unpacking Dragon 32/64"); HASNOT("Unpacking Tandy"); /* room for one only: no menu of one, that core goes on */
    setup(); in.inst[0] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); /* one job, no choices */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee"); SCR("3b"); /* one core, newer */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee"); SCR("3c"); /* Dragon ROMs missing */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee"); SCR("3d"); /* CoCo ROMs missing */
    setup(); in.inst[0] = in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e"); SCR("2n"); /* nothing to do */
    setup(); in.os_ok = 0; flow_init(&f, &in, &ch); keys("e"); SCR("2s");
    setup(); keys("ed"); SCR("1");                                            /* DELETE */
    setup(); keys("eb"); SCR("quit?"); MENU("1 Yes|2 No"); BAR(1); keys("2"); SCR("2"); /* BREAK, No */
    setup(); keys("eb1"); SCR("quit");                                        /* BREAK, Yes */
    setup(); keys("ebd"); SCR("2");                                           /* DELETE in the confirm = No */
    setup(); keys("e5"); SCR("2");                                            /* digits mean nothing on 2 */
    /* 2s and 2n: any key */
    setup(); in.os_ok = 0; flow_init(&f, &in, &ch); keys("ea"); SCR("quit");
    setup(); in.os_ok = 0; flow_init(&f, &in, &ch); keys("eb"); SCR("quit");
    setup(); in.inst[0] = in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ea"); SCR("quit");
    setup(); in.inst[0] = in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e1"); SCR("quit");
    setup(); in.inst[0] = in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("e"); HAS("Dragon 32/64 1.2 is already installed and set up."); HAS("Tandy CoCo 1/2 1.2 is already installed and set up.");

    /* ---- 3a: which core ---- */
    setup(); in.inst[0] = I_OLDER; flow_init(&f, &in, &ch); keys("ee");
    SCR("3a"); MENU("1 Dragon 32/64      update 1.1|2 Tandy CoCo 1/2    new|3 Both"); BAR(2);
    setup(); in.inst[0] = I_SAME_DIFFERS; in.inst[1] = I_NEWER; strcpy(in.instver[1], "1.3"); flow_init(&f, &in, &ch); keys("ee");
    MENU("1 Dragon 32/64      repair 1.2|2 Tandy CoCo 1/2    newer 1.3|3 Both");
    setup(); in.space = SP_DRAGON; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); HASNOT("Unpacking Tandy"); /* only the Dragon fits: no 3a */
    setup(); in.space = SP_COCO; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); HASNOT("Unpacking Dragon"); /* only the CoCo fits: no 3a */
    setup(); in.inst[0] = I_SAME_OK; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee"); MENU("1 Dragon 32/64      set up ROMs|2 Tandy CoCo 1/2    new|3 Both");
    setup(); in.space = SP_NOTHING; in.inst[0] = I_SAME_OK; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("e"); HAS("Free space: no room for CoCo"); keys("e"); SCR("3c"); /* the ROMs-only core needs no room and is the only one left: straight to its ROMs */
    HASNOT("Unpacking");
    setup(); keys("ee1"); SCR("4"); HAS("Unpacking Dragon 32/64"); HASNOT("Unpacking Tandy");     /* answer 1 */
    setup(); keys("ee2"); SCR("4"); HAS("Unpacking Tandy CoCo 1/2"); HASNOT("Unpacking Dragon");   /* answer 2 */
    setup(); keys("ee3"); SCR("4"); HAS("Unpacking Dragon 32/64"); HAS("Unpacking Tandy CoCo 1/2");/* answer 3 */
    setup(); keys("ee4"); SCR("3a");                                                                /* no such item */
    setup(); in.space = SP_DRAGON; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); HASNOT("Unpacking Tandy");   /* no Both (and no menu) without space for both */
    setup(); keys("eed"); SCR("2");                                                                 /* DELETE */
    setup(); keys("eeb"); SCR("quit?"); keys("2"); SCR("3a"); keys("b1"); SCR("quit");              /* BREAK */
    /* each core in turn: newer: 3b; ROMs missing: 3c/3d; then 4 */
    setup(); in.inst[0] = in.inst[1] = I_NEWER; strcpy(in.instver[0], "1.3"); strcpy(in.instver[1], "1.3"); strcpy(in.instver[1], "1.3"); memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee3");
    SCR("3b"); HAS("v1.3 of Dragon 32/64"); keys("1"); SCR("3c"); in.browser_ok = 1; keys("1"); keys("5"); SCR("3b"); HAS("v1.3 of Tandy CoCo 1/2");
    keys("1"); SCR("3d");

    /* ---- 3b: replace a newer version ---- */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee");
    SCR("3b"); MENU("1 Yes, replace it|2 No, keep v1.3"); BAR(1); HAS("v1.3 of Dragon 32/64 is already installed. Replace it with v1.2?");
    keys("1"); SCR("4");                                                    /* Yes, ROMs there: work */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; in.rom[R_D32] = 0; flow_init(&f, &in, &ch); keys("ee1"); SCR("3c"); /* Yes, ROMs missing */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee2"); SCR("2n");   /* No, nothing else to do */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee2"); HAS("Dragon 32/64 1.3 is already installed (newer)");
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); flow_init(&f, &in, &ch); keys("ee3"); SCR("3b"); keys("2"); SCR("4"); HAS("Unpacking Tandy CoCo 1/2"); HASNOT("Unpacking Dragon"); /* No, the other core still to do */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); flow_init(&f, &in, &ch); keys("ee1"); keys("3"); SCR("3b"); keys("1"); SCR("4"); /* both newer path via 3a: Dragon 3b, CoCo none */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("eed"); SCR("2");   /* DELETE: to 2 (single core) */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); flow_init(&f, &in, &ch); keys("ee3d"); SCR("3a");                          /* DELETE: to 3a */
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("eeb"); SCR("quit?"); keys("2"); SCR("3b"); keys("b1"); SCR("quit");
    setup(); in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); in.inst[1] = I_SAME_OK; flow_init(&f, &in, &ch); keys("ee3"); SCR("3b");  /* no item 3 */

    /* ---- 3c: Dragon ROM files ---- */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee");
    SCR("3c"); MENU(" 1 BASIC ROM   needed   not set| 2 BASIC ROM 1 needed   not set| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   optional not set");
    BAR(0); HAS("Dragon ROM files"); HAS("Fill in one machine, or both.");
    keys("5"); SCR("3c");                               /* Done is absent until a machine is complete */
    keys("1"); MENU(" 1 BASIC ROM   d32.rom| 2 BASIC ROM 1 needed   not set| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   optional not set| 5 Done"); BAR(4);
    keys("4"); MENU(" 1 BASIC ROM   d32.rom| 2 BASIC ROM 1 needed   not set| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   ddos10.rom| 5 Done");
    keys("5"); SCR("4");                                /* Done, no CoCo ROMs needed */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee23"); MENU(" 1 BASIC ROM   needed   not set| 2 BASIC ROM 1 d64_1.rom| 3 BASIC ROM 2 d64_2.rom| 4 DragonDOS   optional not set| 5 Done");
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee2"); MENU(" 1 BASIC ROM   needed   not set| 2 BASIC ROM 1 d64_1.rom| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   optional not set"); /* ROM 1 alone: not complete */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; in.browser_ok = 0; flow_init(&f, &in, &ch); keys("ee1"); SCR("3c"); keys("5"); SCR("3c"); /* SPACE/BREAK in the Browser: nothing changed */
    MENU(" 1 BASIC ROM   needed   not set| 2 BASIC ROM 1 needed   not set| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   optional not set");
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_D64A] = in.rom[R_D64B] = 1; flow_init(&f, &in, &ch); keys("ee"); SCR("4"); /* a found machine: 3c skipped */
    setup(); memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee3"); keys("15"); SCR("3d"); /* CoCo's screens follow */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee1d"); SCR("2"); /* DELETE: previous screen */
    setup(); in.inst[0] = I_SAME_OK; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee1"); keys("1"); keys("5"); SCR("4"); /* via 3a */
    setup(); memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee1"); SCR("3c"); keys("1d"); SCR("3a"); keys("1"); SCR("3c");
    MENU(" 1 BASIC ROM   d32.rom| 2 BASIC ROM 1 needed   not set| 3 BASIC ROM 2 needed   not set| 4 DragonDOS   optional not set| 5 Done"); /* the choices made here are kept */
    setup(); in.pkg[1] = P_NONE; in.inst[0] = I_NEWER; strcpy(in.instver[0], "1.3"); memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee1"); SCR("3c"); keys("d"); SCR("3b"); /* DELETE to 3b */
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("eeb"); SCR("quit?"); keys("2"); SCR("3c"); keys("b1"); SCR("quit");
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee"); flow_view(&f, &v); count++;
    if (strcmp(v.item[0].pre, "Dragon 32") || strcmp(v.item[1].pre, "Dragon 64") || strcmp(v.item[3].pre, "Both")) fail("3c headings", __LINE__, v.item[1].pre, "Dragon 64");
    setup(); in.pkg[1] = P_NONE; memset(in.rom, 0, sizeof in.rom); in.rom[R_COLOR] = 1; flow_init(&f, &in, &ch); keys("ee1"); keys("6"); SCR("3c");

    /* ---- 3d-3f: CoCo ROM files ---- */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee");
    SCR("3d"); HAS("Tandy CoCo ROM files"); HAS("Color BASIC is needed."); MENU("1 Choose the Color BASIC ROM"); BAR(0);
    keys("1"); SCR("3e"); HAS("Extended BASIC is optional."); HAS("Disk BASIC needs it."); MENU("1 Choose the Extended BASIC ROM|2 Skip");
    keys("1"); SCR("3f"); HAS("Disk BASIC is optional."); MENU("1 Choose the Disk BASIC ROM|2 Skip");
    keys("1"); SCR("4");                                                    /* 3f set -> 4 */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee11"); SCR("3f"); keys("2"); SCR("4"); /* 3f skip -> 4 */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee12"); SCR("4");                       /* 3e skip -> 4, no 3f */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("eed"); SCR("2");                       /* 3d DELETE */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee11d"); SCR("3e");                    /* 3f DELETE -> 3e */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee1d"); SCR("3d");                      /* 3e DELETE -> 3d */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; in.browser_ok = 0; flow_init(&f, &in, &ch); keys("ee1"); SCR("3d");   /* Browser left: stay */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee2"); SCR("3d");
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee1b"); SCR("quit?"); keys("2"); SCR("3e"); keys("b1"); SCR("quit");
    /* a ROM found by C7: its screen is skipped */
    setup(); in.pkg[0] = P_NONE; in.rom[R_EXT] = 1; in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee"); SCR("3f");                           /* Color + Ext found: Disk BASIC only */
    setup(); in.pkg[0] = P_NONE; in.inst[1] = I_SAME_OK; in.rom[R_EXT] = in.rom[R_DISK] = 1; flow_init(&f, &in, &ch); keys("e"); SCR("2n");           /* all found, nothing to do */
    setup(); in.pkg[0] = P_NONE; in.rom[R_EXT] = in.rom[R_DISK] = 1; flow_init(&f, &in, &ch); keys("ee"); SCR("4");
    setup(); in.pkg[0] = P_NONE; in.inst[1] = I_OLDER; in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee"); SCR("4");                                                  /* an update never asks the optional ones */
    setup(); in.pkg[0] = P_NONE; in.rom[R_EXT] = in.rom[R_DISK] = 0; flow_init(&f, &in, &ch); keys("ee"); SCR("3e");                                           /* a new install asks the optional ones */
    setup(); in.pkg[0] = P_NONE; in.rom[R_COLOR] = in.rom[R_EXT] = in.rom[R_DISK] = 0; in.rom[R_DISK] = 1; flow_init(&f, &in, &ch); keys("ee11"); SCR("4");    /* Disk found: 3f skipped */
    /* both cores need ROMs: the Dragon's screen first */
    setup(); memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee3"); SCR("3c"); keys("15"); SCR("3d");
    setup(); memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee3"); SCR("3c"); keys("15d"); SCR("3c");

    /* ---- screen 4: work ---- */
    setup(); keys("ee1"); SCR("4"); HAS("Installing"); HAS("Unpacking Dragon 32/64"); HAS("Installing the core"); HAS("Tidying up"); HAS("Setting up ROM files");
    setup(); keys("ee1"); keys("d"); SCR("4");                                  /* no way back once the work started */
    setup(); in.inst[0] = I_SAME_OK; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee115"); SCR("4"); HAS("Setting up ROM files"); HASNOT("Unpacking Dragon");
    setup(); keys("ee1D"); SCR("5"); HAS("Done"); HAS("Dragon 32/64 1.2 installed."); HAS("ROM files: Dragon 32, DragonDOS."); HAS("Next: open the Cores menu and choose Dragon 32/64.");
    setup(); in.inst[0] = I_OLDER; flow_init(&f, &in, &ch); keys("ee1D"); HAS("Dragon 32/64 updated to 1.2.");
    setup(); in.inst[0] = I_SAME_DIFFERS; flow_init(&f, &in, &ch); keys("ee1D"); HAS("Dragon 32/64 1.2 repaired.");
    setup(); keys("ee3D"); HAS("Tandy CoCo 1/2 1.2 installed."); HAS("choose the core.");
    setup(); in.inst[0] = I_SAME_OK; memset(in.rom, 0, sizeof in.rom); flow_init(&f, &in, &ch); keys("ee115D"); HAS("Dragon 32/64 ROM files set up.");
    keys("a"); SCR("quit");
    setup(); keys("ee1b"); SCR("stop?"); HAS("Stop, and put the old core back?"); MENU("1 Yes|2 No"); BAR(1);   /* BREAK */
    keys("2"); SCR("4"); keys("D"); SCR("5"); HAS("Dragon 32/64 1.2 installed.");                                   /* No: the work goes on */
    setup(); keys("ee1b1"); SCR("5"); HAS("The install did not finish. The old core is back as it was."); HAS("You stopped it."); HASNOT("could not be undone"); /* Yes: undone */
    setup(); keys("ee1F"); SCR("5"); HAS("The install did not finish. The old core is back as it was."); HAS("could not be written");  /* failure */
    setup(); in.work = W_UNDO_FAILS; flow_init(&f, &in, &ch); keys("ee1F"); SCR("5"); HAS("The install stopped and could not be undone. Run the installer again: it will finish putting the old core back.");
    setup(); in.undo_fails = 1; flow_init(&f, &in, &ch); keys("ee1b1"); SCR("5"); HAS("could not be undone");              /* BREAK, Yes, undo fails */
    setup(); keys("ee1b"); keys("3"); SCR("stop?"); keys("d"); SCR("4");                                           /* only 1 and 2; DELETE = No */
    setup(); keys("ee1a"); SCR("4");                                                                                /* a key is not an answer */
    /* ---- screen 5: any key ---- */
    setup(); keys("ee1Da"); SCR("quit");
    setup(); keys("ee1Db"); SCR("quit");
    setup(); keys("ee1b1a"); SCR("quit");

    printf("%d table-row and screen checks\n", count);
    /* ---- every screen reachable, and no dead ends: random walks over random scenarios ---- */
    memset(seen, 0, sizeof seen);
    for (walk = 0; walk < 30000; walk++) {
        setup();
        seed = seed * 1103515245u + 12345u;
        in.pkg[0] = (seed >> 16) % 16 ? P_GOOD : (seed >> 8) % 4; seed = seed * 1103515245u + 12345u;
        in.pkg[1] = (seed >> 16) % 16 ? P_GOOD : (seed >> 8) % 4; seed = seed * 1103515245u + 12345u;
        in.inst[0] = (seed >> 16) % 5; in.inst[1] = (seed >> 20) % 5; seed = seed * 1103515245u + 12345u;
        in.space = (seed >> 16) % 5; in.journal = (seed >> 20) % 12 ? J_NONE_FOUND : (seed >> 24) % 4; in.os_ok = (seed >> 28) % 12 != 0;
        seed = seed * 1103515245u + 12345u;
        for (i = 0; i < R_COUNT; i++) in.rom[i] = (seed >> (16 + i)) & 1;
        in.browser_ok = (seed >> 25) % 6 != 0; in.work = (seed >> 27) % 5; in.undo_fails = (seed >> 30) & 1;
        flow_init(&f, &in, &ch);
        keys("e");
        for (n = 0; n < 40 && f.screen != S_QUIT; n++) {
            struct flow g;
            int moved = 0;
            seen[f.screen] = 1;
            flow_view(&f, &v);
            if (v.nitem > 8 || (v.nitem && v.bar >= v.nitem)) fail("bar", __LINE__, flow_name(f.screen), "a bar on an item");
            for (i = 0; i < v.nitem; i++) {
                const char *t = v.item[i].text + (v.item[i].text[0] == ' ');
                count++;
                if (*t != '1' + i || strlen(v.item[i].text) > 32 || strlen(v.item[i].pre) > 32) fail("item", __LINE__, v.item[i].text, "numbered, <= 32 columns");
            }
            if (v.nitem) {              /* an item that is not offered cannot be chosen */
                g = f; count++;
                if (flow_answer(&g, v.nitem + 1) || g.screen != f.screen) fail("absent item chosen", __LINE__, flow_name(f.screen), "unchanged");
            }
            for (j = 1; j <= A_ANY + 2 && !moved; j++) {
                g = f;
                if (j == A_ANY + 1) flow_event(&g, EV_DONE);
                else if (j == A_ANY + 2) flow_event(&g, EV_FAIL);
                else flow_answer(&g, j);
                moved = g.screen != f.screen;
            }
            count++;
            if (!moved) { fail("dead end", __LINE__, flow_name(f.screen), "a way forward or back"); break; }
            seed = seed * 1103515245u + 12345u;
            j = (seed >> 16) % 14;
            if (f.screen == S_WORK && j % 3 == 0) flow_event(&f, (seed >> 20) & 1 ? EV_DONE : EV_FAIL);
            else if (j == 0) flow_answer(&f, A_DELETE);
            else if (j == 1) flow_answer(&f, A_BREAK);
            else if (j == 2 && v.nitem) flow_answer(&f, 1);
            else flow_answer(&f, v.nitem ? 1 + (seed >> 20) % v.nitem : A_ENTER);
        }
        seen[f.screen] = 1;
    }
    for (i = 0; i < S_COUNT; i++) {
        count++;
        if (!seen[i]) fail("screen never reached", __LINE__, flow_name(i), "reached");
    }
    (void)M_YN;
    printf("%d checks, %d failed\n", count, fails);
    return fails != 0;
}
