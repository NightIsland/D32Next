// Golden model: XRoar 1.12.1 mc6883.c compiled unmodified in this translation
// unit (so its private state is visible), plus stubs for the few external
// symbols it references (part, serialise, debug, delegate).

#include "mc6883.c"

#include "gm.h"

// ---- stubs ----------------------------------------------------------------

static int want_785;

void *part_new(size_t psize) { return calloc(1, psize); }
bool part_is_a(struct part *p, const char *is_a) {
	(void)p;
	return want_785 && strcmp(is_a, "SN74LS785") == 0;
}
uint32_t ser_read_vuint32(struct ser_handle *sh) { (void)sh; return 0; }
void delegate_void_default(void *sptr) { (void)sptr; }
const struct debug_feature_type debug_feature_type_uint8;

// ---- API --------------------------------------------------------------------

static struct MC6883_private *sam;

const char *gm_glitch_name[GL_N] = {
	"Y DIV3->DIV12 (via GROUND)", "Y DIV2->DIV12 (via B4)",
	"Y DIV12->DIV3 (via GROUND)", "Y DIV12->DIV2 (via B4)",
	"X DIV2->DIV3 (via GROUND)",  "X DIV3->DIV2 (via GROUND)",
};
unsigned long gm_glitch[GL_N][2];
unsigned long gm_clr[3][2];
unsigned long gm_ydiv_tr[4][4], gm_xdiv_tr[4][4];

void gm_init(int is_785) {
	want_785 = is_785;
	struct part *p = mc6883_allocate();
	mc6883_finish(p);
	sam = (struct MC6883_private *)p;
	mc6883_reset(&sam->public);
}

void gm_reset(void) {
	mc6883_reset(&sam->public);
}

int gm_mem_cycle(int RnW, unsigned A) {
	struct vcounter *vc = sam->vcounter;
	if (!RnW && (A & 0xffe0) == 0xffc0) {
		// Predict whether each glitch update produces a count (falling input).
		int oy = vdg_ydivs[sam->V], ox = vdg_xdivs[sam->V];
		unsigned nV = sam->V;
		if (((A >> 1) & 0xf) <= 2)
			nV = (nV & ~(1u << ((A >> 1) & 0xf))) | ((A & 1u) << ((A >> 1) & 0xf));
		int ny = vdg_ydivs[nV], nx = vdg_xdivs[nV];
		gm_ydiv_tr[oy][ny]++;
		gm_xdiv_tr[ox][nx]++;
		bool via_gnd_b15 = vc[VC_B15_5].input;
		bool via_b4_b15 = vc[VC_B15_5].input && !vc[VC_B4].output;
		bool via_gnd_b4 = vc[VC_B4].input;
		if (oy == DIV3 && ny == DIV12) gm_glitch[GL_Y_3_12][via_gnd_b15]++;
		if (oy == DIV2 && ny == DIV12) gm_glitch[GL_Y_2_12][via_b4_b15]++;
		if (oy == DIV12 && ny == DIV3) gm_glitch[GL_Y_12_3][via_gnd_b15]++;
		if (oy == DIV12 && ny == DIV2) gm_glitch[GL_Y_12_2][via_b4_b15]++;
		if (ox == DIV2 && nx == DIV3) gm_glitch[GL_X_2_3][via_gnd_b4]++;
		if (ox == DIV3 && nx == DIV2) gm_glitch[GL_X_3_2][via_gnd_b4]++;
	}
	return mc6883_mem_cycle(&sam->public, RnW, A);
}

void gm_fetch(void) {
	mc6883_vdg_bytes(&sam->public, 1);
}

void gm_hsync(int level) {
	struct vcounter *vc = sam->vcounter;
	unsigned b4 = vc[VC_B4].value, y = vc[VC_YDIV2].value | vc[VC_YDIV3].value << 1 | vc[VC_YDIV4].value << 3;
	unsigned b15 = vc[VC_B15_5].value, x = vc[VC_XDIV2].value | vc[VC_XDIV3].value << 1;
	int mode = sam->clr_mode;
	mc6883_vdg_hsync(&sam->public, level);
	if (!level) {
		// "carry": the clear advanced something other than plain zeroing
		bool carry = (vc[VC_B4].value && !b4) || y != (vc[VC_YDIV2].value | vc[VC_YDIV3].value << 1 | vc[VC_YDIV4].value << 3)
		             || b15 != vc[VC_B15_5].value || x != (vc[VC_XDIV2].value | vc[VC_XDIV3].value << 1);
		gm_clr[mode][carry]++;
	}
}

void gm_fsync(int level) {
	mc6883_vdg_fsync(&sam->public, level);
}

void gm_get(gm_state *st) {
	struct MC6883 *s = &sam->public;
	struct vcounter *vc = sam->vcounter;
	st->S = s->S; st->Zrow = s->Zrow; st->Zcol = s->Zcol;
	st->Vrow = s->Vrow; st->Vcol = s->Vcol;
	st->nWE = s->nWE; st->RAS0 = s->RAS0; st->RAS1 = s->RAS1;
	st->reg = mc6883_get_register(sam, 0);
	st->b3 = vc[VC_B3_0].value; st->xdiv2 = vc[VC_XDIV2].value; st->xdiv3 = vc[VC_XDIV3].value;
	st->b4 = vc[VC_B4].value; st->ydiv2 = vc[VC_YDIV2].value; st->ydiv3 = vc[VC_YDIV3].value;
	st->ydiv4 = vc[VC_YDIV4].value; st->b15 = vc[VC_B15_5].value;
	st->vin = vc[VC_XDIV2].input | vc[VC_XDIV3].input << 1 | vc[VC_B4].input << 2
	        | vc[VC_YDIV2].input << 3 | vc[VC_YDIV3].input << 4 | vc[VC_YDIV4].input << 5
	        | vc[VC_B15_5].input << 6;
}
