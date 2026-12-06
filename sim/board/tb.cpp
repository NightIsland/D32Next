// sim/board/tb.cpp - D32Next KS3 board-logic testbench (ks3_board + dragon_core).
//
// Two clocks with exactly the hardware ratio (f_pix = 18/19 f_sys), with the
// machine clock switch of ks3_top modelled (pkg2: Dragon 32 / 64 periods,
// see "Machine clocks" below).  A behavioural 2M x 16 SRAM is
// preloaded the way the Next firmware would (16 KiB pages through the
// nextreg 0x04 window: byte S = page*16384 + offset -> word S>>1, lane S&1).
//
// Checks (any failure -> exit 1):
//   loader : every ROM byte written into the core equals the ROM page (SRAM,
//            as the firmware or later the helper filled it; standalone: the
//            file); config fields parsed (or defaults when no block)
//   timing : 864 px/line, 624 lines/frame, 720x576 active, sync widths,
//            genlock acquired once and never lost
//   frames : every output frame equals the input frame it shows (no tearing,
//            no dropped/repeated frames), incl. scanline weighting
//   keys   : (--test keys) PS/2 and membrane mapping onto the Dragon matrix,
//            function keys, joysticks
//   buttons: (--test buttons) short/long reset button press
//   audio  : the mixer output equals a C model of XRoar sound.c every clk
//   media  : (--media N) N random byte reads/writes through the board's media
//            port (tb_dsk_*, the arbiter path of dragon_core med_*), against a
//            model of 192 KiB at SRAM page 72 (the M5c drive 0 slot); latency
//            1..63 clks; the rest of the SRAM image unchanged.  Every core
//            media read (DragonDOS, tape) must return the SRAM model's byte
//   fb     : (VIDEO_FB build, --fb) 625-line output from a free-running
//            clk_pix: every output frame equals one whole input frame, in
//            order (repeats/drops counted, no tearing)
//   diag   : (--test diag) NMI held at power-on: the diagnostics screen
//            equals a render of diag_gen.py's template with the live values,
//            which equal the stimulus (ROM CRC-32, membrane, PS/2, joysticks);
//            test tone periods; F10 leaves it
//   type   : (--type, --expect) keys typed over PS/2 ('~' = wait 30
//            frames, '^' = F10); at the end the text must be in the Dragon's RAM (screen
//            codes).  Media come from the helper (SD cards, --script)
//   pause  : the board's write-side stream (wr/e_ls/e_fs) is captured, so the
//            frames shown while the helper pauses the core are checked too
//   tape   : (--test tape) EAR pin -> cas_in: a 1200 Hz square wave is
//            followed (inverted, within 64 clks), a 0.3 us glitch is ignored,
//            a level held 2 ms relaxes to the idle cas_in = 1; and on every
//            run MIC = the previous clk's DAC bit 5
//   ce     : every dragon_core flip-flop in the multicycle set of
//            rtl/board/ks3_timing.xdc (build/ce_check.h, tools/board/ce_flops.py)
//            changes only on the edge ending a ce clk (cold reset aside, if the
//            edge after it is still in reset)
//   roms   : (--no-fwrom) the firmware loaded no ROMs (pages 12/13 keep the
//            SRAM fill), so the helper must load them from the SD card (M5d)
//   coco   : (M7; --coco: a COCO = 1 build, NTSC 480p: 858 px/line, 524
//            (FB 525) lines, 720x480 active, 62-px hsync, 6-line vsync, 240
//            visible input lines from 14; --cocopal: COCO_PAL = 1, 576p as
//            the Dragon, input window from line 14): CoCo palettes, and the
//            frames expected through XRoar's 2-bit artefact renderer when the
//            helper's VIDEO register enables it (group colour of ticks 0 and
//            2 of each 4-tick group from tick 254, BLACK/WHITE only)
//   becker : (P2; --becker X0[,X1..]) the Pi UART: tools/dw/dwserver.h behind a
//            UART model on pi_rxd/pi_txd (8N1 at --becker-baud, default
//            923077 = a Pi PL011 at 48 MHz set to 921600; the server's bytes
//            start only while pi_rts_n is low, one after another, the first
//            --becker-lat clks after the command; pi_cts_n low = the Pi lets
//            the board send).  Every byte from the board must have a start
//            and a stop bit at the model's sampling points (its middles);
//            --becker-out writes drive 0 after the run, --becker-log the
//            server's command log.  The core's rate (HW BECKER) must match.
//   xadc   : (xadcfix; --xadc N) a model of the XADC's DRP (UG480 v1.9 fig.
//            5-3): a one-clk DEN is answered 4 clks later by a one-clk DRDY
//            with DO = the status register's code (temperature A0B0h = 43.2 C,
//            VCCINT 5550h = 1.00 V, VCCAUX 99A0h = 1.80 V); the first N DENs
//            are dropped (no DRDY, as on the first KS3 hardware); no DEN in
//            the 20 clks after por (UG480 p. 72) or while one is pending, DEN
//            one clk only, and the dropped reads re-issued.  Without --xadc
//            DRDY stays low (the firmware shows no readings)
// Outputs: frames.bin (core pixel stream, tracediff format), hdmi_fNNN.ppm;
// --bus P: the core's bus cycles (tick A R|W D, ticks from the reset as
// tools/xroar-ref), one file per cold reset: P.0.txt from the first start,
// P.1.txt from the next cold reset, ...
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
#include <algorithm>
#ifndef NO_CE                                // builds for --no-ce runs only (sim/board Makefile)
#include "ce_check.h"
#endif
#include "diag_ref.h"
#include "sdcard.h"
#include "../../tools/dw/dwserver.h"

static Vks3_board *top;
static std::vector<uint16_t> sram(1 << 21, 0xa5a5);
static int fails = 0;
static int ff_max = 0;                       // frame buffer writer FIFO high-water mark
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

static uint32_t crc32(const std::vector<uint8_t> &d) {
	uint32_t c = 0xffffffff;
	for (uint8_t b : d) { c ^= b; for (int k = 0; k < 8; k++) c = (c >> 1) ^ (c & 1 ? 0xedb88320 : 0); }
	return ~c;
}

// --------------------------------------------------------------------------
// Palette (must match ks3_board.v) and scanline dimming
static const uint8_t PAL_D[16][3] = {
	{29,170,29},{255,255,131},{27,22,107},{107,15,27},{255,255,255},{29,152,113},
	{255,70,255},{255,92,29},{5,5,5},{0,16,0},{46,3,0},{255,255,131},{0,0,0},{0,0,0},{0,0,0},{0,0,0}};
static const uint8_t PAL_N[16][3] = {      // M7: NTSC CoCo (xroar_palette 100 ntsc) + artefact LUT 12..14
	{46,188,36},{255,255,151},{44,37,129},{131,26,55},{255,255,255},{46,173,115},
	{255,90,255},{255,112,59},{13,13,13},{0,31,0},{68,7,0},{255,255,173},{0,128,255},{255,128,0},{0,0,0},{0,0,0}};
static const uint8_t PAL_P[16][3] = {      // M7: PAL CoCo (xroar_palette 100 pal)
	{29,174,21},{255,255,131},{27,22,107},{109,14,36},{255,255,255},{29,156,93},
	{255,68,255},{255,89,39},{5,5,5},{0,17,0},{47,2,0},{255,255,155},{0,128,255},{255,128,0},{0,0,0},{0,0,0}};
static const uint8_t (*PAL)[3] = PAL_D;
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
static uint64_t ce_dbgw;                    // M11: CPU register changes in clks with the debug write port
static void ce_check(bool ce_pre, bool rst_pre, bool dbgwe_pre) {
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
		// the debug unit's register write port (machine stopped at a boundary; ks3_timing.xdc dbg_*)
		if (dbgwe_pre && !strncmp(ce_vars[i].name, "cpu.", 4) && strchr("abxyusdcp", ce_vars[i].name[4]) &&
		    (!ce_vars[i].name[5] || !strcmp(ce_vars[i].name + 4, "pc") || !strcmp(ce_vars[i].name + 4, "dp") ||
		     !strcmp(ce_vars[i].name + 4, "cc"))) { ce_dbgw++; continue; }
		if (ce_vars[i].mc && ce_nonce[i] < 3)
			FAIL("ce check: %s changed on an edge without ce (clk_sys edge %llu)", ce_vars[i].name, (unsigned long long)ce_edges);
		ce_nonce[i]++;
	}
	ce_rst_chg = chg;
}

int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	const char *romfn = nullptr, *dosfn = nullptr, *test = "video";
	bool standalone = false, fb = false, nmi_start = false;
	long media_n = 0;
	std::string want, expect;
	uint64_t sh = 0, ph = 0;                       // --halfs: clk half periods (ps, VIDEO_FB build)
	std::string out = "out";
	long frames = 8;
	int cfg = 1, cfg_sd = 1, cfg_scan = 0, cfg_hsnd = 1, phase = 7;
	std::vector<long> ppm_frames;
	SdCard sdc[2];
	int osd_frame_req = 0;                        // render checks wanted
	long osd_frames_checked = 0;
	std::vector<uint16_t> osd_snap(1024);
	int osd_m_snap = 0;                           // helper OSD register {bg, fg, frozen, 80 columns}
	std::string osd_frame_name;                   // frame <name>: also write out/<name>.idx (golden compare)
	const char *script_fn = nullptr;
	const char *fdc_fn = nullptr;                // --fdc: DragonDOS controller accesses (see below)
	const char *tape_fn = nullptr;               // --tapelog: tape player MOTOR/TAPE events (see below)
	const char *bus_fn = nullptr;                // --bus: bus trace since the last cold reset
	bool no_ce = false, fwrom = true;
	bool fwcfg = false;                           // --fwcfg
	int fwsd = 1;                                 // --fwcfg0: the boot card on CS0 (bootcard)
	const char *cfg_path = nullptr;
	int coco = 0;
	std::string type_str; long type_frame = 66;
	DwServer dw;                                  // --becker (P2)
	const char *becker = nullptr, *becker_out = nullptr;
	double bk_baud = 48e6 / 16 / 3.25;            // the PL011's 921600
	uint64_t bk_lat = 2000, bk_due = 0, bk_rt0 = 0, bk_tt0 = 0;
	int bk_ri = -1, bk_ti = -1;                   // bit being sampled / sent (-1: idle)
	unsigned bk_rb = 0, bk_tb = 0;
	long bk_bytes = 0;
	bool bk_on = false;
	int xd_drop = -1, xd_due = 0, xd_den = 0, xd_ans = 0;   // --xadc: drops left (-1 = no model), DRDY countdown
	unsigned xd_a = 0;
	uint64_t xd_first = 0;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--rom") romfn = argv[++i];
		else if (a == "--frames") frames = atol(argv[++i]);
		else if (a == "--out") out = argv[++i];
		else if (a == "--nocfg") cfg = 0;
		else if (a == "--sd") cfg_sd = atoi(argv[++i]);
		else if (a == "--scan") cfg_scan = atoi(argv[++i]);
		else if (a == "--test") test = argv[++i];
		else if (a == "--phase") phase = atoi(argv[++i]);
		else if (a == "--ppm") ppm_frames.push_back(atol(argv[++i]));
		else if (a == "--type") { type_frame = atol(argv[++i]); type_str = argv[++i]; }
		else if (a == "--dos") dosfn = argv[++i];
		else if (a == "--standalone") standalone = true;
		else if (a == "--fb") fb = true;
		else if (a == "--nmi") nmi_start = true;
		else if (a == "--media") media_n = atol(argv[++i]);
		else if (a == "--want") want = argv[++i];        // fb: "rep" or "drop" must occur, "any": either may
		else if (a == "--expect") expect = argv[++i];
		else if (a == "--halfs") { sh = atol(argv[++i]); ph = atol(argv[++i]); }
		else if (a == "--sd0" || a == "--sd1") {         // SD card image [":sdsc"]
			std::string f = argv[++i]; bool hc = true;
			if (f.size() > 5 && f.substr(f.size() - 5) == ":sdsc") { f.resize(f.size() - 5); hc = false; }
			if (!sdc[a[4] - '0'].load(f, hc)) return 2;
		}
		else if (a == "--script") script_fn = argv[++i];
		else if (a == "--fdc") fdc_fn = argv[++i];
		else if (a == "--tapelog") tape_fn = argv[++i];
		else if (a == "--no-ce") no_ce = true;           // skip the ce check (speed: long runs)
		else if (a == "--bus") bus_fn = argv[++i];
		else if (a == "--no-fwrom") fwrom = false;       // no ROMs in pages 12/13 (kept in SRAM, or the old resource= lines)
		else if (a == "--xadc") xd_drop = atoi(argv[++i]);
		else if (a == "--fwcfg") fwcfg = true;           // romsimp: core.cfg resource=d32next.cfg,15 from the --sd1 card
		else if (a == "--fwcfg0") fwcfg = true, fwsd = 0; // ... from the --sd0 card (bootcard: the boot card on CS0)
		else if (a == "--cfgpath") cfg_path = argv[++i]; // the config block's core path (default /MACHINES/DRAGON/ or COCO)
		else if (a == "--becker") becker = argv[++i];
		else if (a == "--becker-out") becker_out = argv[++i];
		else if (a == "--becker-log") dw.log = fopen(argv[++i], "w");
		else if (a == "--becker-baud") bk_baud = atof(argv[++i]);
		else if (a == "--becker-lat") bk_lat = atol(argv[++i]);
		else if (a == "--coco") coco = 1;                // M7: COCO = 1 build (NTSC)
		else if (a == "--cocopal") coco = 2;             // ... COCO_PAL = 1
	}
	const bool ntsc = coco == 1;
	PAL = coco == 1 ? PAL_N : coco == 2 ? PAL_P : PAL_D;
	const int HTOT = ntsc ? 858 : 864, ACT = ntsc ? 480 : 576, HSW = ntsc ? 62 : 64, VSL = ntsc ? 6 : 5;
	const int VST = coco ? 14 : 15, OSDY = ntsc ? 24 : 48, FLINES = ntsc ? 262 : 312;
	if (!romfn) { fprintf(stderr, "--rom required\n"); return 2; }
	for (unsigned d = 0; becker && *becker; d++) {
		std::string fn(becker, strcspn(becker, ","));
		if (d > 3 || !dw.load(d, fn.c_str())) { fprintf(stderr, "--becker: can't read %s\n", fn.c_str()); return 2; }
		becker += fn.size() + (becker[fn.size()] == ',');
		bk_on = true;
	}
	std::vector<uint8_t> rom = readfile(romfn);
	rom.resize(16384, 0xff);
	if (!standalone && fwrom) fw_load(12, rom);    // resource=d32.rom,12 (standalone: BRAM)
	std::vector<uint8_t> dos;
	if (dosfn) { dos = readfile(dosfn); dos.resize(8192, 0xff); if (!standalone && fwrom) fw_load(13, dos); }  // resource=ddos10.rom,13
	// a byte of the ROM / DragonDOS page as the loader reads it (standalone: the BRAM image)
	auto page_byte = [&](int page, unsigned a) -> int {
		if (standalone) return page == 12 ? rom[a] : dos.empty() ? -1 : dos[a & 8191];
		unsigned s = page * 16384 + (page == 13 ? a & 8191 : a);
		return (sram[s >> 1] >> (8 * (s & 1))) & 0xff;
	};
	const unsigned MPAGE = 72;                     // --media: model at the drive 0 slot
	std::vector<uint8_t> img(12 * 16384);
	{ uint32_t r = 12345; for (auto &b : img) { r = r * 1103515245 + 12345; b = r >> 16; } }
	if (media_n) fw_load(MPAGE, img);
	// romsimp --fwcfg: the Next firmware's resource=d32next.cfg,15 (tbblue cores.c
	// loadResource: 16 KiB pages from 15, nothing cleared after the file), read
	// from the boot card (--sd1, machines/<dragon|coco>/) at power-on and again
	// at each "restart" (the firmware runs again; the helper may have saved it)
	auto fw_cfg = [&]() -> bool {
		std::string t = out + "/fwcfg.img";
		FILE *fp = fopen(t.c_str(), "wb");
		if (!fp || fwrite(sdc[fwsd].img.data(), 1, sdc[fwsd].img.size(), fp) != sdc[fwsd].img.size()) { if (fp) fclose(fp); return false; }
		fclose(fp);
		std::string c = "MTOOLS_SKIP_CHECK=1 mtype -i " + t + (coco ? " ::/machines/coco/d32next.cfg" : " ::/machines/dragon/d32next.cfg") + " 2>/dev/null";
		FILE *pp = popen(c.c_str(), "r");
		std::vector<uint8_t> d;
		for (int ch; pp && (ch = fgetc(pp)) != EOF; ) d.push_back(ch);
		bool ok = pp && pclose(pp) == 0;
		remove(t.c_str());
		if (ok) fw_load(15, d);
		return ok;
	};
	if (fwcfg && (!sdc[fwsd].present || !fw_cfg())) { fprintf(stderr, "--fwcfg: no d32next.cfg on the --sd1 card (the firmware stops: ERROR)\n"); return 2; }
	if (cfg) {                                     // config=14,0 (cores.c layout)
		for (int i = 0; i < 256; i++) fw_poke(14, i, 0);
		fw_poke(14, 1, cfg_sd); fw_poke(14, 2, 0); fw_poke(14, 4, cfg_scan); fw_poke(14, 6, cfg_hsnd);
		const char *path = cfg_path ? cfg_path : coco ? "/MACHINES/COCO/" : "/MACHINES/DRAGON/";
		for (int i = 0; path[i]; i++) fw_poke(14, 32 + i, path[i]);
	}
	bool keytest = !strcmp(test, "keys"), btntest = !strcmp(test, "buttons"), diagtest = !strcmp(test, "diag");
	bool tapetest = !strcmp(test, "tape");
	if (diagtest) nmi_start = true;
	// Machine clocks (pkg2): ks3_top's BUFGMUX_CTRLs, modelled.  Genlock: clk_sys
	// / clk_pix = 19/18 exactly in both chains; half periods 18k / 19k units with
	// k = 970 (Dragon 32, 28.64 MHz at 1 unit = 1 ps) or 977 (Dragon 64, 28.43
	// MHz).  VIDEO_FB (--halfs S P): clk_sys half S for the Dragon 64, S x 970 /
	// 977 for the Dragon 32; clk_pix fixed at P.  Power-on: Dragon 32.  On a
	// change of the board's clk_d64 the next edges of both clocks come later, at
	// unrelated instants, as from a mux switching on the new clock's edge.
	// M7 CoCo (one chain, never switched): NTSC 143/152 x 122 units (28.66
	// MHz), PAL CoCo 18/19 x 976 (28.46 MHz); VIDEO_FB: --halfs as given
	const bool vfb_halfs = sh != 0;
	const uint64_t sh64 = vfb_halfs ? sh : 18 * 977, ph64 = vfb_halfs ? ph : 19 * 977;
	const uint64_t sh32 = vfb_halfs ? (coco ? sh : sh * 970 / 977) : ntsc ? 143 * 122 : coco ? 18 * 976 : 18 * 970,
	               ph32 = vfb_halfs ? ph : ntsc ? 152 * 122 : coco ? 19 * 976 : 19 * 970;
	sh = sh32; ph = ph32;
	if (!vfb_halfs) phase *= ntsc ? 122 : coco ? 976 : 970;
	int clk64 = 0, clk_switches = 0;
	const uint64_t CLKU = 2 * sh;                  // one clk_sys in time units
	const int VLINES = ntsc ? (fb ? 525 : 524) : fb ? 625 : 624;
	// expected output index of input tick t of a line (M7 artefacts: XRoar render_cmp_2bit)
	auto exp_idx = [&](const uint8_t *ln, int t) -> int {
		int art = R->ks3_board__DOT__hlp__DOT__vid_art;
		int c = ln[t] & 15;
		if (!coco || !art) return c;
		int g = t - ((t - 2) & 3), c0 = ln[g], c2 = ln[g + 2];   // (bit 4: not the Dragon's picture)
		if ((c0 == 4 || c0 == 8) && (c2 == 4 || c2 == 8)) {
			int i = (c0 == 4) * 2 + (c2 == 4);
			c = i == 0 ? 14 : i == 3 ? 4 : (i == 1) ^ (art == 2) ? 12 : 13;
		}
		return c;
	};
	// expected cartridge-port content at start-up: DragonDOS (mirrored); later
	// loads (the helper's CART register): the SRAM image at cart_src, or DOS
	std::vector<uint8_t> cexp, rexp;
	if (dosfn) for (int a = 0; a < 16384; a++) cexp.push_back(page_byte(13, a));
	for (int a = 0; a < 16384; a++) rexp.push_back(page_byte(12, a));
	long cart_loads = 0, cart_bytes = 0, rom_loads = 0;
	uint64_t started_clk = 0;
	std::vector<uint16_t> sram0 = sram;

	top = new Vks3_board;
	top->eval();
#ifndef NO_CE
	ce_vars = CE_VARS(R);
#endif
	for (auto &v : ce_vars) ce_snap.emplace_back((const uint8_t *)v.p, (const uint8_t *)v.p + v.n);
	ce_nonce.assign(ce_vars.size(), 0);
	bool ce_pre = false, rst_pre = true, dbgwe_pre = false;
	top->locked = 0;
	top->ps2_clk = 1; top->ps2_dat = 1;
	top->btn_reset_n = 1; top->btn_mf_n = nmi_start ? 0 : 1; top->btn_drive_n = 1; top->ear = 1;
	top->pi_rxd = 1; top->pi_cts_n = 0;            // the Pi's TXD idle, RTS asserted
	top->mem_keys = 0; top->mem_ext = 0; top->joy_l = 0; top->joy_r = 0;
	top->clk_sys = 0; top->clk_pix = 0;
	top->eval();

	// --fdc FILE: the core's bus cycles at $FF40-$FF43 (WD2797) as "A R|W D",
	// without status reads ($FF40 R: their number depends on timing), for a
	// comparison with XRoar's bus trace filtered the same way
	FILE *ffdc = fdc_fn ? fopen(fdc_fn, "w") : nullptr;
	// --tapelog FILE: the CAS player's motor and level changes as sim/system's
	// MOTOR/TAPE event lines (XRoar patch 0006 ticks), ticks counted in core
	// ticks (ce clks outside pauses) from the start: compared with XRoar's
	// relative to a motor-on (sim/board make rec)
	FILE *ftape = tape_fn ? fopen(tape_fn, "w") : nullptr;
	uint64_t tp_t = 0;
	int tp_tick = 0, tp_m = 0, tp_l = 1;
	FILE *fbus = bus_fn ? fopen((std::string(bus_fn) + ".0.txt").c_str(), "w") : nullptr;
	uint64_t b_tick = 0;
	uint64_t m_tick = 0;                         // machine ticks since the last cold reset (script tick)
	int b_rst = 1, b_seg = 0;
	FILE *ffr = fopen((out + "/frames.bin").c_str(), "wb");
	if (!ffr) { perror("frames.bin"); return 2; }

	// time in units (above)
	uint64_t now = 0, nsys = sh, npix = ph + phase;
	uint64_t sys_clks = 0, pix_clks = 0;

	// loader check
	std::vector<int> rom_seen(32768, 0), cart_seen(16384, 0);   // ROM: D64 (M6) loads 32 KiB, IC18 from page 15
	bool load_done_seen = false;
	// input frame capture (core stream at ce clks)
	std::vector<std::vector<uint8_t>> in_fr(8, std::vector<uint8_t>(912 * 312, 0));
	long in_frame = -1; int in_line = -1, in_x = -1;
	// the machine's own frames (M11 phase 2b, frame buffer builds): the stream
	// without the stretches the core is stopped (c_stop), so a frame interrupted
	// by a stop is joined with its rest after the resume, as the FB writer does
	std::vector<std::vector<uint8_t>> mfr(8, std::vector<uint8_t>(912 * 312, 0));
	long m_frame = -1, stop_out = -1000, fb_frz = 0, fb_frzshow = 0, fb_stopfr = 0; int m_line = -1, m_x = -1;
	long fb_joined = 0; int fb_resumed = 0, fb_lp = -1;   // the frame a stop interrupted, checked in SRAM when complete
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
		if (c == ' ') return 0x29; if (c == ',') return 0x41; if (c == '/') return 0x4a; if (c == '.') return 0x49; if (c == '=') return 0x55; if (c == '\n' || c == '|') return 0x5a;
		if (c == '^') return 0x09;                // F10: diagnostics screen on/off (every frame distinct)
		return -1;
	};
	long audio_checked = 0;
	long fb_last = -1, fb_rep = 0, fb_drop = 0;
	int skip_frames = 0;                          // output frames not compared (core cold reset)
	long frames_skipped = 0;
	bool diag_chk = false;
	long diag_checked = 0;

	// diagnostics screen: render diag_gen.py's template with the RTL's live
	// values (diag_hv/diag_bv) and compare, skipping cells that change by
	// themselves (frame counters, lock, tape pins)
	auto hvnib = [&](int n) -> int { return (R->ks3_board__DOT__diag_hv[n / 8] >> ((n % 8) * 4)) & 15; };
	auto bvbit = [&](int n) -> int { return (R->ks3_board__DOT__diag_bv[n / 32] >> (n % 32)) & 1; };
	auto hvval = [&](int b, int n) { uint64_t v = 0; for (int i = n - 1; i >= 0; i--) v = (v << 4) | hvnib(b + i); return v; };
	auto bvval = [&](int b, int n) { uint64_t v = 0; for (int i = n - 1; i >= 0; i--) v = (v << 1) | bvbit(b + i); return v; };
	auto diag_render_check = [&](int scan) {
		long bad = 0, cells = 0;
		for (int y = 0; y < ACT; y++)
			for (int x = 0; x < 720; x++) {
				int yy = y / 2, row = yy / 8, gy = yy % 8, col = x / 16, gx = (x % 16) / 2;
				int c = DIAG_TMPL[fb][standalone][row][col], fg, ch = 0, solid = 0;
				if (diag_volatile(c)) continue;
				if (c & 0x100) {
					if (c & 0x80) { int b = bvbit(c & 127); ch = b ? 0x31 : 0x30; fg = b ? 1 : 0; }
					else { int n = hvnib(c & 127); ch = n < 10 ? 0x30 + n : n - 9; fg = 0; }
				} else if (c & 0x80) { solid = 1; fg = c & 15; }
				else { ch = c & 63; fg = row == 0 ? 1 : 4; }
				int idx = solid || ((DIAG_FONT[ch & 63][gy] >> (7 - gx)) & 1) ? fg : 8;
				cells++;
				for (int k = 0; k < 3; k++) {
					uint8_t e = (y & 1) ? dim(PAL[idx][k], scan) : PAL[idx][k];
					if (o_rgb[(y * 720 + x) * 3 + k] != e) bad++;
				}
			}
		if (bad) FAIL("diagnostics frame %ld: %ld components differ from the template render", out_frame, bad);
		FILE *pp = fopen((out + "/diag.ppm").c_str(), "wb");
		fprintf(pp, "P6\n720 %d\n255\n", ACT); fwrite(o_rgb.data(), 1, 720 * ACT * 3, pp); fclose(pp);
		diag_checked++;
	};

	auto frame_end_check = [&]() {
		if (skip_frames > 0) { skip_frames--; frames_skipped++; return; }   // around a core cold reset (video re-phased)
		if (!o_valid || shown_in < 0) return;
		if (o_lines != VLINES) FAIL("output frame %ld: %d lines (want %d)", out_frame, o_lines, VLINES);
		if (o_row != ACT) FAIL("output frame %ld: %d active lines (want %d)", out_frame, o_row, ACT);
		int scan = R->ks3_board__DOT__scan_w;
		auto diff = [&](std::vector<std::vector<uint8_t>> &ring, long fi) {
			const std::vector<uint8_t> &f = ring[fi & 7];
			long bad = 0;
			for (int y = 0; y < ACT; y++)
				for (int x = 0; x < 720; x++) {
					int c = exp_idx(&f[(VST + y / 2) * 912], 150 + x);
					for (int k = 0; k < 3; k++) {
						uint8_t e = (y & 1) ? dim(PAL[c][k], scan) : PAL[c][k];
						if (o_rgb[(y * 720 + x) * 3 + k] != e) bad++;
					}
				}
			return bad;
		};
		if (!fb) {
			long bad = diff(in_fr, shown_in);
			if (bad) FAIL("output frame %ld (input frame %ld): %ld components differ", out_frame, shown_in, bad);
		} else {                                   // a whole complete machine frame, in order
			bool stopr = out_frame - stop_out <= 2;  // the core stopped during this output frame or just before
			long got = -1;
			for (long fi = m_frame - 1; fi >= 0 && fi >= m_frame - 6; fi--)
				if (!diff(mfr, fi)) { got = fi; break; }
			if (got >= 0) {
				if (got < fb_last) FAIL("output frame %ld shows input frame %ld after %ld", out_frame, got, fb_last);
				else if (got == fb_last) { if (stopr) fb_frz++; else fb_rep++; }
				else if (fb_last >= 0) fb_drop += got - fb_last - 1;
				if (got == fb_last || (fb_last >= 0 && got > fb_last + 1))
					printf("fb: output frame %ld shows machine frame %ld after %ld%s\n", out_frame, got, fb_last, stopr ? " (core stopped)" : "");
				fb_last = got;
				if (out_frame == stop_out && (R->ks3_board__DOT__hlp__DOT__osd_m & 2)) fb_frzshow++;
			} else if (stopr) {                    // while stopped: the replacement stream (OSD), written
				long bad = 0;                      // while read, so any pixel of a recent stream or machine frame
				for (int y = 0; y < ACT; y += 2)
					for (int x = 0; x < 720; x++) {
						bool ok = false;
						for (int s = 0; s < 13 && !ok; s++) {
							long fi = s < 7 ? in_frame - s : m_frame - (s - 6);
							if (fi < 0) continue;
							const std::vector<uint8_t> &f = s < 7 ? in_fr[fi & 7] : mfr[fi & 7];
							const uint8_t *e = PAL[exp_idx(&f[(VST + y / 2) * 912], 150 + x)];
							ok = !memcmp(&o_rgb[(y * 720 + x) * 3], e, 3);
						}
						if (!ok) bad++;
					}
				if (bad) FAIL("output frame %ld (core stopped): %ld pixels from no recent frame", out_frame, bad);
				fb_stopfr++;
			} else FAIL("output frame %ld equals no complete machine frame (%ld..%ld)", out_frame, m_frame - 6, m_frame - 1);
		}
		if (diag_chk && R->ks3_board__DOT__diag) diag_render_check(scan);
		// helper OSD: the frame must show the OSD buffer rendered with the OSD
		// font over the Dragon picture (buffer unchanged during the frame)
		bool osd_same = true;
		for (int i = 0; i < 1024; i++) {
			uint16_t v = R->ks3_board__DOT__hlp__DOT__osd[i];
			if (v != osd_snap[i]) osd_same = false;
			osd_snap[i] = v;
		}
		static int menu_prev = 0;                   // menu open during the whole frame too
		int menu_now = R->ks3_board__DOT__hlp__DOT__menu;
		if (!menu_prev) osd_same = false;
		menu_prev = menu_now;
		int om = R->ks3_board__DOT__hlp__DOT__osd_m;
		if (om != osd_m_snap) osd_same = false;
		osd_m_snap = om;
		if (osd_frame_req && osd_same && menu_now && !R->ks3_board__DOT__diag) {
			long bad = 0, px = 0;
			for (int y = 0; y < ACT; y++)
				for (int x = 0; x < 720; x++) {
					int ox = x - 40, oy = y / 2 - OSDY;
					if (ox < 0 || ox >= 640 || oy < 0 || oy >= 192) continue;
					uint16_t v = osd_snap[(oy / 8) * 40 + ox / 16];
					int bit, c;
					if (om & 1) {                       // 80 columns: the register's colours
						int ch = v >> ((ox & 8) ? 8 : 0) & 0xff;
						bit = ((OSD_FONT[ch & 0x7f][oy % 8] >> (7 - ox % 8)) & 1) ^ (ch >> 7);
						c = bit ? om >> 2 & 15 : om >> 6 & 15;
					} else {
						bit = ((OSD_FONT[v & 0x7f][oy % 8] >> (7 - (ox % 16) / 2)) & 1) ^ ((v >> 7) & 1);
						c = bit ? (v >> 8) & 15 : v >> 12;
					}
					if (c == 15) continue;
					px++;
					for (int k = 0; k < 3; k++) {
						uint8_t e = (y & 1) ? dim(PAL[c][k], scan) : PAL[c][k];
						if (o_rgb[(y * 720 + x) * 3 + k] != e) bad++;
					}
				}
			if (bad) FAIL("OSD frame %ld: %ld components differ from the buffer render", out_frame, bad);
			char fn[256]; snprintf(fn, sizeof fn, "%s/osd_%ld.ppm", out.c_str(), osd_frames_checked);
			FILE *pp = fopen(fn, "wb");
			fprintf(pp, "P6\n720 %d\n255\n", ACT); fwrite(o_rgb.data(), 1, 720 * ACT * 3, pp); fclose(pp);
			printf("osd: frame %ld equals the OSD buffer render (%ld OSD pixels) -> %s\n", out_frame, px, fn);
			if (!osd_frame_name.empty()) {       // the OSD window as palette indices (even output lines), one hex digit a pixel
				FILE *xf = fopen((out + "/" + osd_frame_name + ".idx").c_str(), "w");
				for (int oy = 0; oy < 192; oy++) {
					for (int ox = 0; ox < 640; ox++) {
						const uint8_t *p = &o_rgb[((2 * (oy + OSDY)) * 720 + 40 + ox) * 3];
						int c = 0;
						while (c < 16 && memcmp(p, PAL[c], 3)) c++;
						fputc("0123456789abcdef?"[c], xf);
					}
					fputc('\n', xf);
				}
				fclose(xf);
				printf("osd: OSD window of frame %ld -> %s/%s.idx\n", out_frame, out.c_str(), osd_frame_name.c_str());
				osd_frame_name.clear();
			}
			osd_frames_checked++;
			osd_frame_req--;
		}
		frames_checked++;
		for (long pf : ppm_frames)
			if (pf == out_frame || (pf < 0 && in_frame >= frames)) {
				char fn[256]; snprintf(fn, sizeof fn, "%s/hdmi_f%03ld.ppm", out.c_str(), out_frame);
				FILE *pp = fopen(fn, "wb");
				fprintf(pp, "P6\n720 %d\n255\n", ACT); fwrite(o_rgb.data(), 1, 720 * ACT * 3, pp); fclose(pp);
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
	const uint64_t PS2_HALF = CLKU * 600;          // ~21 us half period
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

	// helper: console, SD cards, script (--script; commands in sim/board/menu.script)
	std::string con, con_line;
	size_t con_pos = 0;
	std::vector<std::string> scr;
	if (script_fn) {
		FILE *sf = fopen(script_fn, "r");
		if (!sf) { perror(script_fn); return 2; }
		char lb[512];
		while (fgets(lb, sizeof lb, sf)) {
			std::string l = lb;
			while (!l.empty() && (l.back() == '\n' || l.back() == '\r')) l.pop_back();
			if (!l.empty() && l[0] != '#') scr.push_back(l);
		}
		fclose(sf);
	}
	size_t sp = 0;
	uint64_t s_until = 0, s_deadline = 0, restart_t = 0, s_scr_ms = 8000;   // screen/ram wait (timeout <ms>)
	unsigned s_vbase = 0x400;                    // screen window (vbase <hex>)
	int snap_ws = 0, snap_loads = 0;              // snap2: a snapshot load: the write-side frame not measured; loads
	int restarts = 0, cold_resets = 0, relock_ok = 0, dbg_early = 0;   // dbg_early: debug stops before the first frame (M11)
	uint64_t last_dwrite = 0;                    // last core disk write (script diskidle)
	bool s_end = false, h_trap = false;
	uint64_t mem_hold = 0, mem_rel_t = 0, rst_rel_t = 0;
	auto show_screen = [&]() {                    // the Dragon's text screen, for the log
		const uint8_t *ram = &R->ks3_board__DOT__core__DOT__ram[0];
		for (int y = 0; y < 16; y++) {
			std::string t;
			for (int x = 0; x < 32; x++) { int v = ram[0x400 + y * 32 + x] & 0x3f; t += (char)(v < 0x20 ? v + 0x40 : v); }
			printf("screen: |%s|\n", t.c_str());
		}
	};
	auto osd_row = [&](int r) {                   // 80 columns (OSD [0]): two characters a word
		std::string t;
		int w80 = R->ks3_board__DOT__hlp__DOT__osd_m & 1;
		for (int c = 0; c < (w80 ? 80 : 40); c++) {
			int ch = R->ks3_board__DOT__hlp__DOT__osd[r * 40 + (w80 ? c / 2 : c)] >> (w80 && (c & 1) ? 8 : 0) & 0x7f;
			t += ch >= 0x20 && ch < 0x7f ? (char)ch : '?';
		}
		while (!t.empty() && t.back() == ' ') t.pop_back();
		return t;
	};

	// media port engine and diagnostics sequence state
	bool m_busy = false; long m_done = 0, m_nw = 0; uint64_t m_t0 = 0, m_next = 0, m_maxlat = 0, m_rng = 99;
	int m_we = 0; unsigned m_addr = 0; uint8_t m_data = 0;
	int dg_step = 0; uint64_t dg_t = 0; long tone_edges = 0;
	long core_media = 0;
	uint64_t btn_t0 = 0;
	int btn_step = 0, resets_seen = 0, prev_core_reset = 1;

	for (;;) {
		bool sys = nsys <= npix;
		now = sys ? nsys : npix;
		if (sys) {
			nsys += sh;
			top->clk_sys = !top->clk_sys;
			if (top->clk_sys) {
				// ---- pre-edge sampling (what the board's registers see)
				// the board's write-side stream (the core's, or during a pause the
				// board's own continuation: ks3_board wr / e_ls / e_fs)
				// genlock: once the core's video has started (fs_seen), every write-side frame is
				// FLINES x 912 ticks, the output's frame (ROADMAP 7: a warm reset must not move it)
				// a snapshot load: the frame of the go and the first whole frame after it are
				// not measured (romtxt, 6 Dec: with the load at another video phase the
				// leftover offset, 32 ticks, fell in the frame after the go's)
				static long ws_t = -1;
				static int ws_skip = 0;
				if (snap_ws) ws_skip = 2;
				if (R->ks3_board__DOT__core_reset || snap_ws) ws_t = -1;
				snap_ws = 0;
				if (R->ks3_board__DOT__wr && ws_t >= 0) ws_t++;
				if (R->ks3_board__DOT__wr && R->ks3_board__DOT__e_ls && R->ks3_board__DOT__e_fs) {
					if (ws_t >= 0 && ws_t != 912L * FLINES && !fb && !ws_skip)
						FAIL("write-side frame %ld: %ld ticks (want %d), at clk %llu", in_frame, ws_t, 912 * FLINES, (unsigned long long)sys_clks);
					if (ws_skip) ws_skip--;
					ws_t = R->ks3_board__DOT__fs_seen || !R->ks3_board__DOT__c_stop ? 0 : -1;
				}
				if (R->ks3_board__DOT__wr) {
					if (R->ks3_board__DOT__e_ls) {
						if (R->ks3_board__DOT__e_fs) {
							frames_seen++; in_frame++; in_line = 0;
						} else if (in_line >= 0) in_line++;
						in_x = 0;
					}
					if (in_x >= 0 && in_x < 912) {
						int c = R->ks3_board__DOT__pix_blank ? 8 : R->ks3_board__DOT__pixel;
						line[in_x] = R->ks3_board__DOT__pixel;
						c = R->ks3_board__DOT__wpix;     // what the board shows (diagnostics included)
						if (coco && !R->ks3_board__DOT__wnat) c |= 16;   // not the Dragon's picture: no artefacts
						if (in_frame >= 0 && in_line >= 0 && in_line < FLINES) in_fr[in_frame & 7][in_line * 912 + in_x] = c;
						if (++in_x == 912 && in_frame >= 0 && in_frame < frames && !R->ks3_board__DOT__c_pause) fwrite(line.data(), 1, 912, ffr);
						if (!R->ks3_board__DOT__c_stop) {          // the machine's frames (mfr)
							if (R->ks3_board__DOT__e_ls) {
								if (R->ks3_board__DOT__e_fs) { m_frame++; m_line = 0; } else if (m_line >= 0) m_line++;
								m_x = 0;
							}
							if (m_x >= 0 && m_x < 912) {
								if (m_frame >= 0 && m_line >= 0 && m_line < FLINES) mfr[m_frame & 7][m_line * 912 + m_x] = c;
								m_x++;
							}
						}
					}
				}
				if (R->ks3_board__DOT__c_stop) { stop_out = out_frame; if (fb && m_frame >= 0) fb_resumed = 1; }
				// frame buffer: the first buffer completed after a stop (W -> L) holds the interrupted
				// machine frame joined with its rest: compare it in SRAM with mfr (whatever the output shows)
				if (fb && R->ks3_board__DOT__fb_l != fb_lp) {
					fb_lp = R->ks3_board__DOT__fb_l;
					if (fb_resumed && !R->ks3_board__DOT__c_stop) {
						long bad = 0;
						for (int y = 0; y < (ntsc ? 240 : 288); y++)
							for (int x = 0; x < 720; x += 2) {
								int v = sram[0x060000 + (fb_lp << 16) + (y << 7) + x / 8] >> (4 * (x / 2 % 4)) & 15;
								if (v != exp_idx(&mfr[(m_frame - 1) & 7][(VST + y) * 912], 150 + x)) bad++;
							}
						if (bad) FAIL("frame buffer: machine frame %ld (resumed after a stop): %ld dots differ in SRAM", m_frame - 1, bad);
						else printf("fb: machine frame %ld, interrupted by a stop, is whole in the frame buffer\n", m_frame - 1);
						fb_joined++; fb_resumed = 0;
					}
				}
				// the core ticks: ce, not paused, not held by its debug unit (M11)
				bool cticks = R->ks3_board__DOT__ce && !R->ks3_board__DOT__c_pause && !R->ks3_board__DOT__core__DOT__dbg_hold;
				if (R->ks3_board__DOT__core_reset) m_tick = 0; else if (cticks) m_tick++;
				if (ffdc && cticks && R->ks3_board__DOT__core__DOT__cyc_end) {
					unsigned a = R->ks3_board__DOT__core__DOT__cyc_addr;
					int rd = R->ks3_board__DOT__core__DOT__cyc_rnw;
					if (a >= 0xff40 && a <= 0xff43 && !(rd && a == 0xff40))
						fprintf(ffdc, "%04x %c %02x\n", a, rd ? 'R' : 'W', R->ks3_board__DOT__core__DOT__cyc_data);
				}
				{                                         // pause transitions (board stream position)
					static int pp = 0;
					int cp = R->ks3_board__DOT__c_pause;
					if (cp != pp && getenv("TB_PAUSELOG"))
						printf("pause %d at clk %llu: wx %d wl %d pz %d/%d\n", cp, (unsigned long long)sys_clks,
						       R->ks3_board__DOT__wx, R->ks3_board__DOT__wl, R->ks3_board__DOT__pz_x, R->ks3_board__DOT__pz_l);
					pp = cp;
					if (getenv("TB_PAUSELOG") && R->ks3_board__DOT__core__DOT__warm)
						printf("warm at clk %llu: wx %d wl %d pause %d hold %d\n", (unsigned long long)sys_clks,
						       R->ks3_board__DOT__wx, R->ks3_board__DOT__wl, cp, R->ks3_board__DOT__core__DOT__dbg_hold);
					static uint64_t fs_t = 0; static int fs_l = 0;
					if (getenv("TB_PAUSELOG") && R->ks3_board__DOT__wr) {
						if (R->ks3_board__DOT__e_ls) fs_l++;
						static int after = 99, pcp = 0;
						if (pcp && !cp) after = 0;
						pcp = cp;
						if (R->ks3_board__DOT__e_ls && after < 12)
							printf("ls at clk %llu: wx %d wl %d\n", (unsigned long long)sys_clks, R->ks3_board__DOT__wx, R->ks3_board__DOT__wl), after++;
						if (R->ks3_board__DOT__e_ls && R->ks3_board__DOT__e_fs) {
							printf("fs at clk %llu: +%llu clks, %d lines, pause %d\n", (unsigned long long)sys_clks,
							       (unsigned long long)(sys_clks - fs_t), fs_l, cp);
							fs_t = sys_clks; fs_l = 0;
						}
					}
				}
				if (fbus) {                               // the bus trace restarts at each cold reset
					int rst = R->ks3_board__DOT__core_reset;
					if (rst && !b_rst && ftell(fbus) > 0) fbus = freopen((std::string(bus_fn) + "." + std::to_string(++b_seg) + ".txt").c_str(), "w", fbus);
					if (rst) b_tick = 0;
					else if (cticks) {
						if (R->ks3_board__DOT__core__DOT__cyc_end)
							fprintf(fbus, "%llu %04x %c %02x\n", (unsigned long long)b_tick, R->ks3_board__DOT__core__DOT__cyc_addr,
							        R->ks3_board__DOT__core__DOT__cyc_rnw ? 'R' : 'W', R->ks3_board__DOT__core__DOT__cyc_data);
						b_tick++;
					}
					b_rst = rst;
				}
				if (ftape) {
					if (tp_tick) tp_t++;
					tp_tick = cticks;
					int m = R->ks3_board__DOT__core__DOT__tape__DOT__motor, l = R->ks3_board__DOT__core__DOT__tape__DOT__level;
					if (m != tp_m) fprintf(ftape, "%llu MOTOR %d\n", (unsigned long long)(tp_t - 1), m);
					if (l != tp_l) fprintf(ftape, "%llu TAPE %d\n", (unsigned long long)(tp_t - (m && !tp_m)), l);
					tp_m = m; tp_l = l;
				}
				ce_pre = R->ks3_board__DOT__ce;
				rst_pre = R->ks3_board__DOT__core_reset;
				dbgwe_pre = R->ks3_board__DOT__core__DOT__dbg_we;
				ff_max = std::max(ff_max, (int)R->ks3_board__DOT__ff_n);
				if (R->ks3_board__DOT__rom_we) {
					int a = R->ks3_board__DOT__rom_addr, e = a < 16384 ? page_byte(12, a) : page_byte(15, a - 16384);
					if (R->ks3_board__DOT__rom_din != e) FAIL("ROM byte %04x: loaded %02x want %02x", a, R->ks3_board__DOT__rom_din, e);
					rom_seen[a]++;
					if (load_done_seen && a == 0) rom_loads++;
				}
				if (R->ks3_board__DOT__cart_we) {
					int a = R->ks3_board__DOT__rom_addr;
					if (!load_done_seen) {
						if (cexp.empty() || R->ks3_board__DOT__rom_din != cexp[a]) FAIL("cartridge port byte %04x: loaded %02x", a, R->ks3_board__DOT__rom_din);
						cart_seen[a]++;
					} else {                               // run-time change (helper)
						unsigned sa = R->ks3_board__DOT__cart_src + a;
						int e = R->ks3_board__DOT__cart_on ? (sram[sa >> 1] >> (8 * (sa & 1))) & 0xff : page_byte(13, a);
						if (R->ks3_board__DOT__rom_din != e) FAIL("run-time cartridge byte %04x: loaded %02x want %02x", a, R->ks3_board__DOT__rom_din, e);
						if (a == 0) cart_loads++;
						cart_bytes++;
					}
				}
				sys_clks++;
				if (sys_clks == 40) top->locked = 1;
				if (xd_drop >= 0) {                       // --xadc: the DRP (DEN as sampled by this edge)
					static const uint16_t xd_do[3] = { 0xa0b0, 0x5550, 0x99a0 };
					top->xadc_rdy = 0;
					if (xd_due && !--xd_due) { top->xadc_rdy = 1; top->xadc_do = xd_a < 3 ? xd_do[xd_a] : 0; xd_ans++; }
					static int xd_prev = 0;
					if (top->xadc_en) {
						if (xd_prev) FAIL("xadc: DEN high for more than one clk");
						if (!xd_den++) xd_first = sys_clks;
						if (sys_clks < 40 + 2 + 255 + 20) FAIL("xadc: DEN at clk %llu, before por + 20 DCLKs (clk 317)", (unsigned long long)sys_clks);
						if (xd_due || top->xadc_rdy) FAIL("xadc: DEN while a read is pending");
						if (xd_drop) xd_drop--; else { xd_due = 4; xd_a = top->xadc_addr; }
					}
					xd_prev = top->xadc_en;
				}
				if (bk_on) {                              // --becker: the Pi's UART and the DriveWire server
					double bc = (top->clk_d64 ? 28437500. : coco == 2 ? 28472222. : coco ? 28636364. : 28637566.) / bk_baud;
					if (bk_ri < 0) {
						if (top->pi_on && !top->pi_txd) { bk_ri = 0; bk_rb = 0; bk_rt0 = sys_clks; }
					} else if (sys_clks >= bk_rt0 + (uint64_t)((bk_ri + 0.5) * bc)) {
						bk_rb |= (unsigned)top->pi_txd << bk_ri;
						if (bk_ri == 0 && top->pi_txd) FAIL("becker: a start bit ends early at clk %llu", (unsigned long long)sys_clks);
						if (++bk_ri == 10) {
							if (!(bk_rb >> 9 & 1)) FAIL("becker: no stop bit at clk %llu", (unsigned long long)sys_clks);
							bool idle = dw.out.empty();
							dw.rx(bk_rb >> 1 & 0xff);
							if (idle && !dw.out.empty()) bk_due = sys_clks + bk_lat;
							bk_ri = -1; bk_bytes++;
						}
					}
					if (bk_ti < 0 && !dw.out.empty() && sys_clks >= bk_due && !top->pi_rts_n) {
						bk_tb = 0x200 | dw.out.front() << 1; dw.out.pop_front(); bk_ti = 0; bk_tt0 = sys_clks;
					}
					if (bk_ti >= 0) {
						bk_ti = (int)((sys_clks - bk_tt0) / bc);
						top->pi_rxd = bk_ti < 10 ? bk_tb >> bk_ti & 1 : 1;
						if (bk_ti >= 10) bk_ti = -1;
					}
				}
				// media port request (one clk)
				if (media_n && load_done_seen && !m_busy && m_done < media_n && sys_clks >= m_next) {
					m_rng = m_rng * 6364136223846793005ull + 1442695040888963407ull;
					m_we = (m_rng >> 60) & 1;
					m_addr = MPAGE * 16384 + (m_rng >> 20) % (12 * 16384);
					m_data = m_rng >> 40;
					R->ks3_board__DOT__tb_dsk_req = 1; R->ks3_board__DOT__tb_dsk_we = m_we;
					R->ks3_board__DOT__tb_dsk_addr = m_addr; R->ks3_board__DOT__tb_dsk_wdata = m_data;
					m_busy = true; m_t0 = sys_clks;
				}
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
			if (!no_ce) ce_check(ce_pre, rst_pre, dbgwe_pre);
			if (top->clk_d64 != clk64) {               // machine clock switch (BUFGMUX_CTRL model)
				clk64 = top->clk_d64; clk_switches++;
				printf("clock: Dragon %d chain from clk_sys %llu (core reset %d, vid_hold %d)\n", clk64 ? 64 : 32,
				       (unsigned long long)sys_clks, (int)R->ks3_board__DOT__core_reset, (int)top->vid_hold);
				if (!R->ks3_board__DOT__core_reset) FAIL("clock switch outside a core reset");
				if (!fb && !top->vid_hold) FAIL("clock switch without vid_hold");
				sh = clk64 ? sh64 : sh32; ph = clk64 ? ph64 : ph32;
				nsys += sh; npix += ph + ph * 3 / 7;
			}
			// ---- helper: SD cards on the SPI pins, console, trap
			top->sd_miso = sdc[0].pins(top->sd_cs0_n, top->sd_sclk, top->sd_mosi) &
			               sdc[1].pins(top->sd_cs1_n, top->sd_sclk, top->sd_mosi);
			if (R->ks3_board__DOT__hlp__DOT__con_stb) {
				char ch = R->ks3_board__DOT__hlp__DOT__con_byte;
				con += ch;
				if (ch != '\n') con_line += ch;
				else {
					printf("fw: %s\n", con_line.c_str());
					if (con_line.find("FAIL") != std::string::npos) FAIL("firmware reported a failure");
					con_line.clear();
				}
			}
			if (R->ks3_board__DOT__hlp__DOT__trap && !h_trap) { h_trap = true; FAIL("helper CPU trapped"); }
			if (R->ks3_board__DOT__tb_dsk_req) R->ks3_board__DOT__tb_dsk_req = 0;
			else if (m_busy && R->ks3_board__DOT__dsk_ack) {
				uint64_t lat = sys_clks - m_t0;
				if (lat < 1 || lat > 63) FAIL("media port latency %llu clks", (unsigned long long)lat);
				if (lat > m_maxlat) m_maxlat = lat;
				if (m_we) img[m_addr - MPAGE * 16384] = m_data;
				else if (R->ks3_board__DOT__dsk_rdata != img[m_addr - MPAGE * 16384])
					FAIL("media read %05x: %02x want %02x", m_addr, R->ks3_board__DOT__dsk_rdata, img[m_addr]);
				m_busy = false; m_done++; m_nw += m_we;
				m_next = sys_clks + ((m_rng >> 8) & 31);   // random gap, sometimes back to back
			} else if (m_busy && sys_clks - m_t0 > 64) { FAIL("media port: no ack"); m_busy = false; m_done++; }
// the core's own media requests (DragonDOS, tape): reads return the SRAM
// model's byte, writes reach it
{
	static int c_pend = 0, c_we = 0; static unsigned c_addr = 0; static uint64_t c_t0 = 0; static uint8_t c_wd = 0;
	if (R->ks3_board__DOT__c_dsk_req) {
		c_pend = 1; c_we = R->ks3_board__DOT__c_dsk_we; c_addr = R->ks3_board__DOT__c_dsk_addr; c_t0 = sys_clks;
		c_wd = R->ks3_board__DOT__c_dsk_wdata;
		core_media++;
		if (c_we) last_dwrite = sys_clks;
	} else if (c_pend && R->ks3_board__DOT__dsk_ack) {
		c_pend = 0;
		uint8_t m = (sram[c_addr >> 1] >> (8 * (c_addr & 1))) & 0xff;
		if (sys_clks - c_t0 > 63) FAIL("core media latency %llu", (unsigned long long)(sys_clks - c_t0));
		if (c_we ? m != c_wd : R->ks3_board__DOT__dsk_rdata != m)
			FAIL("core media %s %06x: %02x, SRAM %02x", c_we ? "write" : "read", c_addr, c_we ? c_wd : R->ks3_board__DOT__dsk_rdata, m);
	}
}

			// ---- post-edge checks, clk_sys
			if (!R->ks3_board__DOT__loading && !R->ks3_board__DOT__rom_we && !R->ks3_board__DOT__cart_we && !load_done_seen) {
				load_done_seen = true;
				for (int a = 0; a < 16384; a++)
					if (rom_seen[a] != 1 || cart_seen[a] != (cexp.empty() ? 0 : 1)) {
						FAIL("ROM/cartridge byte %04x written %d/%d times", a, rom_seen[a], cart_seen[a]); break;
					}
				int want_scan = cfg ? cfg_scan : 0, want_snd = cfg ? cfg_hsnd : 1, want_15k = cfg ? !cfg_sd : 0;
				if (R->ks3_board__DOT__scan_w != want_scan) FAIL("config scanlines %d want %d", R->ks3_board__DOT__scan_w, want_scan);
				if (R->ks3_board__DOT__cfg_hsnd != want_snd) FAIL("config hdmi sound %d want %d", R->ks3_board__DOT__cfg_hsnd, want_snd);
				if (R->ks3_board__DOT__vga_15k != want_15k) FAIL("config vga 15k %d want %d", R->ks3_board__DOT__vga_15k, want_15k);
				if (R->ks3_board__DOT__cart_on) FAIL("cartridge flag at start-up");
				uint32_t want_crc = crc32(rexp), got_crc = hvval(HV_rom_crc, 8);
				if (got_crc != want_crc) FAIL("diagnostics ROM CRC %08x want %08x", got_crc, want_crc);
				{
					int dk = 0, tp = 0, ok = cfg, ct = 0, ds = dosfn != nullptr;
					if (hvnib(HV_cfg_ok) != ok || hvnib(HV_cart) != ct || hvnib(HV_disk) != dk || hvnib(HV_tape) != tp ||
					    hvnib(HV_dos) != ds || hvnib(HV_cfg_sd) != !want_15k || hvnib(HV_cfg_scan) != want_scan ||
					    hvnib(HV_cfg_hsnd) != want_snd || hvnib(HV_mmcm) != 1)
						FAIL("diagnostics flags: config %d cart %d disk %d tape %d dos %d sd %d scan %d hsnd %d mmcm %d",
						     hvnib(HV_cfg_ok), hvnib(HV_cart), hvnib(HV_disk), hvnib(HV_tape), hvnib(HV_dos),
						     hvnib(HV_cfg_sd), hvnib(HV_cfg_scan), hvnib(HV_cfg_hsnd), hvnib(HV_mmcm));
				}
				if (hvval(HV_cart_crc, 8) != crc32(cexp)) FAIL("diagnostics cart CRC %08llx", (unsigned long long)hvval(HV_cart_crc, 8));
				printf("loader: done at clk %llu, ROM 16384 bytes OK (%s, CRC %08x),%s config %s, media %s\n",
				       (unsigned long long)sys_clks, standalone ? "BRAM" : "SRAM", got_crc,
				       cexp.empty() ? "" : " DragonDOS 16384 bytes OK,", cfg ? "parsed" : "defaults", "from the helper");
			}
			// audio model (audio register = mix of the previous clk's state)
			{
				static int pd, pse, psl, pme, pms, prst = 1;
				int a = R->ks3_board__DOT__audio;
				if (!R->ks3_board__DOT__diag && (top->audio_l != a || top->audio_r != a)) FAIL("audio_l/r %d/%d want %d", top->audio_l, top->audio_r, a);
				if (R->ks3_board__DOT__diag) {          // test tone half periods
					static int pl = -1, pr = -1; static uint64_t tl = 0, tr = 0;
					if (top->audio_l != pl) { if (pl >= 0 && tl && sys_clks - tl != 28438) FAIL("tone L half period %llu", (unsigned long long)(sys_clks - tl)); if (pl >= 0) { tl = sys_clks; tone_edges++; } pl = top->audio_l; }
					if (top->audio_r != pr) { if (pr >= 0 && tr && sys_clks - tr != 14219) FAIL("tone R half period %llu", (unsigned long long)(sys_clks - tr)); if (pr >= 0) { tr = sys_clks; tone_edges++; } pr = top->audio_r; }
				}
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
			{                                         // core cold resets after start-up
				static int pr = 1;
				int r = R->ks3_board__DOT__core_reset;
				if (r && !pr && load_done_seen) { cold_resets++; relock_ok++; }
				// M11, known limitation (BOARD.md "CPU debug monitor"): a debug stop before the
				// first frame since a cold reset runs the board's stream from its stale position,
				// so the output relocks once more when the core's first frame comes
				// (relock or not, depending on where the stale position meets the core's
				// first frame: the frames just after that resume are not compared either)
				static int dh_p = 0, dh_early = 0;
				int dh = R->ks3_board__DOT__core__DOT__dbg_hold;
				if (dh && !dh_p && !R->ks3_board__DOT__fs_seen && load_done_seen) {
					relock_ok++; skip_frames = 3; dbg_early++; dh_early = 1;
					printf("video: debug stop before the first frame since a cold reset: one more relock allowed\n");
				}
				if (!dh && dh_p && dh_early) { skip_frames = 3; dh_early = 0; }
				// snap2: a snapshot load (the chain shifted in: SCTL shift without rotate) puts
				// the VDG at another line, so the write side's frame around the go is off and
				// the output relocks once (snapshots.md 2.2, the phase 2 limit); the frames
				// after the go are not compared
				static int sl = 0;
				if (R->ks3_board__DOT__core__DOT__sn_cnt && !R->ks3_board__DOT__core__DOT__sn_rot) sl = 1;
				if (sl && !dh && dh_p) {
					relock_ok++; skip_frames = 3; snap_ws = 1; sl = 0; snap_loads++;
					printf("video: snapshot loaded: one relock allowed\n");
				}
				dh_p = dh;
				// skip the frames of a later cold reset and 3 after it: a power cycle ("restart")
				// holds the core until the helper has read the card (M6 #10), not 1023 clks
				if (r && started_clk) skip_frames = 3;
				// the first start: the helper releases the core once it has read the ROM
				// choice from the card; with the firmware's ROM (a known one) within 1.5 s
				static uint64_t ld_clk = 0;
				if (load_done_seen && !ld_clk) ld_clk = sys_clks;
				if (!r && pr && load_done_seen && !started_clk) {
					started_clk = sys_clks;
					printf("core: started %llu clks (%.2f ms) after the loader\n", (unsigned long long)(started_clk - ld_clk),
					       (started_clk - ld_clk) / 28437.5);
					if (fwrom && !standalone && started_clk - ld_clk > 42656250 + 1024)
						FAIL("the helper held the core %llu clks", (unsigned long long)(started_clk - ld_clk));
				}
				pr = r;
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

			// ---- helper script (one command at a time; see menu.script)
			if (mem_hold && sys_clks >= mem_rel_t) { top->mem_keys = 0; top->mem_ext = 0; mem_hold = 0; }
			if (rst_rel_t && sys_clks >= rst_rel_t) { top->btn_reset_n = 1; rst_rel_t = 0; }
			while (sp < scr.size() && !s_end && ps2_idle && !mem_hold && sys_clks >= s_until) {
				const std::string &l = scr[sp];
				size_t k = l.find(' ');
				std::string c = l.substr(0, k), arg = k == std::string::npos ? "" : l.substr(k + 1);
				const uint64_t MS = 28438;
				if (c == "wait") {                     // console text after the last match
					if (!s_deadline) s_deadline = sys_clks + 5000 * MS;
					size_t f = con.find(arg, con_pos);
					if (f == std::string::npos) {
						if (sys_clks > s_deadline) { FAIL("script line %zu: timeout waiting for \"%s\"", sp + 1, arg.c_str()); s_end = true; }
						break;
					}
					con_pos = f + arg.size(); s_deadline = 0;
				} else if (c == "ps2") {
					std::vector<uint8_t> b; unsigned v; const char *q = arg.c_str(); int n;
					while (sscanf(q, "%x%n", &v, &n) == 1) { b.push_back(v); q += n; }
					ps2_send(b);
				} else if (c == "mkey") {              // mkey <text>: PS/2 (US) make/break per char at once; '|' = Enter (M11 monitor)
					static const uint8_t kc[] = { 0x0e, 0x15, 0x16, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26,
						0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x41, 0x42,
						0x43, 0x44, 0x45, 0x46, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x52, 0x54, 0x55, 0x5b, 0x5d };
					static const char lo[] = "`q1zsaw2cxde43 vftr5nbhgy6mju78,kio09./l;p-'[=]\\", hi[] = "~Q!ZSAW@CXDE$# VFTR%NBHGY^MJU&*<KIO)(>?L:P_\"{+}|";
					std::vector<uint8_t> b;
					for (char ch : arg) {
						if (ch == '|') { b.insert(b.end(), { 0x5a, 0xf0, 0x5a }); continue; }
						const char *p = strchr(lo, ch), *q = p ? nullptr : strchr(hi, ch);
						if (!p && !q) { FAIL("script line %zu: mkey: no key for '%c'", sp + 1, ch); continue; }
						uint8_t k = kc[p ? p - lo : q - hi];
						if (q) b.push_back(0x12);
						b.insert(b.end(), { k, 0xf0, k });
						if (q) b.insert(b.end(), { 0xf0, 0x12 });
					}
					ps2_send(b);
				} else if (c == "mem") {               // membrane key index, held 3 ms
					int i = atoi(arg.c_str());
					if (i < 40) top->mem_keys = 1ull << i; else top->mem_ext = 1u << (i - 40);
					mem_hold = 1; mem_rel_t = sys_clks + 3 * MS;
				} else if (c == "nmi") top->btn_mf_n = !atoi(arg.c_str());
				else if (c == "rstbtn") { top->btn_reset_n = 0; rst_rel_t = sys_clks + atol(arg.c_str()); }   // red reset button held <arg> clk_sys clks
				else if (c == "resets") {              // resets: a core warm reset since the last "resets" (Dragon reset)
					static int r0 = 0;
					if (resets_seen == r0) FAIL("script line %zu: no core warm reset", sp + 1);
					r0 = resets_seen;
				}
				else if (c == "sleep") s_until = sys_clks + atol(arg.c_str()) * MS;
				else if (c == "tick") {                // tick <n>: until the machine has run n ticks since the
					uint64_t n = strtoull(arg.c_str(), nullptr, 0);   // last cold reset: pins the Dragon-side phase of
					if (m_tick < n) break;             // what follows (the firmware's timing does not move it)
					if (m_tick > n) { FAIL("script line %zu: tick %llu already passed (%llu)", sp + 1,
					                       (unsigned long long)n, (unsigned long long)m_tick); s_end = true; }
				}
				else if (c == "timeout") s_scr_ms = atol(arg.c_str());   // timeout <ms>: later screen/ram waits
				else if (c == "vbase") s_vbase = strtoul(arg.c_str(), nullptr, 16) & 0xfe00;   // vbase <hex>: screen window (OS-9: B800)
				else if (c == "test") R->ks3_board__DOT__hlp__DOT__tb_test = atoi(arg.c_str());
				else if (c == "osd") {                 // osd <row> <text>: row text, trailing spaces trimmed
					int r = atoi(arg.c_str());
					size_t t = arg.find(' ');
					std::string want = t == std::string::npos ? "" : arg.substr(t + 1), got = osd_row(r);
					if (got != want) FAIL("script line %zu: OSD row %d \"%s\" want \"%s\"", sp + 1, r, got.c_str(), want.c_str());
				} else if (c == "attr") {              // attr <row> <col> <hex>: cell attribute
					int r, cl; unsigned a;
					sscanf(arg.c_str(), "%d %d %x", &r, &cl, &a);
					unsigned got = R->ks3_board__DOT__hlp__DOT__osd[r * 40 + cl] >> 8;
					if (got != a) FAIL("script line %zu: OSD attr (%d,%d) %02x want %02x", sp + 1, r, cl, got, a);
				} else if (c == "fastfp") {           // fastfp <hex>: the core's M10.4 state {fp_on, FASTFP valid, safe_pc}
					unsigned got = R->ks3_board__DOT__core__DOT__fp_on << 17 | R->ks3_board__DOT__core__DOT__fp_cfg;
					if (got != strtoul(arg.c_str(), nullptr, 16)) FAIL("script line %zu: fastfp %05x", sp + 1, got);
				} else if (c == "menu") {
					if ((int)R->ks3_board__DOT__hlp__DOT__menu != atoi(arg.c_str())) FAIL("script line %zu: menu %d", sp + 1, R->ks3_board__DOT__hlp__DOT__menu);
				} else if (c == "dump") {
					FILE *df = fopen((out + "/" + arg + ".txt").c_str(), "w");
					for (int r = 0; r < 24; r++) fprintf(df, "%s\n", osd_row(r).c_str());
					fclose(df);
				} else if (c == "peek") {              // peek <CPU address hex> <byte hex>: the core's RAM (32K / 64K map, bank 0)
					unsigned ad, v;
					sscanf(arg.c_str(), "%x %x", &ad, &v);
					unsigned got = R->ks3_board__DOT__core__DOT__ram[ad & 0xffff];
					if (got != v) FAIL("script line %zu: RAM %04x = %02x want %02x", sp + 1, ad, got, v);
				} else if (c == "frozen") {            // frozen: two output frames shown the frozen machine frame (FB, OSD [1])
					static long want = -1;
					if (want < 0) { want = fb_frzshow + 2; s_deadline = sys_clks + 300 * MS; }
					if (fb_frzshow < want) {
						if (sys_clks > s_deadline) { FAIL("script line %zu: no frozen frame shown", sp + 1); s_end = true; }
						break;
					}
					want = -1; s_deadline = 0;
				} else if (c == "sram") {              // sram <byte address hex> <byte hex>
					unsigned ad, v;
					sscanf(arg.c_str(), "%x %x", &ad, &v);
					unsigned got = (sram[ad >> 1] >> (8 * (ad & 1))) & 0xff;
					if (got != v) FAIL("script line %zu: SRAM %06x = %02x want %02x", sp + 1, ad, got, v);
				} else if (c == "frame") {             // render-check the next frame with a stable OSD
					if (!s_deadline) { s_deadline = sys_clks + 200 * MS; osd_frame_req = 1; osd_frame_name = arg; }
					if (osd_frame_req) {
						if (sys_clks > s_deadline) { FAIL("script line %zu: no stable OSD frame", sp + 1); s_end = true; }
						break;
					}
					s_deadline = 0;
				} else if (c == "type") {             // type <keys>: typed to the Dragon over PS/2 (as --type)
					if (type_str != arg || type_pos == 0) { type_str = arg; type_pos = 0; type_frame = 0; }
					if (type_pos < 2 * type_str.size()) break;
					type_str.clear(); type_pos = 0;
				} else if (c == "screen" || c == "ram") {   // screen <text>: wait until it is on the text screen
					// ($0400-$05FF or vbase's, VDG codes); ram <text>: until it is anywhere in RAM (ASCII)
					if (!s_deadline) s_deadline = sys_clks + s_scr_ms * MS;
					if (sys_clks % 4096 && sys_clks <= s_deadline) break;   // RAM search: every 4096 clks
					std::string sc;
					for (char ch : arg) sc += c == "ram" ? ch : (char)(ch == ' ' ? 0x60 : (ch & 0x3f) | 0x40);
					const uint8_t *ram = &R->ks3_board__DOT__core__DOT__ram[0];
					const uint8_t *r0 = c == "ram" ? ram : ram + s_vbase, *r1 = c == "ram" ? ram + 65536 : ram + s_vbase + 0x200;
					// screen: characters compared without the inverse/semigraphics bits
					auto eq = [&](uint8_t a, char b) { return c == "ram" ? a == (uint8_t)b : (a & 0x3f) == ((uint8_t)b & 0x3f); };
					if (std::search(r0, r1, sc.begin(), sc.end(), eq) == r1) {
						if (sys_clks > s_deadline) {
							FAIL("script line %zu: \"%s\" not found (%s)", sp + 1, arg.c_str(), c.c_str());
							s_end = true;
							show_screen();
						}
						break;
					}
					s_deadline = 0;
				} else if (c == "diskidle") {         // diskidle <ms>: no core disk write for that long
					if (sys_clks - last_dwrite < (uint64_t)atol(arg.c_str()) * MS) break;
				} else if (c == "crc") {              // crc <rom> <cart>: CRC-32 of the ROMs as loaded (diagnostics values)
					unsigned long rc, cc;
					sscanf(arg.c_str(), "%lx %lx", &rc, &cc);
					if (hvval(HV_rom_crc, 8) != rc || hvval(HV_cart_crc, 8) != cc)
						FAIL("script line %zu: ROM CRC %08llx cart %08llx", sp + 1, (unsigned long long)hvval(HV_rom_crc, 8),
						     (unsigned long long)hvval(HV_cart_crc, 8));
				} else if (c == "text") show_screen();   // text: print the Dragon's text screen
				else if (c == "reboot") {           // reboot <0/1>: the board's reboot output
					if ((int)top->reboot != atoi(arg.c_str())) FAIL("script line %zu: reboot %d", sp + 1, top->reboot);
				} else if (c == "restart") {          // power cycle (clocks unlocked for 100 clks): firmware restarts
					if (!restart_t) { restart_t = sys_clks; top->locked = 0; restarts++; if (fwcfg && !fw_cfg()) FAIL("restart: --fwcfg: no d32next.cfg"); }
					if (sys_clks - restart_t < 100) break;
					top->locked = 1; restart_t = 0;
				} else if (c == "end") { s_end = true; frames = in_frame + 2; }
				else { FAIL("script line %zu: unknown command %s", sp + 1, c.c_str()); s_end = true; }
				if (!s_end || c == "end") printf("script: %s\n", l.c_str());
				sp++;
			}

			{                                         // a failed script stops the run soon
				static bool stop = false;
				if (s_end && sp < scr.size() && !stop) { stop = true; frames = in_frame + 2; }
			}
			// ---- typing (video test): one key per 2 frames' worth of clks
			// (press, hold, release, gap: the ROM debounces)
			if (!type_str.empty() && type_pos < 2 * type_str.size() && in_frame >= type_frame && ps2_idle && now >= keyphase_t) {
				char ch = type_str[type_pos / 2];
				int c = ps2_code(ch);
				if (ch == '~') {                   // wait 30 frames
					type_pos++;
				} else if (ch == '+') {                   // PC Shift+= (symbolic map: Dragon SHIFT+;)
					if (type_pos & 1) ps2_send({0xf0, 0x55, 0xf0, 0x12}); else ps2_send({0x12, 0x55});
				} else if (ch == '"') {            // UK Shift+2
					if (type_pos & 1) ps2_send({0xf0, 0x1e, 0xf0, 0x12}); else ps2_send({0x12, 0x1e});
				} else if (ch == '(' || ch == ')') {   // PC Shift+9 / Shift+0 (M9.2)
					uint8_t k = ch == '(' ? 0x46 : 0x45;
					if (type_pos & 1) ps2_send({0xf0, k, 0xf0, 0x12}); else ps2_send({0x12, k});
				} else if (ch == ':') {            // PC Shift+;
					if (type_pos & 1) ps2_send({0xf0, 0x4c, 0xf0, 0x12}); else ps2_send({0x12, 0x4c});
				} else if (c >= 0) {
					if (type_pos & 1) ps2_send({0xf0, (uint8_t)c}); else ps2_send({(uint8_t)c});
				}
				type_pos++;
				keyphase_t = now + CLKU * 2 * 284544 * (ch == '~' ? 15 : 3);   // hold 3 frames, gap 3 (as sim/system M2)
			}

			// ---- key test sequencer (after the loader)
			if (keytest && started_clk && ps2_idle && now >= keyphase_t) {
				int ci = kstep / 2;
				if (ci < (int)kc.size()) {
					KCase &k = kc[ci];
					if ((kstep & 1) == 0) {               // press
						top->mem_keys = k.mem; top->mem_ext = k.ext;
						ps2_send(k.press);
						kstep++;
						keyphase_t = now + CLKU * 2000;  // settle after the bytes
					} else {                              // check, release
						uint64_t want = 0;
						for (int d : k.want) want |= 1ull << d;
						uint64_t got = R->ks3_board__DOT__keys;
						if (got != want) FAIL("key case '%s': matrix %014llx want %014llx", k.name, (unsigned long long)got, (unsigned long long)want);
						else printf("keys: %-42s ok\n", k.name);
						top->mem_keys = 0; top->mem_ext = 0;
						ps2_send(k.release);
						kstep++;
						keyphase_t = now + CLKU * 2000;
					}
				} else if (ci == (int)kc.size()) {
					// all released?
					if (R->ks3_board__DOT__keys != 0) FAIL("keys stuck after release: %014llx", (unsigned long long)R->ks3_board__DOT__keys);
					// joysticks: left connector up+right+B, right connector down+left
					top->joy_l = (1 << 3) | (1 << 0) | (1 << 4);
					top->joy_r = (1 << 2) | (1 << 1);
					kstep += 2; keyphase_t = now + CLKU * 100;
				} else if (ci == (int)kc.size() + 1) {
					unsigned long long ax = R->ks3_board__DOT__joy_axis;
					unsigned long long want = (65535ull << 48) | (0ull << 32) | (0ull << 16) | 65535ull;
					if (ax != want) FAIL("joy_axis %016llx want %016llx", ax, want);
					else printf("joystick: axes ok\n");
					if (R->ks3_board__DOT__joy_fire != 1) FAIL("joy_fire %d want 1", R->ks3_board__DOT__joy_fire);
					top->joy_l = 0; top->joy_r = 0;
					// F7: scanline weight +1
					ps2_send({0x83}); ps2_send({0xf0, 0x83});
					kstep += 2; keyphase_t = now + CLKU * 2000;
				} else if (ci == (int)kc.size() + 2) {
					if (R->ks3_board__DOT__scan_w != ((cfg_scan + 1) & 3)) FAIL("F7 scanlines %d", R->ks3_board__DOT__scan_w);
					else printf("keys: F7 scanline weight ok\n");
					int r0 = resets_seen;
					(void)r0;
					ps2_send({0x0c}); ps2_send({0xf0, 0x0c});   // F4: Dragon reset
					kstep += 2; keyphase_t = now + CLKU * 4000;
				} else if (ci == (int)kc.size() + 3) {
					if (resets_seen < 1) FAIL("F4 did not reset the core");
					else printf("keys: F4 Dragon reset ok\n");
					if (top->reboot) FAIL("reboot asserted early");
					ps2_send({0x05}); ps2_send({0xf0, 0x05});   // F1: reboot to Next
					kstep += 2; keyphase_t = now + CLKU * 30000;   // the helper answers (REBOOT)
				} else if (ci == (int)kc.size() + 4) {
					if (!top->reboot) FAIL("F1 did not request reboot");
					else printf("keys: F1 reboot request ok\n");
					break;
				}
			}

			// ---- MIC = DAC bit 5 (registered)
			{
				static int pdac = -1;
				if (pdac >= 0 && top->mic != (pdac >> 5)) FAIL("mic %d, DAC was %d", top->mic, pdac);
				pdac = R->ks3_board__DOT__dac;
			}
			// ---- tape: EAR conditioning
			if (tapetest && load_done_seen) {
				static uint64_t t0 = 0; static int ph = 0, checks = 0;
				if (!t0) t0 = sys_clks;
				uint64_t t = sys_clks - t0;
				const uint64_t HALF = 11850, MS = 28438;            // 1200 Hz half period, 1 ms
				int cas = R->ks3_board__DOT__cas_in;
				if (ph == 0) {                                       // idle pin high 2 ms: relaxed
					top->ear = 1;
					if (t == 2 * MS) { if (cas != 1) FAIL("tape: idle cas_in %d", cas); checks++; ph = 1; t0 = sys_clks; }
				} else if (ph == 1) {                                // 20 half cycles, starting low
					int k = t / HALF;
					top->ear = k & 1;
					if (t % HALF == 64 && k > 0) { if (cas != !(k & 1)) FAIL("tape: half cycle %d cas_in %d", k, cas); checks++; }
					if (k == 20) { ph = 2; t0 = sys_clks; }
				} else if (ph == 2) {                                // pin low (k=20 even), 8-clk high glitch
					top->ear = (t >= 1000 && t < 1008);
					if (t > 1000 && t < 1200 && cas != 1) FAIL("tape: glitch reached cas_in");
					if (t == 1200) { checks++; ph = 3; t0 = sys_clks; }
				} else if (ph == 3) {                                // held low 2 ms: relaxes to cas_in 1
					top->ear = 0;
					if (t == 20) { if (cas != 1) FAIL("tape: low pin cas_in %d", cas); }
					if (t == MS / 2) { if (cas != 1) FAIL("tape: cas_in %d", cas); }
					if (t == 2 * MS) { if (cas != 1) FAIL("tape: relaxed cas_in %d", cas); checks++;
						top->ear = 1; ph = 4; t0 = sys_clks; }
				} else if (ph == 4) {                                // high again: cas_in 0 within 64, relax 1 after 1.2 ms
					if (t == 64) { if (cas != 0) FAIL("tape: high pin cas_in %d", cas); checks++; }
					if (t == MS / 2 && cas != 0) FAIL("tape: relaxed too early");
					if (t == MS * 13 / 10) { if (cas != 1) FAIL("tape: no relax after 1.3 ms"); checks++;
						printf("tape: %d EAR checks ok (square wave, glitch, relaxation both levels)\n", checks); goto done; }
				}
			}

			// ---- diagnostics: NMI held at power-on; (--test diag) live values, F10
			if (nmi_start && load_done_seen) {
				uint64_t mk = 0x5a5a5a5a5aull, ek = 0x3c5a, jl = 0xa53, jr = 0x5ac;
				if (dg_step == 0 && frames_seen >= 3) {
					if (!R->ks3_board__DOT__diag) FAIL("NMI held at power-on: no diagnostics screen");
					top->btn_mf_n = 1; dg_t = frames_seen + 3; dg_step = 1;   // + 3: fbslow shows an older input frame
				} else if (dg_step == 1 && frames_seen >= (long)dg_t) {
					if (diagtest) {
						top->mem_keys = mk; top->mem_ext = ek; top->joy_l = jl; top->joy_r = jr;
						ps2_send({0x1c, 0xf0, 0x1c, 0xe0, 0x75, 0x29});
						dg_t = frames_seen + 3; dg_step = 2;
					} else { diag_chk = true; dg_step = 9; }
				} else if (dg_step == 2 && frames_seen >= (long)dg_t && ps2_idle) {
					if (hvval(HV_ps2, 12) != 0x1cf01ce07529ull) FAIL("diagnostics PS/2 bytes %012llx", (unsigned long long)hvval(HV_ps2, 12));
					if (bvval(BV_mem, 40) != mk || bvval(BV_ext, 16) != ek) FAIL("diagnostics membrane bits");
					if (bvval(BV_joy_l, 12) != jl || bvval(BV_joy_r, 12) != jr) FAIL("diagnostics joystick bits");
					if (bvval(BV_b_nmi, 1) || bvval(BV_b_reset, 1) || bvval(BV_b_drive, 1)) FAIL("diagnostics button bits");
					if (!fails) printf("diag: live values ok (PS/2 bytes, membrane, extended keys, joysticks, buttons)\n");
					diag_chk = true; dg_t = frames_seen + 3; dg_step = 3;
				} else if (dg_step == 3 && frames_seen >= (long)dg_t) {
					diag_chk = false;
					ps2_send({0x09, 0xf0, 0x09});        // F10: leave
					dg_t = frames_seen + 1; dg_step = 4;
				} else if (dg_step == 4 && frames_seen >= (long)dg_t && ps2_idle) {
					if (R->ks3_board__DOT__diag) FAIL("F10 did not leave the diagnostics screen");
					else printf("diag: F10 leaves the screen ok\n");
					goto done;
				}
			}

			// ---- button test (DB_PERIOD shortened by the Makefile)
			if (btntest && started_clk && now >= btn_t0) {
				switch (btn_step) {
				case 0: top->btn_reset_n = 0; btn_t0 = now + CLKU * 255 * 6; btn_step++; resets_seen = 0; break;
				case 1: top->btn_reset_n = 1; btn_t0 = now + CLKU * 255 * 6; btn_step++; break;
				case 2:
					if (resets_seen != 1) FAIL("short reset press: %d core resets", resets_seen);
					else printf("buttons: short reset press = Dragon reset ok\n");
					if (top->reboot) FAIL("short press rebooted");
					top->btn_reset_n = 0; btn_t0 = now + CLKU * (255 * 20 + 600000); btn_step++; break;   // the helper answers REBOOT once it has booted
				case 3:
					if (!top->reboot) FAIL("long reset press did not request reboot");
					else printf("buttons: long reset press = reboot ok\n");
					goto done;
				}
			}
		} else {
			npix += ph;
			top->clk_pix = !top->clk_pix;
			top->eval();
			if (!top->clk_pix) continue;
			pix_clks++;
			// ---- clk_pix checks on the HDMI stream
			int hs = top->hd_hs_n, vs = top->hd_vs_n, de = top->hd_de, lk = top->vid_locked;
			if (lk && !prev_lock) lock_events++;
			if (!lk && prev_lock) {
				// a core cold reset after start-up (cartridge change, power cycle) re-phases the
				// Dragon's video, so the lock is taken again once per reset; anything else fails
				if (relock_ok > 0) { relock_ok--; o_valid = false; printf("video: relock after a core cold reset (expected)\n"); }
				else { relocks++; FAIL("genlock lost at pix clk %llu", (unsigned long long)pix_clks); }
			}
			prev_lock = lk;
			o_lpx++;
			if (!hs) o_hs_w++;
			if (prev_hs && !hs) {                       // line start (hsync fall)
				if (o_valid && o_lpx != HTOT) FAIL("line %d of frame %ld: %d px", o_lines, out_frame, o_lpx);
				o_lpx = 0;
				o_lines++;
				if (!vs) o_vs_lines++;
			}
			if (!prev_hs && hs) {
				if (o_valid && o_hs_w != HSW) FAIL("hsync width %d", o_hs_w);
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
			if (!prev_vs && vs && o_valid && o_vs_lines != VSL) FAIL("vsync %d lines", o_vs_lines);
			if (de) {
				if (!prev_de) { o_col = 0; if (shown_in < 0) shown_in = in_frame; }
				if (o_row < ACT && o_col < 720) {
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
					if (v_valid && v_line_px != 2 * HTOT && v_line_px != 2 * HTOT - 32 && v_line_px != 160 && v_line_px != 2 * HTOT - 128)
						FAIL("15k: csync fall-to-fall %d px", v_line_px);
					v_line_px = 0;
				}
				if (!prev_csync && cs) {
					if (v_valid && v_hs_px != 128 && v_hs_px != 32 && v_hs_px != 2 * HTOT - 128 && v_hs_px != 2 * HTOT - 160)
						FAIL("15k: csync low %d px", v_hs_px);
					v_hs_px = 0;
				}
				prev_csync = cs;
				if (vde) {
					if (v_col == 0 && v_row == 0) v_shown = in_frame;
					if (v_row < ACT / 2 && v_col < 1440) {
						v_rgb[(v_row * 1440 + v_col) * 3 + 0] = top->vga_r;
						v_rgb[(v_row * 1440 + v_col) * 3 + 1] = top->vga_g;
						v_rgb[(v_row * 1440 + v_col) * 3 + 2] = top->vga_b;
					}
					v_col++;
				} else if (v_col) {
					if (v_valid && v_col != 1440) FAIL("15k: active width %d", v_col);
					v_col = 0;
					if (++v_row == ACT / 2) {
						if (v_valid && v_shown >= 0) {
							const std::vector<uint8_t> &f = in_fr[v_shown & 7];
							long bad = 0;
							for (int y = 0; y < ACT / 2; y++)
								for (int x = 0; x < 1440; x++)
									for (int k = 0; k < 3; k++)
										if (v_rgb[(y * 1440 + x) * 3 + k] != PAL[exp_idx(&f[(VST + y) * 912], 150 + x / 2)][k]) bad++;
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
	if (ffdc) fclose(ffdc);
	if (fbus) fclose(fbus);
	if (ftape) fclose(ftape);
	printf("clock: %d machine clock switches\n", clk_switches);
	printf("clk_sys %llu, clk_pix %llu (ratio %.6f, want %.6f)\n", (unsigned long long)sys_clks,
	       (unsigned long long)pix_clks, (double)pix_clks / sys_clks, (double)sh / ph);
	if (!keytest && !btntest && !diagtest && !tapetest) {
		printf("video: %ld input frames, %ld output frames checked, lock acquired %d time(s), lost %d\n",
		       frames_seen, frames_checked, lock_events, relocks);
		if (resets_seen && !fb) printf("video: %d core warm reset clks (Dragon resets), every write-side frame %d x 912 ticks\n", resets_seen, FLINES);
		if (lock_events < 1 || lock_events > 1 + cold_resets + dbg_early + snap_loads) FAIL("lock acquired %d times (%d later cold resets)", lock_events, cold_resets);
		if (frames_checked + frames_skipped < (fb ? frames / 2 : frames - 2 - 12 * snap_loads))   // (snap2: ~8 frames a load relock)
			FAIL("only %ld frames checked", frames_checked);
		if (frames_skipped) printf("video: %ld output frames after core cold resets not compared\n", frames_skipped);
	}
	if (fb) printf("frame buffer: %ld output frames, each one whole input frame in order; %ld repeated, %ld input frames dropped\n",
	               frames_checked, fb_rep, fb_drop);
	if (fb && (fb_stopfr || fb_frz || fb_frzshow))
		printf("frame buffer: core stopped: %ld frames of the OSD stream, %ld repeats of the frozen frame (%ld shown by OSD [1])\n",
		       fb_stopfr, fb_frz, fb_frzshow);
	if ((want == "rep" && !fb_rep) || (want == "drop" && !fb_drop)) FAIL("frame buffer: no %s seen", want.c_str());
	// (after a stop the output's phase against the machine is arbitrary, so the nominal ratio can sit
	// at the coincidence where repeat/drop pairs come: allowed then; the joined frame is checked in SRAM)
	if (fb && want.empty() && (fb_rep || fb_drop) && !fb_joined) FAIL("frame buffer: unexpected repeat/drop at the nominal clock ratio");
	if (fb && fb_resumed && m_frame > 0) FAIL("frame buffer: no frame completed after the last stop");
	if (nmi_start) {
		printf("diag: %ld frames equal the template render, %ld tone edges at 500/1000 Hz\n", diag_checked, tone_edges);
		if (!diag_checked) FAIL("no diagnostics frame checked");
		if (tone_edges < 4) FAIL("no test tone");
		if (diagtest && dg_step != 4) FAIL("diagnostics sequence stopped at step %d", dg_step);
	}
	if (core_media) printf("media: %ld requests from the core, each equal to the SRAM model\n", core_media);
	if (cart_loads) printf("cartridge: %ld run-time loads (%ld bytes) equal to their source\n", cart_loads, cart_bytes);
	if (rom_loads) printf("rom: %ld run-time ROM loads (helper) equal to the ROM page\n", rom_loads);
	if (!expect.empty()) {
		std::string sc;
		for (char ch : expect) sc += (char)(ch == ' ' ? 0x60 : (ch & 0x3f) | 0x40);  // VDG screen codes
		const uint8_t *ram = &R->ks3_board__DOT__core__DOT__ram[0];
		bool found = std::search(ram, ram + 65536, sc.begin(), sc.end()) != ram + 65536;
		printf("screen text \"%s\" %s in RAM\n", expect.c_str(), found ? "found" : "NOT found");
		if (!found) FAIL("expected text not on the screen");
	}
	if (media_n) {
		long bad = 0;
		for (size_t w = 0; w < sram.size(); w++) {
			if (w >= 0x60000 && w < 0x90000) continue;    // frame buffer pages 48..71
			if (w >= 0x038100 / 2 && w < 0x03C000 / 2) continue;   // helper buffers in page 14 (romsimp: the settings text at start-up; tapefast: the media slots from 0x038100)
			size_t m = w - MPAGE * 8192;
			uint16_t e = w >= MPAGE * 8192 && m < img.size() / 2 ? (uint16_t)(img[2 * m] | img[2 * m + 1] << 8) : sram0[w];
			if (sram[w] != e) bad++;
		}
		printf("media: %ld accesses (%ld writes), max latency %llu clks; SRAM image %s\n", m_done, m_nw,
		       (unsigned long long)m_maxlat, bad ? "DIFFERS" : "equal to the model");
		if (m_done != media_n) FAIL("media: only %ld of %ld accesses", m_done, media_n);
		if (bad) FAIL("media: %ld SRAM words differ", bad);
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
	if (script_fn) {
		printf("helper: %zu of %zu script lines done, %ld OSD frames render-checked\n", sp, scr.size(), osd_frames_checked);
		if (sp != scr.size() || !s_end) FAIL("script did not finish");
		if (osd_frame_req) FAIL("%d OSD frame checks not done", osd_frame_req);
	}
	for (int i = 0; i < 2; i++)
		if (sdc[i].present) {
			printf("sd%d: %ld block reads, %ld block writes%s\n", i, sdc[i].reads, sdc[i].writes, sdc[i].writes ? " (image saved)" : "");
			if (sdc[i].bad_crc) FAIL("sd%d: %ld commands with a bad CRC7", i, sdc[i].bad_crc);
			sdc[i].save();
		}
	// ROM port (M5h): every ROM/cartridge read answered before its cycle's e_fall
	printf("rom port: latency <= %d clks from cycle start, %u late%s\n", (int)R->ks3_board__DOT__core__DOT__xm_lmax,
	       R->ks3_board__DOT__core__DOT__xm_late, standalone ? " (standalone: BRAM)" : "");
	if (R->ks3_board__DOT__core__DOT__xm_late) FAIL("rom port: %u reads late", R->ks3_board__DOT__core__DOT__xm_late);
	if (fb) printf("fb: writer FIFO high-water mark %d of 32\n", ff_max);
	printf("sam: R1 R0 = %d%d at the end\n", R->ks3_board__DOT__core__DOT__sam__DOT__cr_q >> 12 & 1, R->ks3_board__DOT__core__DOT__sam__DOT__cr_q >> 11 & 1);
	{	// helper stack high-water mark (M5h): fw/crt0.S paints bss end .. top with "STCK"
		// helper.v bank[0..9] (HELPER_KB 40: ten 1K-word banks, pkg2)
#define HB(n) &R->ks3_board__DOT__hlp__DOT__bank__BRA__##n##__KET____DOT__m[0]
		const uint32_t *hb[] = {HB(0), HB(1), HB(2), HB(3), HB(4), HB(5), HB(6), HB(7), HB(8), HB(9)};
		auto hm = [&](size_t w) { return hb[w >> 10][w & 1023]; };
		size_t nw = sizeof(hb) / sizeof(hb[0]) * 1024, p = 0, k = 0, h;
		for (; p < nw && k < 16; p++) k = hm(p) == 0x4b435453 ? k + 1 : 0;
		if (k == 16) {
			p -= 16;
			for (h = p; h < nw && hm(h) == 0x4b435453; h++) ;
			printf("helper: stack high-water %zu of %zu bytes\n", (nw - h) * 4, (nw - p) * 4);
		}
	}
	if (xd_drop >= 0) {
		printf("xadc: %d DEN (first at clk %llu), %d answered\n", xd_den, (unsigned long long)xd_first, xd_ans);
		if (xd_drop) FAIL("xadc: %d DEN still to drop", xd_drop);
	}
	if (bk_on) {
		printf("becker: %ld bytes from the board, %lu DriveWire commands, %lu sector reads, %lu writes\n", bk_bytes, dw.ncmd, dw.nread, dw.nwrite);
		if (dw.log) fprintf(dw.log, "# %lu commands, %lu sector reads, %lu writes\n", dw.ncmd, dw.nread, dw.nwrite), fclose(dw.log);
		if (becker_out && !dw.save(0, becker_out)) FAIL("can't write %s", becker_out);
	}
	printf(fails ? "RESULT: FAIL (%d)\n" : "RESULT: PASS\n", fails);
	delete top;
	return fails ? 1 : 0;
}
