#include "osd.h"
#include "hw.h"

static void cell(int x, int y, char c, uint8_t a) { OSD_CELL[y * OSD_W + x] = (uint32_t)a << 8 | (uint8_t)c; }

void osd_clear(uint8_t attr)
{
    for (int i = 0; i < OSD_W * OSD_H; i++) OSD_CELL[i] = (uint32_t)attr << 8 | ' ';
}

void osd_text(int x, int y, int w, const char *s, uint8_t attr)
{
    for (int i = 0; i < w; i++) cell(x + i, y, *s ? *s++ : ' ', attr);
}

void osd_rtext(int x, int y, int w, const char *s, uint8_t attr)
{
    int n = 0;
    while (s[n]) n++;
    if (n > w) s += n - w, n = w;
    for (int i = 0; i < w; i++) cell(x + i, y, i < w - n ? ' ' : s[i - (w - n)], attr);
}
