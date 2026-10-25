#ifndef D32NEXT_GOLDEN_H_
#define D32NEXT_GOLDEN_H_
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

struct golden_state {
	int hs, fs;          // signal levels after events of current tick
	int nfetch;          // bytes fetched during current tick
	int padding;         // vdg_pal pal_count != 0
	unsigned ctr;        // linear SAM stand-in
	unsigned ctr_reload; // value ctr is set to at FS rise
};
extern struct golden_state golden;

void golden_init(int pal, int hs_inhibit, int t1, const uint8_t *ram_image);
void golden_tick(uint32_t t);
void golden_set_mode(unsigned mode);  // bit7 ¬A/G, 6..4 GM, 3 CSS
void golden_debug(char *buf, int n);
void golden_vram_state(unsigned *index, unsigned *nbytes, unsigned *remaining);

// Provided by the testbench
void golden_line_cb(uint32_t tick, unsigned burst, unsigned npixels, const uint8_t *data, int frame_start, int padding);

#ifdef __cplusplus
}
#endif
#endif
