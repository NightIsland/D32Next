// newmedia.c - the media menu's "New disk" and "New tape" (M5e, M5f): the form and the
// creation of the image; part of the d32mon.bin overlay (mon.h; moved out of menu.c and
// media.c by room, 7 Dec, to give the resident's stack room).  The resident calls
// newmedia() when Enter is pressed on either row and draws the main screen after it.
//
// The form (modal; name typed A-Z 0-9, Back deletes; tracks 40/80 (CoCo 35/40/80), sides
// 1/2, drive 1-4: Enter cycles; Create) makes <name>.VDK (CoCo: .DSK, a JVC image) on the
// other card (D:; C: without one), all data 0, and mounts it on the drive; the tape form
// has the name only: an empty <name>.CAS, mounted on the recorder slot (media_mount
// arms the recorder).  Back on any row but the name (or with an empty name), Esc/BREAK
// (closes the menu) and F11 leave it; F5 / F6 (MENU [4:3]) leave it too, for the
// resident's main loop to run.  It draws with its own cell writes and takes its keys from the
// resident (key_ev), so it needs none of mon.c's state (the overlay's bss is not cleared
// here: the monitor's media menu, F11 inside the monitor, can open it).  The values (the
// name too) are kept from one call to the next, as menu.c kept them, in .noinit.
#include "mon.h"
#include "hw.h"
#include "osd.h"
#include "media.h"
#include "menu.h"
#include <string.h>

enum { A_BG = ATTR(C_WHITE, C_BLUE), A_DIR = ATTR(C_YELLOW, C_BLUE), A_CUR = ATTR(C_BLACK, C_CYAN),
       A_BAR = ATTR(C_BLACK, C_YELLOW), A_INFO = ATTR(C_CYAN, C_BLUE) };
#define F_MAGIC 0x4e464d31u                   // "NFM1": change it with the layout of f
__attribute__((section(".noinit"))) static struct { uint32_t magic; int ntr, nsd, ndrv; char name[9]; } f;

static void put(int x, int y, int w, const char *s, uint8_t a)   // as osd_text (osd.c): 40 columns
{
    for (int i = 0; i < w; i++) OSD_CELL[y * OSD_W + x + i] = (uint32_t)a << 8 | (uint8_t)(*s ? *s++ : ' ');
}

// kind 1 disk, 2 tape; returns the main screen's row to select once the image is made and
// mounted (the drive's, or the tape row: media_msg is the status), or -1: nothing made (the
// menu may be closed)
int newmedia(const struct mon_api *A, int kind)
{
    static const char *const lab[5] = { "Name", "Tracks", "Sides", "Drive", "Create" };
    const char *st = "";
    int row = 0, redraw = 1, k;
    if (f.magic != F_MAGIC) { f.magic = F_MAGIC; f.ntr = 40; f.nsd = 1; f.ndrv = 0; f.name[0] = 0; }
    for (;;) {
        if (redraw) {
            char v[4][13], t[32];
            strcpy(v[0], f.name); strcat(v[0], row == 0 ? "_" : "");
            v[1][0] = '0' + f.ntr / 10; v[1][1] = '0' + f.ntr % 10; v[1][2] = 0;
            v[2][0] = '0' + f.nsd; v[2][1] = 0;
            v[3][0] = '1' + f.ndrv; v[3][1] = 0;
            for (int i = 0; i < OSD_W * OSD_H; i++) OSD_CELL[i] = (uint32_t)A_BG << 8 | ' ';
            put(0, 0, OSD_W, " D32Next media", A_BAR);
            put(24, 0, 16, "NMI+M/F11 close ", A_BAR);
            strcpy(t, kind == 2 ? "New tape to record (D:, .CAS)" : "New blank disk (D:, .VDK)");   // on the other card (D:), or C: if there is no other
            if (A->coco && kind != 2) t[21] = 'D', t[22] = 'S';   // .DSK
            strchr(t, '(')[1] = 'C' + *A->other;
            put(1, 1, 38, t, A_BG);
            for (int r = 0; r < 5; r++) {
                if (kind == 2 && r && r < 4) continue;
                put(1, 3 + r, 11, lab[r], r == row ? A_CUR : A_BG);
                put(12, 3 + r, 27, r < 4 ? v[r] : "", r == row ? A_CUR : A_DIR);
            }
            if (st[0] || **A->cfg_err) put(1, 22, 38, **A->cfg_err ? *A->cfg_err : st, A_INFO);
            put(1, 23, 38, "A-Z 0-9  Enter ok  Bksp/DELETE back", A_INFO);
            A->con_puts("osd ready\n");
        }
        redraw = 1;
        for (;;) {
            A->media_poll();
            if (!(HW_MENU & 1) || HW_MENU & 0x18) return -1;
            if ((k = A->key_ev(HW_KBD))) break;
        }
        if (k == K_ESC) { HW_MENU = 0; return -1; }
        int l = strlen(f.name);
        st = "";
        if (k & K_CHR) { if (l < 8) { f.name[l] = k; f.name[l + 1] = 0; } }
        else if (k == K_UP) { if (row > 0) row--; if (kind == 2 && row < 4) row = 0; }
        else if (k == K_DOWN) { if (row < 4) row++; if (kind == 2) row = 4; }
        else if (k == K_BACK) {
            if (row == 0 && l) f.name[l - 1] = 0;
            else return -1;
        } else if (k == K_ENTER) {
            if (row == 0) row = kind == 2 ? 4 : 1;
            else if (row == 1) f.ntr = f.ntr == 40 ? 80 : f.ntr == 80 && A->coco ? 35 : 40;
            else if (row == 2) f.nsd = 3 - f.nsd;
            else if (row == 3) f.ndrv = (f.ndrv + 1) & 3;
            else if (!l) st = "Type a name";
            else {                                    // Create (media_new, M5e)
                put(1, 22, 38, "Creating...", A_INFO);
                int d = kind == 2 ? M_REC : f.ndrv, h;
                char p[16];                           // "<other>:/<name>.VDK"
                p[0] = '0' + *A->other; p[1] = ':'; p[2] = '/';
                strcpy(p + 3, f.name);
                strcpy(p + 3 + l, d == M_REC ? ".CAS" : A->coco ? ".DSK" : ".VDK");
                if ((h = A->bd_open(p, BD_READ)) >= 0) { A->bd_close(h); st = "File exists"; }
                else if ((h = A->bd_open(p, BD_WRITE | BD_CREATE)) < 0) st = "Cannot create file";
                else {
                    uint8_t *b = (uint8_t *)(SRAM + SLOT_HBUF);   // XRoar's VDK header, data all 0
                    static const uint8_t hd[12] = { 'd', 'k', 12, 0, 0x10, 0x10, 'X', 0 };
                    memset(b, 0, HBUF_SIZE);
                    memcpy(b, hd, 12);
                    b[8] = f.ntr; b[9] = f.nsd;
                    // M7 CoCo: a JVC .DSK, headerless single-sided, else the 2-byte header (18 sectors, 2 sides)
                    uint32_t hl = !A->coco ? 12 : f.nsd == 2 ? 2 : 0, n = hl + (uint32_t)f.ntr * f.nsd * 4608, bad = 0;
                    if (A->coco) { memset(b, 0, 12); b[0] = hl ? 18 : 0; b[1] = hl ? 2 : 0; }
                    for (uint32_t o = 0; o < n && !bad && d != M_REC; o += HBUF_SIZE) {   // (a tape: empty)
                        uint32_t c = n - o < HBUF_SIZE ? n - o : HBUF_SIZE;
                        bad = A->bd_write(h, o, b, c) != (int)c;
                        if (!o) memset(b, 0, 12);
                    }
                    if (A->bd_close(h) || bad) st = d == M_REC ? "Cannot create file" : "Write error";
                    else {
                        A->con_puts(d == M_REC ? "new tape " : "new disk ");
                        A->con_puts(p);
                        A->con_puts("\n");
                        if (!A->media_mount(d, p, p + 3, 1)) return kind == 2 ? M_REC + 2 : f.ndrv;
                        st = *A->media_msg;
                    }
                }
            }
        } else redraw = 0;                            // another key: nothing to show
    }
}
