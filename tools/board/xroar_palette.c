/* xroar_palette.c - print the RGB values XRoar 1.12.1 displays for each VDG
 * colour with its defaults (palette "ideal", vo_render update_cmp_palette(),
 * brightness 52, contrast 52, saturation 50, hue 0, chroma phase 90 deg,
 * PAL colourspace).  These are the values in rtl/board/ks3_board.v pal().
 * M7: /tmp/pal [CHA_DEG [CS]]: the CoCo palettes (dragon.c lead/lag 100 deg
 * for a CoCo; cs "ntsc" for the NTSC CoCo, "pal" for the PAL one), and
 * XRoar's "black or white" flag (vo_render.c update_cmp_palette: 3 white,
 * 2 black, 0 other) that its simple (2-bit) artefact renderer keys on.
 *
 *   X=$D32_REF/xroar-1.12.1   (configured tree: needs its build/ dir)
 *   gcc -include stdbool.h -I$X/src -I$X -I$X/build -o /tmp/pal \
 *       tools/board/xroar_palette.c $X/src/colourspace.c -lm && /tmp/pal
 * GPLv3 (follows XRoar src/vdg_palette.c, src/vo_render.c, (c) Ciaran Anscomb).
 */
#include <stdio.h>
#include <math.h>
#include "colourspace.h"

#include <stdlib.h>

int main(int argc, char **argv) {
	static const float p[12][4] = {     /* vdg_palette.c "ideal": y, chb, b, a */
		{0.540,1.50,1.00,1.00}, {0.420,1.50,1.00,1.50}, {0.650,1.50,2.00,1.50}, {0.650,1.50,1.50,2.00},
		{0.420,1.50,1.50,1.50}, {0.540,1.50,1.50,1.00}, {0.540,1.50,2.00,2.00}, {0.540,1.50,1.00,2.00},
		{0.720,1.50,1.50,1.50}, {0.720,1.50,1.00,1.00}, {0.720,1.50,1.00,2.00}, {0.420,1.50,1.00,2.00}};
	static const char *name[12] = {"GREEN", "YELLOW", "BLUE", "RED", "WHITE", "CYAN", "MAGENTA",
	                               "ORANGE", "BLACK", "DARK GREEN", "DARK ORANGE", "BRIGHT ORANGE"};
	const float blank_y = 0.770, white_y = 0.420;              /* "ideal" */
	const float brightness = (52 - 50) / 50., contrast = 52 / 50.;
	const double cha = (argc > 1 ? atof(argv[1]) : 90.) * M_PI / 180.;
	struct cs_profile *cs = cs_profile_by_name(argc > 2 ? argv[2] : "pal");
	for (int c = 0; c < 12; c++) {
		/* dragon.c: palette_set_ybr */
		float y = (blank_y - p[c][0]) / (blank_y - white_y);
		float b_y = (p[c][2] - p[c][1]) * 0.6, r_y = (p[c][3] - p[c][1]) * 0.6;
		/* vo_render.c: update_cmp_palette (saturation 50 = x1, hue 0) */
		double nb = b_y - (r_y / tan(cha)), nr = r_y / sin(cha);
		b_y = nb; r_y = nr;
		float r = y + r_y, g = y - 0.114 * b_y - 0.299 * r_y, b = y + b_y;
		r = r * contrast + brightness; g = g * contrast + brightness; b = b * contrast + brightness;
		float R, G, B;
		cs_mlaw(cs, r, g, b, &R, &G, &B);
		cs_clamp(&R, &G, &B);
		int bw = y > 0.85 && fabs(b_y) < 0.10 && fabs(r_y) < 0.10 ? 3 : y < 0.25 && fabs(b_y) < 0.10 && fabs(r_y) < 0.10 ? 2 : 0;
		printf("%2d %-13s %3d %3d %3d  bw %d\n", c, name[c], (int)(R * 255.), (int)(G * 255.), (int)(B * 255.), bw);
	}
	return 0;
}
