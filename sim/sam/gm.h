// Golden model API: XRoar's mc6883.c behind a minimal shim.
#ifndef SAM_GM_H
#define SAM_GM_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
	unsigned S, Zrow, Zcol, Vrow, Vcol, nWE, RAS0, RAS1, reg;
	unsigned b3, xdiv2, xdiv3, b4, ydiv2, ydiv3, ydiv4, b15;
	unsigned vin;   // inputs, packed as rtl: {b15,ydiv4,ydiv3,ydiv2,b4,xdiv3,xdiv2}
} gm_state;

// Coverage of update_from_register() glitch paths and HS clear modes.
enum { GL_Y_3_12, GL_Y_2_12, GL_Y_12_3, GL_Y_12_2, GL_X_2_3, GL_X_3_2, GL_N };
extern const char *gm_glitch_name[GL_N];
extern unsigned long gm_glitch[GL_N][2];   // [path][glitch update counted]
extern unsigned long gm_clr[3][2];         // [CLRN,CLR3,CLR4][carry into B4..B15]
extern unsigned long gm_ydiv_tr[4][4], gm_xdiv_tr[4][4];

void gm_init(int is_785);
void gm_reset(void);
int  gm_mem_cycle(int RnW, unsigned A);
void gm_fetch(void);
void gm_hsync(int level);
void gm_fsync(int level);
void gm_get(gm_state *st);

#ifdef __cplusplus
}
#endif

#endif
