// menu.h - OSD media menu (main screen + file browser)
#pragma once
enum { K_NONE, K_UP, K_DOWN, K_PGUP, K_PGDN, K_ENTER, K_BACK, K_ESC, K_TAB, K_CHR = 0x100 };   // K_CHR | 'A'..'Z', '0'..'9'
void menu_show(void);                  // menu became visible: the main screen
void menu_open(void);                  // (re)draw the browser
void menu_key(int k);
void menu_draw(void);
void menu_set_mounted(int vol, int mounted);
