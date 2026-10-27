// osd.h - helper OSD text library: 40 x 24 cells, attribute = bg << 4 | fg
// (palette indices as the Dragon's: ks3_board pal(); 15 = transparent)
#pragma once
#include <stdint.h>

#define OSD_W 40
#define OSD_H 24
enum { C_GREEN, C_YELLOW, C_BLUE, C_RED, C_WHITE, C_CYAN, C_MAGENTA, C_ORANGE, C_BLACK, C_CLEAR = 15 };
#define ATTR(fg, bg) ((uint8_t)((bg) << 4 | (fg)))

void osd_clear(uint8_t attr);
// write s into cells x..x+w-1 of row y, padded with spaces / cut at w
void osd_text(int x, int y, int w, const char *s, uint8_t attr);
// the same, right-aligned
void osd_rtext(int x, int y, int w, const char *s, uint8_t attr);
