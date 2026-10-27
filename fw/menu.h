// menu.h - OSD media browser
#pragma once
enum { K_NONE, K_UP, K_DOWN, K_PGUP, K_PGDN, K_ENTER, K_BACK, K_ESC };
void menu_open(void);                  // menu became visible: (re)draw
void menu_key(int k);
void menu_draw(void);
void menu_set_mounted(int vol, int mounted);
