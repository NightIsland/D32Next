/* ui.h - the installer's 32-column text screen on the ULA and its keys (Next only). GPLv3. */
#ifndef UI_H
#define UI_H
#include "flow.h"

#define A_UP   14
#define A_DOWN 15

void ui_init(void);
/* draw a whole screen: title, body, menu with the bar on item `bar`, footer;
   the body's lines start on row 2 when the title takes one row */
void ui_draw(const struct view *v, int bar);
/* mark body row `row` done (a tick at the right edge) */
void ui_tick(int row);
/* one key, once per press: 0 none, 1-9, A_ENTER, A_DELETE, A_BREAK, A_UP, A_DOWN, A_ANY (any other key) */
int ui_key(void);
/* one status line on text row `row` (the screen is blank before the first draw) */
void ui_status(int row, const char *s);
#endif
