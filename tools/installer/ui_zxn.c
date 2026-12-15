/* ui_zxn.c - 32-column text on the ULA: our own print with word wrap, an
   inverse highlight bar, dimmed items; keys read from the keyboard ports. GPLv3.
   The font is z88dk's font_8x8_clairsys (library, 96 characters from space). */
#include <string.h>
#ifdef __Z88DK
#include <z80.h>
#include <arch/zxn.h>
#endif
#include "ui.h"

/* the ULA screen: pixels, then the 24 x 32 attributes (0x5800-0x5AFF; 0x5B00 on is NextZXOS's).  The host test
   (test_flow.c) includes this file with UISCR / UIATT pointing at an array. */
#ifndef UISCR
#define UISCR ((unsigned char *)0x4000)
#define UIATT ((unsigned char *)0x5800)
#endif

extern unsigned char font_8x8_clairsys[];

#define COLS 32
#define NORMAL 0x07
#define TITATTR  0x47
#define BARATTR 0x38
#define DIMATTR 0x01

static unsigned char itemrow[9];
static unsigned char fresh;             /* a screen was drawn: no key counts until every key has been let go */
#ifdef TEST
unsigned char ui_over;                  /* TEST: a view ran past row 23 (marked by a white dot at the screen's last pixel) */
#endif

void ui_init(void)
{
    z80_outp(0xFE, 0);                  /* black border */
    ZXN_WRITE_REG(0x07, 3);             /* 28 MHz */
    memset(UISCR, 0, 6144);
    memset(UIATT, NORMAL, 768);
}

/* one character cell (rows 0-23 only: below that is not the screen) */
static void glyph(int row, int col, char ch)
{
    unsigned char *d = UISCR + ((row & 0x18) << 8) + ((row & 7) << 5) + col;
    const unsigned char *g = font_8x8_clairsys + ((unsigned char)ch - 32) * 8;
    int s;
    if (row > 23) {
#ifdef TEST
        ui_over = 1;
        UISCR[6143] = 0xFF;
#endif
        return;
    }
    for (s = 0; s < 8; s++, d += 256) *d = g[s];
}

/* print a string from `row` (paragraphs end at \n), wrapped at word boundaries
   and never cut; returns the next free row */
static int text(const char *s, int row, unsigned char attr)
{
    int col, n, i, w;
    const char *e, *p;
    while (*s) {
        e = strchr(s, '\n');
        n = e ? (int)(e - s) : (int)strlen(s);
        if (n <= COLS) {                /* a short line goes as it is */
            for (i = 0; i < n; i++) glyph(row, i, s[i]);
            if (row < 24) memset(UIATT + row * 32, attr, 32);
            row++;
        } else {
            col = 0;
            p = s;
            while (p < s + n) {
                for (w = 0; p + w < s + n && p[w] != ' '; w++);
                if (col && col + w > COLS) { if (row < 24) memset(UIATT + row * 32, attr, 32); row++; col = 0; }
                for (i = 0; i < w; i++) glyph(row, col++, p[i]);
                p += w;
                while (p < s + n && *p == ' ') { p++; if (col < COLS && col) glyph(row, col++, ' '); }
            }
            if (row < 24) memset(UIATT + row * 32, attr, 32);
            row++;
        }
        s += n;
        if (*s) s++;
    }
    return row;
}

void ui_draw(const struct view *v, int bar)
{
    int row, i;
    fresh = 1;
    memset(UISCR, 0, 6144);
    memset(UIATT, NORMAL, 768);
    row = text(v->title, 0, TITATTR) + 1;
    if (v->body[0]) row = text(v->body, row, NORMAL) + 1;
    for (i = 0; i < v->nitem; i++) {
        if (v->item[i].pre[0]) row = text(v->item[i].pre, row, NORMAL);
        itemrow[i] = row;
        row = text(v->item[i].text, row, v->item[i].dim ? DIMATTR : NORMAL);
    }
#ifdef TEST
    if (row > 22) ui_over = 1;          /* the body and menu must leave row 22 blank above the footer */
#endif
    if (v->nitem && itemrow[bar] < 24) memset(UIATT + itemrow[bar] * 32, BARATTR, 32);
    text(v->footer, 23, NORMAL);
}

/* a status line of up to 32 characters, every cell redrawn in place.  No clearing first: a line that is blanked and
   redrawn on every file read is blank or half drawn in many frames (it flickered on the KS3); a cell that did not
   change is rewritten with the same bytes */
void ui_status(int row, const char *s)
{
    int i;

    if (row > 23) {
#ifdef TEST
        ui_over = 1;
#endif
        return;
    }
    for (i = 0; i < COLS; i++) glyph(row, i, *s ? *s++ : ' ');
    memset(UIATT + row * 32, NORMAL, 32);
}

void ui_tick(int row)
{
    glyph(row, 30, 'o');
    glyph(row, 31, 'k');
}

int ui_key(void)
{
    static int last;
    unsigned char r0, r1, r2, r3, r4, cs, any;
    int k = 0;

    r0 = ~z80_inp(0xFEFE); r1 = ~z80_inp(0xFDFE); r2 = ~z80_inp(0xFBFE); r3 = ~z80_inp(0xF7FE);
    r4 = ~z80_inp(0xEFFE);
    cs = r0 & 1;
    any = (r0 & 0x1F) | (r1 & 0x1F) | (r2 & 0x1F) | (r3 & 0x1F) | (r4 & 0x1F) |
          (~z80_inp(0xDFFE) & 0x1F) | (~z80_inp(0xBFFE) & 0x1F) | (~z80_inp(0x7FFE) & 0x1F);
    if (any) k = A_ANY;
    if (cs) {                           /* CAPS SHIFT + key */
        if (~z80_inp(0x7FFE) & 1) k = A_BREAK;
        else if (r4 & 0x01) k = A_DELETE;
        else if (r3 & 0x10) k = A_UP;       /* CS+5 left */
        else if (r4 & 0x10) k = A_DOWN;     /* CS+6 down */
        else if (r4 & 0x08) k = A_UP;       /* CS+7 up */
        else if (r4 & 0x04) k = A_DOWN;     /* CS+8 right */
    } else if (any) {
        if (~z80_inp(0xBFFE) & 1) k = A_ENTER;
        else if (r3 & 0x1F) { for (k = 1; !(r3 & 1); k++) r3 >>= 1; }   /* 1-5 */
        else if (r4 & 0x1E) k = (r4 & 0x10) ? 6 : (r4 & 0x08) ? 7 : (r4 & 0x04) ? 8 : 9;
    }
    /* PS/2 and extended keys */
    r0 = ZXN_READ_REG(0xB0);
    r1 = ZXN_READ_REG(0xB1);
    if (r0 & 0x0A) { k = A_UP; any = 1; }       /* up, left */
    else if (r0 & 0x05) { k = A_DOWN; any = 1; }
    if (r1 & 0x80) { k = A_DELETE; any = 1; }
    if (r1 & 0x20) { k = A_BREAK; any = 1; }
    if (!any) { last = fresh = 0; return 0; }
    if (fresh) return 0;                /* a key still down from the last screen (or the checks) is not an answer to this one */
    if (k == last) return 0;
    last = k;
    return k;
}
