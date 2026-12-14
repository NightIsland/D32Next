/* ui_zxn.c - 32-column text on the ULA: our own print with word wrap, an
   inverse highlight bar, dimmed items; keys read from the keyboard ports. GPLv3.
   The font is z88dk's font_8x8_clairsys (library, 96 characters from space). */
#include <string.h>
#include <z80.h>
#include <arch/zxn.h>
#include "ui.h"

extern unsigned char font_8x8_clairsys[];

#define COLS 32
#define NORMAL 0x07
#define TITLE  0x47
#define BARATTR 0x38
#define DIMATTR 0x01

static unsigned char itemrow[9];

void ui_init(void)
{
    z80_outp(0xFE, 0);                  /* black border */
    ZXN_WRITE_REG(0x07, 3);             /* 28 MHz */
    memset((void *)0x4000, 0, 6144);
    memset((void *)0x5800, NORMAL, 768);
}

/* one character cell */
static void glyph(int row, int col, char ch)
{
    unsigned char *d = (unsigned char *)0x4000 + ((row & 0x18) << 8) + ((row & 7) << 5) + col;
    const unsigned char *g = font_8x8_clairsys + ((unsigned char)ch - 32) * 8;
    int s;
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
        n = e ? e - s : strlen(s);
        if (n <= COLS) {                /* a short line goes as it is */
            for (i = 0; i < n; i++) glyph(row, i, s[i]);
            memset((void *)(0x5800 + row * 32), attr, 32);
            row++;
        } else {
            col = 0;
            p = s;
            while (p < s + n) {
                for (w = 0; p + w < s + n && p[w] != ' '; w++);
                if (col && col + w > COLS) { memset((void *)(0x5800 + row * 32), attr, 32); row++; col = 0; }
                for (i = 0; i < w; i++) glyph(row, col++, p[i]);
                p += w;
                while (p < s + n && *p == ' ') { p++; if (col < COLS && col) glyph(row, col++, ' '); }
            }
            memset((void *)(0x5800 + row * 32), attr, 32);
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
    memset((void *)0x4000, 0, 6144);
    memset((void *)0x5800, NORMAL, 768);
    row = text(v->title, 0, TITLE) + 1;
    if (v->body[0]) row = text(v->body, row, NORMAL) + 1;
    for (i = 0; i < v->nitem; i++) {
        if (v->item[i].pre[0]) row = text(v->item[i].pre, row, NORMAL);
        itemrow[i] = row;
        row = text(v->item[i].text, row, v->item[i].dim ? DIMATTR : NORMAL);
    }
    if (v->nitem) memset((void *)(0x5800 + itemrow[bar] * 32), BARATTR, 32);
    text(v->footer, 23, NORMAL);
}

void ui_status(int row, const char *s)
{
    int i;
    for (i = 0; i < 8; i++) memset((void *)(0x4000 + ((row & 0x18) << 8) + ((row & 7) << 5) + i * 256), 0, 32);
    text(s, row, NORMAL);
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
    if (!any) { last = 0; return 0; }
    if (k == last) return 0;
    last = k;
    return k;
}
