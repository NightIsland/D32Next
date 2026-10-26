// sim/board/tb.cpp - D32Next KS3 board-logic testbench (ks3_board + dragon_core).
//
// Two clocks with exactly the hardware ratio: clk_sys period 36 units,
// clk_pix 38 units (f_pix = 18/19 f_sys).  A behavioural 2M x 16 SRAM is
// preloaded the way the Next firmware would (16 KiB pages through the
// nextreg 0x04 window: byte S = page*16384 + offset -> word S>>1, lane S&1).
//
// Checks (any failure -> exit 1):
//   loader : every ROM byte written into the core equals the file; config
//            fields parsed (or defaults when no block)
//   timing : 864 px/line, 624 lines/frame, 720x576 active, sync widths,
//            genlock acquired once and never lost
//   frames : every output frame equals the input frame it shows (no tearing,
//            no dropped/repeated frames), incl. scanline weighting
//   keys   : (--test keys) PS/2 and membrane mapping onto the Dragon matrix,
//            function keys, joysticks
//   buttons: (--test buttons) short/long reset button press
//   audio  : the mixer output equals a C model of XRoar sound.c every clk
//   ce     : every dragon_core flip-flop in the multicycle set of
//            rtl/board/ks3_timing.xdc (build/ce_check.h, tools/board/ce_flops.py)
//            changes only on the edge ending a ce clk (cold reset aside, if the
//            edge after it is still in reset)
// Outputs: frames.bin (core pixel stream, tracediff format), hdmi_fNNN.ppm.
#include "Vks3_board.h"
#include "Vks3_board___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <map>
#include "ce_check.h"

static Vks3_board *top;
static std::vector<uint16_t> sram(1 << 21, 0xa5a5);
static int fails = 0;
#define FAIL(...) do { fprintf(stderr, "FAIL: " __VA_ARGS__); fputc('\n', stderr); if (++fails > 20) exit(1); } while (0)
#define R (top->rootp)

static void fw_poke(unsigned page, unsigned off, uint8_t v) {
	unsigned s = page * 16384 + off;
	uint16_t &w = sram[s >> 1];
	w = (s & 1) ? (w & 0x00ff) | (v << 8) : (w & 0xff00) | v;
}
static void fw_load(unsigned page, const std::vector<uint8_t> &d) {
	for (size_t i = 0; i < d.size(); i++) fw_poke(page + i / 16384, i % 16384, d[i]);
}
static std::vector<uint8_t> readfile(const char *fn) {
	FILE *f = fopen(fn, "rb");
	if (!f) { perror(fn); exit(2); }
	std::vector<uint8_t> d;
	int c;
	while ((c = fgetc(f)) != EOF) d.push_back(c);
	fclose(f);
	return d;
}

// --------------------------------------------------------------------------
// Palette (must match ks3_board.v) and scanline dimming
static const uint8_t PAL[16][3] = {
	{29,170,29},{255,255,131},{27,22,107},{107,15,27},{255,255,255},{29,152,113},
	{255,70,255},{255,92,29},{5,5,5},{0,16,0},{46,3,0},{255,255,131},{0,0,0},{0,0,0},{0,0,0},{0,0,0}};
static uint8_t dim(uint8_t v, int w) {
	switch (w) { case 0: return v; case 1: return (v >> 1) + (v >> 2); case 2: return v >> 1; default: return v >> 2; }
}

// --------------------------------------------------------------------------
// XRoar sound.c mixer model (ks3_board.v audio)
static int mix_model(int prev, int dac, int sbs_en, int sbs_lv, int mux_en, int src) {
	int sx = !sbs_en ? 0 : sbs_lv ? 2 : 1;
	static const int K[3] = {3983, 2514, 3009}, O[3] = {174, 157, 1133};
	static const int T[3] = {2004, 1568, 2265}, C[3] = {0, 157, 1133};
	if (mux_en) {
		if (src == 0) return O[sx] + ((dac * K[sx]) >> 6);
		if (src == 1) return T[sx];
		return C[sx];
	}
	if (sbs_en) return sbs_lv ? 3398 : 0;
	return prev;
}

// ce-only check (see header): snapshot of every listed flop, compared after
// every clk_sys edge
struct CeVar { const char *name; const void *p; size_t n; int mc; };
static std::vector<CeVar> ce_vars;
static std::vector<std::vector<uint8_t>> ce_snap;
static std::vector<uint64_t> ce_nonce;      // changes on edges ending a clk without ce
static uint64_t ce_edges, ce_rst_bad;
static bool ce_rst_chg, ce_armed;     // armed by the first cold reset (power-on X values before)
static void ce_check(bool ce_pre, bool rst_pre) {
	ce_edges++;
	ce_armed |= rst_pre;
	// a change in a reset clk without ce is harmless only if this edge is still in reset
	if (ce_rst_chg && !rst_pre && ce_rst_bad++ < 3) FAIL("ce check: multicycle flop changed in the last reset clk (no ce)");
	bool chg = false;
	for (size_t i = 0; i < ce_vars.size(); i++) {
		if (!memcmp(ce_snap[i].data(), ce_vars[i].p, ce_vars[i].n)) continue;
		memcpy(ce_snap[i].data(), ce_vars[i].p, ce_vars[i].n);
		if (ce_pre || !ce_armed) continue;
		if (rst_pre) { chg |= ce_vars[i].mc; continue; }
		if (ce_vars[i].mc && ce_nonce[i] < 3)
			FAIL("ce check: %s changed on an edge without ce (clk_sys edge %llu)", ce_vars[i].name, (unsigned long long)ce_edges);
		ce_nonce[i]++;
	}
	ce_rst_chg = chg;
}

int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	const char *romfn = nullptr, *cartfn = nullptr, *test = "video";
	std::string out = "out";
	long frames = 8;
	int cfg = 1, cfg_sd = 1, cfg_scan = 0, cfg_hsnd = 1, phase = 7;
	std::vector<long> ppm_frames;
	std::string type_str; long type_frame = 66;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--rom") romfn = argv[++i];
		else if (a == "--cart") cartfn = argv[++i];
		else if (a == "--frames") frames = atol(argv[++i]);
		else if (a == "--out") out = argv[++i];
		else if (a == "--nocfg") cfg = 0;
		else if (a == "--sd") cfg_sd = atoi(argv[++i]);
		else if (a == "--scan") cfg_scan = atoi(argv[++i]);
		else if (a == "--test") test = argv[++i];
		else if (a == "--phase") phase = atoi(argv[++i]);
		else if (a == "--ppm") ppm_frames.push_back(atol(argv[++i]));
		else if (a == "--type") { type_frame = atol(argv[++i]); type_str = argv[++i]; }
	}
	if (!romfn) { fprintf(stderr, "--rom required\n"); return 2; }
	std::vector<uint8_t> rom = readfile(romfn);
	rom.resize(16384, 0xff);
	fw_load(12, rom);                              // resource=d32.rom,12
	std::vector<uint8_t> cart;
	if (cartfn) { cart = readfile(cartfn); cart.resize(16384, 0xff); fw_load(15, cart); }  // userfile 0
	if (cfg) {                                     // config=14,0 (cores.c layout)
		for (int i = 0; i < 256; i++) fw_poke(14, i, 0);
		fw_poke(14, 1, cfg_sd); fw_poke(14, 2, 0); fw_poke(14, 4, cfg_scan); fw_poke(14, 6, cfg_hsnd);
		fw_poke(14, 16, cartfn ? 1 : 0);
		const char *path = "/MACHINES/DRAGON/";
		for (int i = 0; path[i]; i++) fw_poke(14, 32 + i, path[i]);
	}
	bool keytest = !strcmp(test, "keys"), btntest = !strcmp(test, "buttons");

	top = new Vks3_board;
	top->eval();
	ce_vars = CE_VARS(R);
	for (auto &v : ce_vars) ce_snap.emplace_back((const uint8_t *)v.p, (const uint8_t *)v.p + v.n);
	ce_nonce.assign(ce_vars.size(), 0);
	bool ce_pre = false, rst_pre = true;
	top->locked = 0;
	top->ps2_clk = 1; top->ps2_dat = 1;
	top->btn_reset_n = 1; top->btn_mf_n = 1;
	top->mem_keys = 0; top->mem_ext = 0; top->joy_l = 0; top->joy_r = 0;
	top->clk_sys = 0; top->clk_pix = 0;
	top->eval();

	FILE *ffr = fopen((out + "/frames.bin").c_str(), "wb");
	if (!ffr) { perror("frames.bin"); return 2; }

	// time in units; clk_sys half period 18, clk_pix half period 19
	uint64_t now = 0, nsys = 18, npix = 19 + phase;
	uint64_t sys_clks = 0, pix_clks = 0;

	// loader check
	std::vector<int> rom_seen(16384, 0), cart_seen(16384, 0);
	bool load_done_seen = false;
	// input frame capture (core stream at ce clks)
	std::vector<uint8_t> in_fr[2] = {std::vector<uint8_t>(912 * 312, 0), std::vector<uint8_t>(912 * 312, 0)};
	long in_frame = -1; int in_line = -1, in_x = -1;
	std::vector<uint8_t> line(912);
	long frames_seen = 0;
	// output capture
	std::vector<uint8_t> o_rgb(720 * 576 * 3);
	long out_frame = -1, shown_in = -1, frames_checked = 0;
	int o_row = -1, o_col = 0, o_px = 0, o_lines = 0, o_hs_w = 0, o_vs_lines = 0, o_lpx = 0, o_line_de = 0;
	int prev_hs = 1, prev_vs = 1, prev_de = 0, prev_lock = 0, relocks = 0, lock_events = 0;
	bool o_valid = false;
	int audio_prev_model = -1;
	long audio_stats[3] = {0, 0, 0};
	// VGA 15 kHz capture (de = c15b[2] one clk earlier)
	std::vector<uint8_t> v_rgb(1440 * 288 * 3);
	int v_prev_de = 0, v_row = 0, v_col = 0, v_hs_px = 0, v_line_px = 0, prev_csync = 1;
	long v_frames_checked = 0; long v_shown = -1; bool v_valid = false;
	size_t type_pos = 0;
	auto ps2_code = [](char c) -> int {
		const char *L = "\x1c\x32\x21\x23\x24\x2b\x34\x33\x43\x3b\x42\x4b\x3a\x31\x44\x4d\x15\x2d\x1b\x2c\x3c\x2a\x1d\x22\x35\x1a";
		const char *Dg = "\x45\x16\x1e\x26\x25\x2e\x36\x3d\x3e\x46";
		if (c >= 'A' && c <= 'Z') return (uint8_t)L[c - 'A'];
		if (c >= '0' && c <= '9') return (uint8_t)Dg[c - '0'];
		if (c == ' ') return 0x29; if (c == ',') return 0x41; if (c == '\n' || c == '|') return 0x5a;
		return -1;
	};
	long audio_checked = 0;

	auto frame_end_check = [&]() {
		if (!o_valid || shown_in < 0) return;
		if (o_lines != 624) FAIL("output frame %ld: %d lines (want 624)", out_frame, o_lines);
		if (o_row != 576) FAIL("output frame %ld: %d active lines (want 576)", out_frame, o_row);
		const std::vector<uint8_t> &f = in_fr[shown_in & 1];
		int scan = R->ks3_board__DOT__scan_w;
		long bad = 0;
		for (int y = 0; y < 576; y++)
			for (int x = 0; x < 720; x++) {
				int c = f[(15 + y / 2) * 912 + 150 + x];
				for (int k = 0; k < 3; k++) {
					uint8_t e = (y & 1) ? dim(PAL[c][k], scan) : PAL[c][k];
					if (o_rgb[(y * 720 + x) * 3 + k] != e) bad++;
				}
			}
		if (bad) FAIL("output frame %ld (input frame %ld): %ld components differ", out_frame, shown_in, bad);
		frames_checked++;
		for (long pf : ppm_frames)
			if (pf == out_frame || (pf < 0 && in_frame >= frames)) {
				char fn[256]; snprintf(fn, sizeof fn, "%s/hdmi_f%03ld.ppm", out.c_str(), out_frame);
				FILE *pp = fopen(fn, "wb");
				fprintf(pp, "P6\n720 576\n255\n"); fwrite(o_rgb.data(), 1, o_rgb.size(), pp); fclose(pp);
			}
	};

	// ---------------------------------------------------------------- stimulus
	struct Ps2 { std::vector<int> bits; size_t i = 0; uint64_t t = 0; int ph = 0; } ps2;
	auto ps2_send = [&](std::vector<uint8_t> bytes) {
		for (uint8_t b : bytes) {
			int par = 1;
			ps2.bits.push_back(0);
			for (int k = 0; k < 8; k++) { ps2.bits.push_back((b >> k) & 1); par ^= (b >> k) & 1; }
			ps2.bits.push_back(par);
			ps2.bits.push_back(1);
			ps2.bits.push_back(-1);                // inter-byte gap
		}
	};
	const uint64_t PS2_HALF = 18 * 2 * 600;        // ~21 us half period (sys clks * 36 units)
	uint64_t keyphase_t = 0; int kstep = 0;
	uint64_t keys_settle = 0;

	struct KCase { const char *name; std::vector<uint8_t> press, release; uint64_t mem, ext; std::vector<int> want; };
	auto D = [](int c) { return c; };
	const int SH = 0x37;
	std::vector<KCase> kc = {
		{"PS/2 A", {0x1c}, {0xf0, 0x1c}, 0, 0, {0x11}},
		{"PS/2 Z", {0x1a}, {0xf0, 0x1a}, 0, 0, {0x2a}},
		{"PS/2 shift+A", {0x12, 0x1c}, {0xf0, 0x1c, 0xf0, 0x12}, 0, 0, {0x11, SH}},
		{"PS/2 1", {0x16}, {0xf0, 0x16}, 0, 0, {0x01}},
		{"PS/2 shift+2 (UK \")", {0x12, 0x1e}, {0xf0, 0x1e, 0xf0, 0x12}, 0, 0, {0x02, SH}},
		{"PS/2 shift+' (UK @)", {0x12, 0x52}, {0xf0, 0x52, 0xf0, 0x12}, 0, 0, {0x10}},
		{"PS/2 = (shift -)", {0x55}, {0xf0, 0x55}, 0, 0, {0x0d, SH}},
		{"PS/2 shift+; (:)", {0x12, 0x4c}, {0xf0, 0x4c, 0xf0, 0x12}, 0, 0, {0x0a}},
		{"PS/2 Esc = BREAK", {0x76}, {0xf0, 0x76}, 0, 0, {0x32}},
		{"PS/2 Home = CLEAR", {0xe0, 0x6c}, {0xe0, 0xf0, 0x6c}, 0, 0, {0x31}},
		{"PS/2 Up", {0xe0, 0x75}, {0xe0, 0xf0, 0x75}, 0, 0, {0x2b}},
		{"PS/2 Right", {0xe0, 0x74}, {0xe0, 0xf0, 0x74}, 0, 0, {0x2e}},
		{"PS/2 KP6 (not E0)", {0x74}, {0xf0, 0x74}, 0, 0, {0x06}},
		{"PS/2 Enter", {0x5a}, {0xf0, 0x5a}, 0, 0, {0x30}},
		{"PS/2 Backspace", {0x66}, {0xf0, 0x66}, 0, 0, {0x2d}},
		{"PS/2 Caps Lock", {0x58}, {0xf0, 0x58}, 0, 0, {0x00, SH}},
		{"PS/2 Space", {0x29}, {0xf0, 0x29}, 0, 0, {0x2f}},
		{"PS/2 shift+8 (*)", {0x12, 0x3e}, {0xf0, 0x3e, 0xf0, 0x12}, 0, 0, {0x0a, SH}},
		{"PS/2 [ ", {0x54}, {0xf0, 0x54}, 0, 0, {0x2c, SH}},
		{"membrane Q", {}, {}, 1ull << 10, 0, {0x21}},
		{"membrane CAPS+1", {}, {}, (1ull << 0) | (1ull << 15), 0, {0x01, SH}},
		{"membrane SYM+P (\")", {}, {}, (1ull << 36) | (1ull << 25), 0, {0x02, SH}},
		{"membrane SYM+2 (@)", {}, {}, (1ull << 36) | (1ull << 16), 0, {0x10}},
		{"membrane CAPS+SYM+2 (@ forces SHIFT off)", {}, {}, (1ull << 0) | (1ull << 36) | (1ull << 16), 0, {0x10}},
		{"membrane ENTER", {}, {}, 1ull << 30, 0, {0x30}},
		{"membrane B", {}, {}, 1ull << 39, 0, {0x12}},
		{"membrane ext BREAK", {}, {}, 0, 1u << 6, {0x32}},
		{"membrane ext DOWN", {}, {}, 0, 1u << 15, {0x2c}},
		{"membrane ext UP", {}, {}, 0, 1u << 1, {0x2b}},
		{"membrane ext EDIT=CLEAR", {}, {}, 0, 1u << 7, {0x31}},
		{"membrane ext CAPS LOCK", {}, {}, 0, 1u << 2, {0x00, SH}},
		{"PS/2 A + membrane M", {0x1c}, {0xf0, 0x1c}, 1ull << 37, 0, {0x11, 0x1d}},
	};
	(void)D;

	uint64_t btn_t0 = 0;
	int btn_step = 0, resets_seen = 0, prev_core_reset = 1;

	for (;;) {
		bool sys = nsys <= npix;
		now = sys ? nsys : npix;
		if (sys) {
			nsys += 18;
			top->clk_sys = !top->clk_sys;
			if (top->clk_sys) {
				// ---- pre-edge sampling (what the board's registers see)
				if (R->ks3_board__DOT__ce && R->ks3_board__DOT__pix_valid) {
					if (R->ks3_board__DOT__line_start) {
						if (R->ks3_board__DOT__frame_start) {
							frames_seen++; in_frame++; in_line = 0;
						} else if (in_line >= 0) in_line++;
						in_x = 0;
					}
					if (in_x >= 0 && in_x < 912) {
						int c = R->ks3_board__DOT__pix_blank ? 8 : R->ks3_board__DOT__pixel;
						line[in_x] = R->ks3_board__DOT__pixel;
						if (in_frame >= 0 && in_line >= 0 && in_line < 312) in_fr[in_frame & 1][in_line * 912 + in_x] = c;
						if (++in_x == 912 && in_frame >= 0 && in_frame < frames) fwrite(line.data(), 1, 912, ffr);
					}
				}
				ce_pre = R->ks3_board__DOT__ce;
				rst_pre = R->ks3_board__DOT__core_reset;
				if (R->ks3_board__DOT__rom_we) {
					int a = R->ks3_board__DOT__rom_addr;
					if (R->ks3_board__DOT__rom_din != rom[a]) FAIL("ROM byte %04x: loaded %02x want %02x", a, R->ks3_board__DOT__rom_din, rom[a]);
					rom_seen[a]++;
				}
				if (R->ks3_board__DOT__cart_we) {
					int a = R->ks3_board__DOT__rom_addr;
					if (!cartfn || R->ks3_board__DOT__rom_din != cart[a]) FAIL("cartridge byte %04x: loaded %02x", a, R->ks3_board__DOT__rom_din);
					cart_seen[a]++;
				}
				sys_clks++;
				if (sys_clks == 40) top->locked = 1;
			}
			top->eval();
			// ---- SRAM model (combinational read, write on WE rising)
			static int prev_we = 1;
			if (!top->ram_cs_n && !top->ram_oe_n) top->ram_dq_i = sram[top->ram_a];
			else top->ram_dq_i = 0xdead;
			if (prev_we == 0 && top->ram_we_n == 1 && top->ram_dq_oe) {
				uint16_t &w = sram[top->ram_a];
				if (!top->ram_lb_n) w = (w & 0xff00) | (top->ram_dq_o & 0xff);
				if (!top->ram_ub_n) w = (w & 0x00ff) | (top->ram_dq_o & 0xff00);
			}
			prev_we = top->ram_we_n;
			top->eval();
			if (!top->clk_sys) continue;
			ce_check(ce_pre, rst_pre);

			// ---- post-edge checks, clk_sys
			if (!R->ks3_board__DOT__loading && !R->ks3_board__DOT__rom_we && !R->ks3_board__DOT__cart_we && !load_done_seen) {
				load_done_seen = true;
				for (int a = 0; a < 16384; a++)
					if (rom_seen[a] != 1 || cart_seen[a] != (cfg && cartfn ? 1 : 0)) {
						FAIL("ROM/cartridge byte %04x written %d/%d times", a, rom_seen[a], cart_seen[a]); break;
					}
				int want_scan = cfg ? cfg_scan : 0, want_snd = cfg ? cfg_hsnd : 1, want_15k = cfg ? !cfg_sd : 0;
				if (R->ks3_board__DOT__scan_w != want_scan) FAIL("config scanlines %d want %d", R->ks3_board__DOT__scan_w, want_scan);
				if (R->ks3_board__DOT__cfg_hsnd != want_snd) FAIL("config hdmi sound %d want %d", R->ks3_board__DOT__cfg_hsnd, want_snd);
				if (R->ks3_board__DOT__vga_15k != want_15k) FAIL("config vga 15k %d want %d", R->ks3_board__DOT__vga_15k, want_15k);
				if (R->ks3_board__DOT__cfg_cart != (cfg && cartfn ? 1 : 0)) FAIL("config cart flag");
				printf("loader: done at clk %llu, ROM 16384 bytes OK,%s config %s\n", (unsigned long long)sys_clks,
				       cfg && cartfn ? " cartridge 16384 bytes OK," : "", cfg ? "parsed" : "defaults");
			}
			// audio model (audio register = mix of the previous clk's state)
			{
				static int pd, pse, psl, pme, pms, prst = 1;
				int a = top->audio;
				if (audio_prev_model >= 0 && !prst) {
					int m = mix_model(audio_prev_model, pd, pse, psl, pme, pms);
					if (a != m) FAIL("audio %d want %d (dac %d sbs %d/%d mux %d/%d)", a, m, pd, pse, psl, pme, pms);
					audio_checked++;
				}
				audio_prev_model = a;
				static int amin = 4096, amax = -1; static long achg = 0; static int alast = -1;
				if (!prst) { if (a < amin) amin = a; if (a > amax) amax = a; if (a != alast) achg++; alast = a; }
				audio_stats[0] = amin; audio_stats[1] = amax; audio_stats[2] = achg;
				pd = R->ks3_board__DOT__dac; pse = R->ks3_board__DOT__sbs_enabled; psl = R->ks3_board__DOT__sbs_level;
				pme = R->ks3_board__DOT__mux_enabled; pms = R->ks3_board__DOT__mux_source; prst = R->ks3_board__DOT__core_reset;
			}
			int cr = R->ks3_board__DOT__core__DOT__warm;   // Dragon reset = core warm reset at a cycle end
			if (cr && !prev_core_reset) resets_seen++;
			prev_core_reset = cr;

			// ---- PS/2 bit engine (device drives clock and data)
			if (ps2.i < ps2.bits.size() && now >= ps2.t) {
				int b = ps2.bits[ps2.i];
				if (b < 0) { top->ps2_clk = 1; top->ps2_dat = 1; ps2.t = now + PS2_HALF * 6; ps2.i++; }
				else if (ps2.ph == 0) { top->ps2_dat = b; top->ps2_clk = 1; ps2.ph = 1; ps2.t = now + PS2_HALF / 2; }
				else if (ps2.ph == 1) { top->ps2_clk = 0; ps2.ph = 2; ps2.t = now + PS2_HALF; }
				else { top->ps2_clk = 1; ps2.ph = 0; ps2.t = now + PS2_HALF / 2; ps2.i++; }
			}
			bool ps2_idle = ps2.i >= ps2.bits.size();

			// ---- typing (video test): one key per 2 frames' worth of clks
			// (press, hold, release, gap: the ROM debounces)
			if (!type_str.empty() && type_pos < 2 * type_str.size() && in_frame >= type_frame && ps2_idle && now >= keyphase_t) {
				char ch = type_str[type_pos / 2];
				int c = ps2_code(ch);
				if (ch == '+') {                   // PC Shift+= (symbolic map: Dragon SHIFT+;)
					if (type_pos & 1) ps2_send({0xf0, 0x55, 0xf0, 0x12}); else ps2_send({0x12, 0x55});
				} else if (c >= 0) {
					if (type_pos & 1) ps2_send({0xf0, (uint8_t)c}); else ps2_send({(uint8_t)c});
				}
				type_pos++;
				keyphase_t = now + 36ull * 2 * 284544 * 3;   // hold 3 frames, gap 3 (as sim/system M2)
			}

			// ---- key test sequencer (after the loader)
			if (keytest && load_done_seen && ps2_idle && now >= keyphase_t) {
				int ci = kstep / 2;
				if (ci < (int)kc.size()) {
					KCase &k = kc[ci];
					if ((kstep & 1) == 0) {               // press
						top->mem_keys = k.mem; top->mem_ext = k.ext;
						ps2_send(k.press);
						kstep++;
						keyphase_t = now + 36ull * 2000;  // settle after the bytes
					} else {                              // check, release
						uint64_t want = 0;
						for (int d : k.want) want |= 1ull << d;
						uint64_t got = R->ks3_board__DOT__keys;
						if (got != want) FAIL("key case '%s': matrix %014llx want %014llx", k.name, (unsigned long long)got, (unsigned long long)want);
						else printf("keys: %-42s ok\n", k.name);
						top->mem_keys = 0; top->mem_ext = 0;
						ps2_send(k.release);
						kstep++;
						keyphase_t = now + 36ull * 2000;
					}
				} else if (ci == (int)kc.size()) {
					// all released?
					if (R->ks3_board__DOT__keys != 0) FAIL("keys stuck after release: %014llx", (unsigned long long)R->ks3_board__DOT__keys);
					// joysticks: left connector up+right+B, right connector down+left
					top->joy_l = (1 << 3) | (1 << 0) | (1 << 4);
					top->joy_r = (1 << 2) | (1 << 1);
					kstep += 2; keyphase_t = now + 36ull * 100;
				} else if (ci == (int)kc.size() + 1) {
					unsigned long long ax = R->ks3_board__DOT__joy_axis;
					unsigned long long want = (65535ull << 48) | (0ull << 32) | (0ull << 16) | 65535ull;
					if (ax != want) FAIL("joy_axis %016llx want %016llx", ax, want);
					else printf("joystick: axes ok\n");
					if (R->ks3_board__DOT__joy_fire != 1) FAIL("joy_fire %d want 1", R->ks3_board__DOT__joy_fire);
					top->joy_l = 0; top->joy_r = 0;
					// F7: scanline weight +1
					ps2_send({0x83}); ps2_send({0xf0, 0x83});
					kstep += 2; keyphase_t = now + 36ull * 2000;
				} else if (ci == (int)kc.size() + 2) {
					if (R->ks3_board__DOT__scan_w != ((cfg_scan + 1) & 3)) FAIL("F7 scanlines %d", R->ks3_board__DOT__scan_w);
					else printf("keys: F7 scanline weight ok\n");
					int r0 = resets_seen;
					(void)r0;
					ps2_send({0x0c}); ps2_send({0xf0, 0x0c});   // F4: Dragon reset
					kstep += 2; keyphase_t = now + 36ull * 4000;
				} else if (ci == (int)kc.size() + 3) {
					if (resets_seen < 1) FAIL("F4 did not reset the core");
					else printf("keys: F4 Dragon reset ok\n");
					if (top->reboot) FAIL("reboot asserted early");
					ps2_send({0x05}); ps2_send({0xf0, 0x05});   // F1: reboot to Next
					kstep += 2; keyphase_t = now + 36ull * 2000;
				} else if (ci == (int)kc.size() + 4) {
					if (!top->reboot) FAIL("F1 did not request reboot");
					else printf("keys: F1 reboot request ok\n");
					break;
				}
			}

			// ---- button test (DB_PERIOD shortened by the Makefile)
			if (btntest && load_done_seen && now >= btn_t0) {
				switch (btn_step) {
				case 0: top->btn_reset_n = 0; btn_t0 = now + 36ull * 255 * 6; btn_step++; resets_seen = 0; break;
				case 1: top->btn_reset_n = 1; btn_t0 = now + 36ull * 255 * 6; btn_step++; break;
				case 2:
					if (resets_seen != 1) FAIL("short reset press: %d core resets", resets_seen);
					else printf("buttons: short reset press = Dragon reset ok\n");
					if (top->reboot) FAIL("short press rebooted");
					top->btn_reset_n = 0; btn_t0 = now + 36ull * 255 * 20; btn_step++; break;
				case 3:
					if (!top->reboot) FAIL("long reset press did not request reboot");
					else printf("buttons: long reset press = reboot ok\n");
					goto done;
				}
			}
		} else {
			npix += 19;
			top->clk_pix = !top->clk_pix;
			top->eval();
			if (!top->clk_pix) continue;
			pix_clks++;
			// ---- clk_pix checks on the HDMI stream
			int hs = top->hd_hs_n, vs = top->hd_vs_n, de = top->hd_de, lk = top->vid_locked;
			if (lk && !prev_lock) lock_events++;
			if (!lk && prev_lock) { relocks++; FAIL("genlock lost at pix clk %llu", (unsigned long long)pix_clks); }
			prev_lock = lk;
			o_lpx++;
			if (!hs) o_hs_w++;
			if (prev_hs && !hs) {                       // line start (hsync fall)
				if (o_valid && o_lpx != 864) FAIL("line %d of frame %ld: %d px", o_lines, out_frame, o_lpx);
				o_lpx = 0;
				o_lines++;
				if (!vs) o_vs_lines++;
			}
			if (!prev_hs && hs) {
				if (o_valid && o_hs_w != 64) FAIL("hsync width %d", o_hs_w);
				o_hs_w = 0;
			}
			if (prev_vs && !vs) {                       // frame start (vsync fall)
				frame_end_check();
				if (!keytest && !btntest && in_frame >= frames) break;
				out_frame++;
				o_valid = lk && prev_lock;
				o_lines = 0; o_row = 0; shown_in = -1;
				o_vs_lines = 0;
			}
			if (!prev_vs && vs && o_valid && o_vs_lines != 5) FAIL("vsync %d lines", o_vs_lines);
			if (de) {
				if (!prev_de) { o_col = 0; if (shown_in < 0) shown_in = in_frame; }
				if (o_row < 576 && o_col < 720) {
					o_rgb[(o_row * 720 + o_col) * 3 + 0] = top->hd_r;
					o_rgb[(o_row * 720 + o_col) * 3 + 1] = top->hd_g;
					o_rgb[(o_row * 720 + o_col) * 3 + 2] = top->hd_b;
				}
				o_col++;
			} else if (prev_de) {
				if (o_valid && o_col != 720) FAIL("de width %d", o_col);
				o_row++;
			}
			prev_hs = hs; prev_vs = vs; prev_de = de;
			// ---- VGA 15 kHz stream (only when the board is in 15k mode)
			if (R->ks3_board__DOT__vga_15k) {
				int vde = v_prev_de, cs = top->vga_hs_n;
				v_prev_de = (R->ks3_board__DOT__c15b >> 2) & 1;
				if (R->ks3_board__DOT__c15b & 1) { v_row = 0; v_col = 0; }   // vsync: frame starts
				v_line_px++;
				if (!cs) v_hs_px++;
				if (prev_csync && !cs) {               // csync fall: line start, or a vsync serration edge
					// 1728 per line; around the 3-line vsync (inverted csync): 1696, 160, 1600
					if (v_valid && v_line_px != 1728 && v_line_px != 1696 && v_line_px != 160 && v_line_px != 1600)
						FAIL("15k: csync fall-to-fall %d px", v_line_px);
					v_line_px = 0;
				}
				if (!prev_csync && cs) {
					if (v_valid && v_hs_px != 128 && v_hs_px != 32 && v_hs_px != 1600 && v_hs_px != 1568)
						FAIL("15k: csync low %d px", v_hs_px);
					v_hs_px = 0;
				}
				prev_csync = cs;
				if (vde) {
					if (v_col == 0 && v_row == 0) v_shown = in_frame;
					if (v_row < 288 && v_col < 1440) {
						v_rgb[(v_row * 1440 + v_col) * 3 + 0] = top->vga_r;
						v_rgb[(v_row * 1440 + v_col) * 3 + 1] = top->vga_g;
						v_rgb[(v_row * 1440 + v_col) * 3 + 2] = top->vga_b;
					}
					v_col++;
				} else if (v_col) {
					if (v_valid && v_col != 1440) FAIL("15k: active width %d", v_col);
					v_col = 0;
					if (++v_row == 288) {
						if (v_valid && v_shown >= 0) {
							const std::vector<uint8_t> &f = in_fr[v_shown & 1];
							long bad = 0;
							for (int y = 0; y < 288; y++)
								for (int x = 0; x < 1440; x++)
									for (int k = 0; k < 3; k++)
										if (v_rgb[(y * 1440 + x) * 3 + k] != PAL[f[(15 + y) * 912 + 150 + x / 2]][k]) bad++;
							if (bad) FAIL("15k frame (input %ld): %ld components differ", v_shown, bad);
							v_frames_checked++;
						}
						v_row = 0;
						v_valid = lk;
					}
				}
			}
		}
	}
done:
	fclose(ffr);
	printf("clk_sys %llu, clk_pix %llu (ratio %.6f, want %.6f)\n", (unsigned long long)sys_clks,
	       (unsigned long long)pix_clks, (double)pix_clks / sys_clks, 18.0 / 19.0);
	if (!keytest && !btntest) {
		printf("video: %ld input frames, %ld output frames checked, lock acquired %d time(s), lost %d\n",
		       frames_seen, frames_checked, lock_events, relocks);
		if (lock_events != 1) FAIL("lock acquired %d times", lock_events);
		if (frames_checked < frames - 2) FAIL("only %ld frames checked", frames_checked);
	}
	if (v_frames_checked) printf("vga 15k: %ld frames checked\n", v_frames_checked);
	printf("audio: %ld clks checked against the sound.c model (range %ld..%ld, %ld changes)\n",
	       audio_checked, audio_stats[0], audio_stats[1], audio_stats[2]);
	{
		int nmc = 0;
		std::string ex;
		for (size_t i = 0; i < ce_vars.size(); i++) {
			nmc += ce_vars[i].mc;
			if (ce_nonce[i]) ex += std::string(" ") + ce_vars[i].name + "(" + std::to_string(ce_nonce[i]) + ")";
		}
		printf("ce check: %llu clk_sys edges, %d multicycle / %d excluded flop variables;"
		       " changed on edges without ce:%s\n", (unsigned long long)ce_edges, nmc,
		       (int)ce_vars.size() - nmc, ex.empty() ? " none" : ex.c_str());
	}
	printf(fails ? "RESULT: FAIL (%d)\n" : "RESULT: PASS\n", fails);
	delete top;
	return fails ? 1 : 0;
}
