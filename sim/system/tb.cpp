// D32Next system testbench: rtl/dragon_core.v booting the Dragon 32 ROM.
// Emits the xroar-ref formats (tools/xroar-ref/README.md) so the run can be
// compared with tools/tracediff against an XRoar golden.
//
//   tb --rom roms/d32.rom --frames 70 --out DIR [--keys 'F:TEXT;...']
//      [--hold N] [--gap N] [--events] [--no-bus] [--no-frames]
//      [--irq SPEC] [--firq SPEC] [--nmi SPEC] [--halt SPEC]
//      [--cart FILE [--cart-autorun]] [--warm-reset T[,T...]] [--keydown SPEC]
//      [--dos ROM [--disk[N] IMAGE [--disk[N]-out FILE] [--wp N] [--dsk-seed N]]]
//      [--tape FILE [--tape-size] [--tape-cue] [--tape-fill B] [--tape-seed N]]
//      [--pause N[,SEED]] [--base0] [--rec FILE [--rec-in FILE]]
//      [--machine dragon32|dragon64 [--altbas FILE]|coco|cocous|coco2b|coco2bus]
//
// --machine coco* (D32Next M7): Tandy CoCo 1/2; the model must be built with
// dragon_core COCO = 1 (COCO_PAL, VDG_T1 to match; sim/system Makefile
// build/<machine>/), --rom is Extended Colour BASIC + Colour BASIC (16K, as
// XRoar's two 8K slots at $8000/$A000).  Keys stay Dragon DSCAN codes (the
// core wires them to the CoCo matrix).
// --machine dragon64 (D32Next M6; as xroar-ref run.sh --machine): d64 = 1,
// --rom is the IC17 "32K BASIC" (ROM 0), --altbas the IC18 "64K BASIC"
// (ROM 1, default roms/d64_2.rom next to --rom), loaded at ROM 16384.
// ROMs (D32Next M5h, dragon_core XROM = 1): BASIC at page 12 (D64 ROM 1:
// page 15), the cartridge (or DOS, mirrored to 16 KiB) at page 47 of a
// second SRAM model behind the xm_* port, which acks each request after a
// random 1..5 clks (5 = the latest that ce = 1 allows for an 8-tick cycle);
// any request still open at its cycle's e_fall fails the run.  The ROM
// load port writes are kept (ignored by the core) so the reset is as long.
// Media (D32Next M5b): a 4 MiB SRAM model behind dragon_core's med_* port
// that acks each request after a random 1..63 clks (seed --dsk-seed, or
// --tape-seed with a tape); the images are placed in it and the descriptors
// written through the mr_* register port during the reset (drive d at
// 0xC0000*d + 0x101*(d != 0), tape at 0x300055; --base0: drive 0 and tape at
// 0, as the KS3 firmware userfile path, then exclusive).  At the end the
// dirty bitmap is read back through mr_* and checked against the SRAM blocks
// the core wrote, then cleared (W1C) and checked empty.
// --dos: DragonDOS cartridge (XRoar -cart-type dragondos -cart-rom ROM): the
// ROM goes through the cart port (mirrored like --cart) and cart_dos = 1.
// --disk / --disk0..3: image in drive N (XRoar -load-fdN), SIZE = file size;
// --diskN-out: that image after the run (what XRoar writes back to the
// file).  --wp N: CTRL write protect for drive N.
// --tape: CAS image, tape present; bytes beyond the image (to 192 KiB) read
// as --tape-fill (default 0).  SIZE = 0 (unknown, as the Next firmware)
// unless --tape-size.  --tape-cue (M5g): mounted as the helper firmware does
// (fw/media.c): SIZE = file size, the CUE table (fw/caswr.c cw_table) after
// the image, 4-aligned, CUE register set if the file has CUE data.  With --events, the tape motor and level are logged as
// XRoar's patch 0006 does ("MOTOR l", "TAPE l"), at XRoar's tick: a motor
// change and a level change made by a motor-on are logged one tick before
// they show.
// --rec FILE (D32Next M5f): tape recording armed from the reset (XRoar
// -tape-write FILE, opened after the start-up reset): the recorder's ring is
// at 0x380040 (4 KiB, so it wraps), drained every 4096 clks through mr_*
// (RWP, RRP) into fw/caswr.c, the helper firmware's CAS writer; at the end
// the recording is disarmed (XRoar's tape_close_writing at exit), drained,
// and the file image written to FILE.  --rec-in: FILE's initial contents (an
// existing file, appended to as XRoar does), else a new file.
// --pause N[,SEED]: N pauses (pause = 1 for 1..20000 clks) before random
// ticks of the run; ticks don't advance while paused, so every output must
// equal an unpaused run (the tb checks that no cycle ends while paused).
//
// --keydown (or XREF_KEYDOWN): "F-G:SCAN[,SCAN][;...]" matrix keys (row*8+col)
// held together from the FS rise starting frame F to the one starting G
// (xroar-ref patch 0004).
//
// --warm-reset: reset_warm is driven in the clk of tick T, which must be a
// CPU cycle end (the tick of the "RESET soft" event of an xroar-ref run with
// --soft-reset: XRoar resets after the cycle ending at T).
//
// --cart: ROM cartridge image loaded through the cart load port (XRoar
// -cart-type rom -cart-rom FILE; an image of 8 KiB or less is mirrored as
// XRoar's rombank does); --cart-autorun = XRoar -cart-autorun.
//
// --irq/--firq/--nmi/--halt (or XREF_IRQ/...): scripted CPU lines, "A-B[,A-B]"
// tick intervals [A,B) in which the line is asserted (tools/xroar-ref patch
// 0003 semantics: the level at each cycle-end tick is what the CPU sees).
//
// XREF_KEYS / XREF_KEY_HOLD / XREF_KEY_GAP are read from the environment when
// the options are not given.  Ticks are crystal ticks from reset (tick 0 is
// the first ce clk after reset), as in XRoar's traces.
#include "Vdragon_core.h"
#include "Vdragon_core___024root.h"
#include "verilated.h"
#include "../../fw/caswr.h"
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <algorithm>
#include <vector>

static void die(const char *m, const char *a = "") { fprintf(stderr, "tb: %s%s\n", m, a); exit(1); }

// ---- scripted keys (same semantics as the xroar-ref XREF_KEYS patch) ----
// Dragon scan code = row*8 + col (XRoar dkbd.h DSCAN_*).
enum { K_0 = 0x00, K_1 = 0x01, K_COLON = 0x0a, K_COMMA = 0x0c, K_AT = 0x10, K_A = 0x11,
       K_UP = 0x2b, K_DOWN = 0x2c, K_LEFT = 0x2d, K_RIGHT = 0x2e, K_SPACE = 0x2f,
       K_ENTER = 0x30, K_CLEAR = 0x31, K_BREAK = 0x32, K_SHIFT = 0x37, K_NONE = 0x3f };
enum { M_SHIFT = 1, M_CLEAR = 2 };
enum { U_BREAK = 0x100 };   // stands in for DKBD_U_BREAK
struct Chord { int key, mod; };

static Chord chord(unsigned c) {   // dkbd_map_init(), Dragon layout + dragon_chord_mappings
	if (c >= '1' && c <= ';') return { K_1 + (int)(c - '1'), 0 };
	if (c >= '!' && c <= '+') return { K_1 + (int)(c - '!'), M_SHIFT };
	if (c >= ',' && c <= '/') return { K_COMMA + (int)(c - ','), 0 };
	if (c >= '<' && c <= '?') return { K_COMMA + (int)(c - '<'), M_SHIFT };
	if (c >= 'a' && c <= 'z') return { K_A + (int)(c - 'a'), 0 };
	if (c >= 'A' && c <= 'Z') return { K_A + (int)(c - 'A'), M_SHIFT };
	switch (c) {
	case '0': return { K_0, 0 };
	case ' ': return { K_SPACE, 0 };
	case U_BREAK: return { K_BREAK, 0 };
	case 0x08: case 0x7f: return { K_LEFT, 0 };
	case 0x09: case 0x19: return { K_RIGHT, 0 };
	case 0x0a: case 0x0d: return { K_ENTER, 0 };
	case 0x0c: return { K_CLEAR, 0 };
	case '^': return { K_UP, 0 };
	case '_': return { K_UP, M_SHIFT };
	case '@': return { K_AT, 0 };
	case '\\': return { K_NONE, M_SHIFT | M_CLEAR };
	case '[': return { K_DOWN, M_SHIFT };
	case ']': return { K_RIGHT, M_SHIFT };
	case '~': return { K_AT, M_SHIFT };
	}
	return { K_NONE, 0 };
}

struct KeyEv { unsigned frame; bool press; unsigned code; };

// Scripted line: sorted tick intervals [a,b); level() is called with
// non-decreasing t.
struct Stim {
	std::vector<std::pair<uint64_t, uint64_t>> iv;
	size_t i = 0;
	void parse(const char *p, const char *name) {
		while (p && *p) {
			char *end;
			uint64_t a = strtoull(p, &end, 0);
			if (*end != '-') die("expected A-B in ", name);
			uint64_t b = strtoull(end + 1, &end, 0);
			iv.push_back({ a, b });
			p = *end == ',' ? end + 1 : end;
		}
	}
	bool level(uint64_t t) {
		while (i < iv.size() && t >= iv[i].second) i++;
		return i < iv.size() && t >= iv[i].first;
	}
};

enum { RAW = 0x10000 };
static void parse_keydown(std::vector<KeyEv> &v, const char *p) {
	while (p && *p) {
		char *end;
		unsigned f = strtoul(p, &end, 0), g;
		if (*end != '-') die("keydown: expected F-G:SCAN at ", p);
		g = strtoul(end + 1, &end, 0);
		if (*end != ':') die("keydown: expected F-G:SCAN at ", p);
		p = end;
		do {
			unsigned c = strtoul(p + 1, &end, 0);
			if (end == p + 1 || c > 63) die("keydown: bad scan code at ", p);
			v.push_back({ f, true, c | RAW });
			v.push_back({ g, false, c | RAW });
			p = end;
		} while (*p == ',');
		if (*p == ';') p++;
		else if (*p) die("keydown: junk at ", p);
	}
}

static std::vector<KeyEv> parse_keys(const char *spec, unsigned hold, unsigned gap) {
	std::vector<KeyEv> v;
	const char *p = spec;
	while (p && *p) {
		char *end;
		unsigned frame = strtoul(p, &end, 0);
		if (*end != ':') die("keys: expected FRAME:TEXT at ", p);
		p = end + 1;
		while (*p && *p != ';') {
			unsigned c = (unsigned char)*p++;
			if (c == '\\' && *p) {
				switch (*p++) {
				case 'n': case 'r': c = 0x0d; break;
				case 'e': c = U_BREAK; break;
				case 'c': c = 0x0c; break;
				case ';': c = ';'; break;
				default: c = '\\'; p--; break;
				}
			} else if (c >= 'A' && c <= 'Z') {
				c += 'a' - 'A';
			}
			v.push_back({ frame, true, c });
			v.push_back({ frame + hold, false, c });
			frame += hold + gap;
		}
		if (*p == ';') p++;
	}
	return v;
}

static uint8_t kcol[8] = { 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };   // keyboard_column[]
static void kpress(int k, bool down) {
	if (k == K_NONE) return;
	if (down) kcol[k & 7] &= ~(1 << (k >> 3)); else kcol[k & 7] |= 1 << (k >> 3);
}
static uint64_t kmatrix() {
	uint64_t m = 0;
	for (int r = 0; r < 7; r++)
		for (int c = 0; c < 8; c++)
			if (!(kcol[c] & (1 << r))) m |= 1ull << (r * 8 + c);
	return m;
}

int main(int argc, char **argv) {
	const char *rom_fn = "../../roms/d32.rom", *out = "out", *keys = getenv("XREF_KEYS"), *alt_fn = nullptr;
	bool d64 = false;
	const char *cart_fn = nullptr, *keydown = getenv("XREF_KEYDOWN");
	const char *disk_fn[4] = {}, *disk_out[4] = {};
	unsigned wp = 0, npause = 0, pause_seed = 1;
	bool base0 = false;
	bool dos = false;
	unsigned dsk_seed = 1;
	bool cart_autorun = false;
	const char *tape_fn = nullptr, *rec_fn = nullptr, *rec_in = nullptr;
	bool tape_size = false, tape_cue = false;
	unsigned tape_fill = 0, tape_seed = 1;
	std::vector<uint64_t> warm;
	const char *v;
	unsigned frames = 70;
	unsigned hold = (v = getenv("XREF_KEY_HOLD")) && *v ? atoi(v) : 3;
	unsigned gap = (v = getenv("XREF_KEY_GAP")) && *v ? atoi(v) : 3;
	bool want_events = false, want_bus = true, want_frames = true;
	const char *stim_spec[4] = { getenv("XREF_IRQ"), getenv("XREF_FIRQ"), getenv("XREF_NMI"), getenv("XREF_HALT") };
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		auto next = [&]() { if (i + 1 >= argc) die("missing value for ", argv[i]); return argv[++i]; };
		if (a == "--rom") rom_fn = next();
		else if (a == "--machine") {   // CoCo (M7): the model must be built with COCO = 1 (Makefile), --rom = extbas + bas (16K)
			std::string m = next(); d64 = m == "dragon64";
			if (!d64 && m != "dragon32" && m != "coco" && m != "cocous" && m != "coco2b" && m != "coco2bus") die("unknown machine ", m.c_str());
		}
		else if (a == "--altbas") alt_fn = next();
		else if (a == "--frames") frames = atoi(next());
		else if (a == "--out") out = next();
		else if (a == "--keys") keys = next();
		else if (a == "--hold") hold = atoi(next());
		else if (a == "--gap") gap = atoi(next());
		else if (a == "--events") want_events = true;
		else if (a == "--no-bus") want_bus = false;
		else if (a == "--no-frames") want_frames = false;
		else if (a == "--irq") stim_spec[0] = next();
		else if (a == "--firq") stim_spec[1] = next();
		else if (a == "--nmi") stim_spec[2] = next();
		else if (a == "--halt") stim_spec[3] = next();
		else if (a == "--cart") cart_fn = next();
		else if (a == "--cart-autorun") cart_autorun = true;
		else if (a == "--dos") { cart_fn = next(); dos = true; }
		else if (a == "--disk" || a == "--disk-out") (a == "--disk" ? disk_fn : disk_out)[0] = next();
		else if (a.size() >= 7 && a.compare(0, 6, "--disk") == 0 && a[6] >= '0' && a[6] <= '3' &&
		         (a.size() == 7 || a.substr(7) == "-out"))
			(a.size() == 7 ? disk_fn : disk_out)[a[6] - '0'] = next();
		else if (a == "--wp") wp |= 1u << atoi(next());
		else if (a == "--base0") base0 = true;
		else if (a == "--pause") {
			const char *q = next();
			npause = strtoul(q, nullptr, 0);
			if (strchr(q, ',')) pause_seed = strtoul(strchr(q, ',') + 1, nullptr, 0);
		}
		else if (a == "--dsk-seed") dsk_seed = atoi(next());
		else if (a == "--keydown") keydown = next();
		else if (a == "--tape") tape_fn = next();
		else if (a == "--rec") rec_fn = next();
		else if (a == "--rec-in") rec_in = next();
		else if (a == "--tape-size") tape_size = true;
		else if (a == "--tape-cue") tape_cue = tape_size = true;
		else if (a == "--tape-fill") tape_fill = strtoul(next(), nullptr, 0);
		else if (a == "--tape-seed") tape_seed = strtoul(next(), nullptr, 0);
		else if (a == "--warm-reset") {
			for (const char *p = next(); *p; ) {
				char *end;
				warm.push_back(strtoull(p, &end, 0));
				p = *end == ',' ? end + 1 : end;
			}
		}
		else if (a[0] == '+') ;   // verilator plusargs
		else die("unknown option ", argv[i]);
	}
	std::vector<KeyEv> kev = parse_keys(keys, hold, gap);
	parse_keydown(kev, keydown);
	Stim stim[4];
	bool any_stim = false;
	for (int k = 0; k < 4; k++) {
		stim[k].parse(stim_spec[k], "stimulus");
		any_stim |= !stim[k].iv.empty();
	}

	std::vector<uint8_t> rom(d64 ? 32768 : 16384, 0xff);
	std::string alt = alt_fn ? alt_fn : std::string(rom_fn).substr(0, std::string(rom_fn).rfind('/') + 1) + "d64_2.rom";
	FILE *f;
	for (int k = 0; k < 1 + d64; k++) {
		const char *fn = k ? alt.c_str() : rom_fn;
		if (!(f = fopen(fn, "rb"))) die("can't open ROM ", fn);
		if (fread(&rom[16384 * k], 1, 16384, f) != 16384) die("short ROM ", fn);
		fclose(f);
	}
	std::vector<uint8_t> cart(16384, 0xff);
	if (cart_fn) {
		if (!(f = fopen(cart_fn, "rb"))) die("can't open cartridge ", cart_fn);
		size_t n = fread(cart.data(), 1, cart.size(), f);
		fclose(f);
		size_t sz = 1;
		while (sz < n) sz <<= 1;          // rombank: slot size rounded up to 2^n, mirrored
		for (size_t i = sz; i < cart.size(); i++) cart[i] = cart[i % sz];
	}

	// media: 4 MiB SRAM, images at their bases (see the header); a drive's
	// image may grow (format) to DRV_MAX bytes (wd2797.v)
	const uint32_t DRV_MAX = 753664, REC_BASE = 0x380040, REC_SIZE = 0x1000;
	std::vector<uint8_t> sram(1 << 22, 0);
	std::vector<uint8_t> written(1 << 14, 0);          // 256-byte blocks the core wrote
	uint32_t base[5], size[5] = {};
	for (int d = 0; d < 4; d++) base[d] = base0 ? 0 : 0xc0000 * d + (d ? 0x101 : 0);
	base[4] = base0 ? 0 : 0x300055;
	for (int d = 0; d < 4; d++) {
		if (!disk_fn[d]) continue;
		if (!(f = fopen(disk_fn[d], "rb"))) die("can't open disk image ", disk_fn[d]);
		size[d] = fread(&sram[base[d]], 1, 0xc0000 - 0x101, f);
		if (fgetc(f) != EOF) die("disk image too big: ", disk_fn[d]);
		fclose(f);
	}
	size_t tape_len = 0;
	if (tape_fn) {
		std::fill(&sram[base[4]], &sram[base[4] + (3 << 16)], (uint8_t)tape_fill);   // 192 KiB
		if (!(f = fopen(tape_fn, "rb"))) die("can't open tape ", tape_fn);
		tape_len = fread(&sram[base[4]], 1, 3 << 16, f);
		fclose(f);
		size[4] = tape_size ? tape_len : 0;
	}
	uint32_t cue_off = 0;
	if (tape_cue) {
		uint32_t t = (tape_len + 3) & ~3u;
		int c = cw_table(&sram[base[4]], tape_len, &sram[base[4] + t], 0x380000 - base[4] - t);   // (below the ring)
		if (c < 0) die("CUE table too large", "");
		if (c > 0) cue_off = t;
		fprintf(stderr, "tape: %s (%d table bytes)\n", c ? "CUE data" : "no CUE data", c);
	}
	if (base0 && disk_fn[0] && tape_fn) die("--base0: --disk and --tape are exclusive", "");
	srand(tape_fn ? tape_seed : dsk_seed);

	std::string o = out;
	FILE *fbus = want_bus ? fopen((o + "/bus.txt").c_str(), "w") : nullptr;
	FILE *ffr = want_frames ? fopen((o + "/frames.bin").c_str(), "wb") : nullptr;
	FILE *fev = want_events ? fopen((o + "/events.txt").c_str(), "w") : nullptr;
	if ((want_bus && !fbus) || (want_frames && !ffr) || (want_events && !fev)) die("can't write to ", out);
	static char bbuf[1 << 20];
	if (fbus) setvbuf(fbus, bbuf, _IOFBF, sizeof(bbuf));

	Verilated::commandArgs(argc, argv);
	Vdragon_core *top = new Vdragon_core;
	top->ce = 1;
	top->keys = 0;
	top->joy_axis = 0x7fff7fff7fff7fffull;   // XRoar: no joystick = 32767
	top->joy_fire = 0;
	top->cas_in = 1;                          // XRoar: no tape = level 0.5
	top->reset_warm = 0;
	size_t warm_i = 0;
	top->cart_present = cart_fn != nullptr;
	top->cart_autorun = cart_autorun;
	top->cart_dos = dos;
	top->d64 = d64;
	top->pause = 0;
	top->med_ack = 0;
	top->med_rdata = 0;
	top->mr_req = 0;
	top->xm_rom0 = 12; top->xm_rom1 = 15; top->xm_cart = 47; top->xm_cart8k = 0;
	top->xm_ack = 0;
	std::vector<uint8_t> xs(1 << 22, 0xff);  // ROM port SRAM model
	std::copy(rom.begin(), rom.begin() + 16384, xs.begin() + 12 * 16384);
	if (d64) std::copy(rom.begin() + 16384, rom.end(), xs.begin() + 15 * 16384);
	std::copy(cart.begin(), cart.end(), xs.begin() + 47 * 16384);
	int xm_cnt = 0;
	uint32_t xm_rng = 1, xm_a = 0;
	uint64_t xm_n = 0;
	int dsk_cnt = 0;                          // clks to the ack of the request in flight
	uint32_t dsk_a = 0;
	uint64_t dsk_nreq = 0, dsk_nwr = 0;
	uint64_t clk_n = 0;
	// SRAM model: the ack for a request seen after the clk=1 eval of clk c
	// comes (before the clk=1 eval) in clk c+L, L = 1..63
	auto media_ack = [&]() {
		top->med_ack = 0;
		if (dsk_cnt > 0 && --dsk_cnt == 0) { top->med_ack = 1; top->med_rdata = sram[dsk_a]; }
	};
	auto media_req = [&]() {
		if (!top->med_req) return;
		if (dsk_cnt) die("med_req while a request is in flight");
		dsk_a = top->med_addr;
		if (top->med_we) {
			bool in = false;
			for (int d = 0; d < 4; d++) in |= disk_fn[d] && dsk_a >= base[d] && dsk_a < base[d] + DRV_MAX;
			if (rec_fn && dsk_a >= REC_BASE && dsk_a < REC_BASE + REC_SIZE) { in = true; dsk_nwr--; written[dsk_a >> 8] = 2; }
			if (!in) die("med: write outside a disk image");
			sram[dsk_a] = top->med_wdata; if (written[dsk_a >> 8] != 2) written[dsk_a >> 8] = 1; dsk_nwr++;
		}
		dsk_cnt = 1 + rand() % 63;
		dsk_nreq++;
	};
	auto xm_ack = [&]() {
		top->xm_ack = 0;
		if (xm_cnt > 0 && --xm_cnt == 0) { top->xm_ack = 1; top->xm_rdata = xs[xm_a]; }
	};
	auto xm_req = [&]() {
		if (!top->xm_req || xm_cnt) return;
		xm_a = top->xm_addr;
		xm_rng = xm_rng * 1103515245u + 12345u;
		xm_cnt = 1 + (xm_rng >> 16) % 5;
		xm_n++;
	};
	auto clock = [&]() {
		top->clk = 0; top->eval();
		media_ack(); xm_ack();
		top->clk = 1; top->eval();
		media_req(); xm_req();
		clk_n++;
	};
	// register port: one access, waiting for mr_ack
	auto mreg = [&](bool we, unsigned addr, uint32_t data) -> uint32_t {
		top->mr_req = 1; top->mr_we = we; top->mr_addr = addr; top->mr_wdata = data;
		clock();
		top->mr_req = 0;
		for (int n = 0; !top->mr_ack; n++) { if (n > 8) die("mr_ack missing"); clock(); }
		return top->mr_rdata;
	};

	// reset, writing the media descriptors and loading the ROM meanwhile
	top->reset = 1;
	unsigned present = 0;
	for (int d = 0; d < 5; d++) {
		if (d < 4 ? !disk_fn[d] : !tape_fn) continue;
		mreg(true, 0x10 + 2 * d, base[d]);
		mreg(true, 0x11 + 2 * d, size[d]);
		if (mreg(false, 0x10 + 2 * d, 0) != base[d] || mreg(false, 0x11 + 2 * d, 0) != size[d]) die("BASE/SIZE readback");
		if (d == 4 && tape_cue && (mreg(true, 0x1e, cue_off), mreg(false, 0x1e, 0) != cue_off)) die("CUE readback");
		present |= 1u << d;
	}
	// tape recording: the writer's file image and work areas, then arm
	std::vector<uint8_t> rec_img(1 << 20);
	std::vector<cw_cue> rec_cue(4096);
	std::vector<int32_t> rec_pb(800);
	uint32_t rec_rp = 0, rec_n = 0;
	if (rec_fn) {
		cw_img = rec_img.data(); cw_cap = rec_img.size(); cw_cues = rec_cue.data(); cw_maxcue = rec_cue.size();
		cw_pbuf = rec_pb.data(); cw_pcopy = rec_pb.data() + 400; cw_len = 0;
		if (rec_in) {
			if (!(f = fopen(rec_in, "rb"))) die("can't open ", rec_in);
			cw_len = fread(cw_img, 1, cw_cap, f);
			fclose(f);
		}
		cw_open(!rec_in);
		mreg(true, 0x1a, REC_BASE);
		mreg(true, 0x1b, REC_SIZE);
		mreg(true, 0x1d, 0);
		if (mreg(false, 0x1a, 0) != REC_BASE || mreg(false, 0x1b, 0) != REC_SIZE) die("recorder BASE/SIZE readback");
		present |= 0x20;
	}
	mreg(true, 0, present | wp << 8);
	if (mreg(false, 0, 0) != (present | wp << 8)) die("CTRL readback");
	for (unsigned i = 0; i < rom.size(); i++) {
		top->rom_we = 1; top->rom_addr = i; top->rom_din = rom[i];
		top->cart_we = i < 16384; top->cart_addr = i & 16383; top->cart_din = cart[i & 16383];
		clock();
	}
	top->rom_we = 0;
	top->cart_we = 0;
	clock();
	// the headers are decoded during the reset: drives inserted at tick 0
	unsigned want = dos ? present & 15 : 0, stat = 0;
	for (int n = 0; ((stat = mreg(false, 1, 0)) & 15 | stat >> 8 & 15) != want; n++)
		if (n > 20000) die("drives not decoded during the reset");
	if (stat >> 8 & 15) printf("tb: STAT %03x: image not loadable\n", stat);
	top->reset = 0;

	// random pauses (--pause): sorted (tick, clks)
	std::vector<std::pair<uint64_t, unsigned>> pauses;
	{
		uint64_t st = pause_seed * 6364136223846793005ull + 1442695040888963407ull;
		auto rnd = [&]() { st = st * 6364136223846793005ull + 1442695040888963407ull; return st >> 33; };
		for (unsigned k = 0; k < npause; k++)
			pauses.push_back({ 1 + rnd() % ((uint64_t)frames * 284544), 1 + (unsigned)(rnd() % 20000) });
		std::sort(pauses.begin(), pauses.end());
	}
	size_t pause_i = 0;
	uint64_t paused_clks = 0;

	uint64_t t = 0, ncyc = 0, nlines = 0;
	long fs_count = 0;          // FS rises since reset
	bool stop_bus = false, stopping = false;
	int prev_fs = 1, prev_hs = 1, prev_irq = 0, prev_firq = 0, prev_vmode = 0;
	int prev_motor = 0, prev_tlevel = 1;
	long frames_seen = 0;       // frame_start lines seen in the pixel stream
	std::vector<uint8_t> line(912);
	int lpos = -1;
	auto t0 = std::chrono::steady_clock::now();

	for (;;) {
		// Pauses before tick t: nothing may happen to the machine.
		for (; pause_i < pauses.size() && pauses[pause_i].first <= t; pause_i++) {
			top->pause = 1;
			for (unsigned k = 0; k < pauses[pause_i].second; k++) {
				clock();
				if (top->cyc_end) die("machine ran while paused");
			}
			paused_clks += pauses[pause_i].second;
			top->pause = 0;
		}
		// Registered outputs now describe tick t (state after its events).
		int fs = top->fs_n, hs = top->hs_n;
		if (fev && hs != prev_hs) fprintf(fev, "%llu HS %d pad=%d\n", (unsigned long long)t, hs, top->in_padding);
		if (fs != prev_fs) {
			if (fev) fprintf(fev, "%llu FS %d frame=%ld\n", (unsigned long long)t, fs, fs ? fs_count : fs_count - 1);
			if (fs) {
				fs_count++;
				if ((long)frames < fs_count) stopping = true;
				else {
					bool changed = false;
					for (auto &k : kev) {
						if (k.frame != (unsigned)(fs_count - 1)) continue;
						if (k.code & RAW) { kpress(k.code & 63, k.press); changed = true; continue; }
						Chord ch = chord(k.code);
						if (k.press) {
							if (ch.mod & M_SHIFT) kpress(K_SHIFT, true);
							if (ch.mod & M_CLEAR) kpress(K_CLEAR, true);
							kpress(ch.key, true);
						} else {
							kpress(ch.key, false);
							if (ch.mod & M_SHIFT) kpress(K_SHIFT, false);
							if (ch.mod & M_CLEAR) kpress(K_CLEAR, false);
						}
						changed = true;
					}
					top->keys = kmatrix();
					if (changed && fev) {
						fprintf(fev, "%llu KEYS", (unsigned long long)t);
						for (int c = 0; c < 8; c++) fprintf(fev, " %02x", kcol[c]);
						fprintf(fev, "\n");
					}
				}
			}
		}
		prev_fs = fs; prev_hs = hs;
		int motor = top->cas_motor, tlevel = top->rootp->dragon_core__DOT__tape__DOT__level;
		if (fev && motor != prev_motor) fprintf(fev, "%llu MOTOR %d\n", (unsigned long long)(t - 1), motor);
		if (fev && tlevel != prev_tlevel)
			fprintf(fev, "%llu TAPE %d\n", (unsigned long long)(t - (motor && !prev_motor)), tlevel);
		prev_motor = motor; prev_tlevel = tlevel;
		if (fev && top->vmode != prev_vmode) {   // PIA write at the end of tick t-1
			fprintf(fev, "%llu VMODE %02x\n", (unsigned long long)(t - 1), top->vmode | ((top->vmode & 0x10) << 3));
			prev_vmode = top->vmode;
		}

		// Pixel stream: frames start at the first line handed over after an FS rise.
		if (top->pix_valid) {
			if (top->line_start) {
				if (top->frame_start) frames_seen++;
				lpos = 0;
			}
			if (lpos >= 0 && lpos < 912) {
				line[lpos++] = top->pixel;
				if (lpos == 912) {
					if (ffr && frames_seen >= 1 && frames_seen <= (long)frames) fwrite(line.data(), 1, 912, ffr);
					nlines++;
				}
			}
		}
		if (frames_seen > (long)frames && stop_bus) break;

		// Scripted CPU lines: level at tick t (seen by the CPU at a cycle end).
		if (any_stim) {
			int l = 0;
			for (int k = 0; k < 4; k++) l |= stim[k].level(t) << k;
			top->rootp->dragon_core__DOT__tst_lines = l;
		}

		// Recorder ring drain (--rec): read RWP every 4096 clks, process the
		// records, write RRP (mr_* port; acks come 1 clk after the request)
		if (rec_fn) {
			static int st = 0;
			top->mr_req = 0;
			if (st == 1 && top->mr_ack) {
				for (uint32_t wp = top->mr_rdata; rec_rp != wp; rec_rp = rec_rp + 4 == REC_SIZE ? 0 : rec_rp + 4, rec_n++) {
					const uint8_t *b = &sram[REC_BASE + rec_rp];
					cw_rec(b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24);
				}
				top->mr_req = 1; top->mr_we = 1; top->mr_addr = 0x1d; top->mr_wdata = rec_rp; st = 0;
			} else if (st == 0 && clk_n % 4096 == 0) {
				top->mr_req = 1; top->mr_we = 0; top->mr_addr = 0x1c; st = 1;
			}
		}

		// Combinational outputs for tick t.
		top->reset_warm = warm_i < warm.size() && warm[warm_i] == t;
		top->clk = 0;
		top->eval();
		if (top->reset_warm) {
			if (!top->cyc_end) die("--warm-reset tick is not a cycle end");
			if (fev) fprintf(fev, "%llu RESET soft\n", (unsigned long long)t);
			warm_i++;
		}
		if (top->cyc_end) {
			if (!stop_bus) {
				if (fbus) fprintf(fbus, "%llu %04x %c %02x\n", (unsigned long long)t, top->cyc_addr,
				                  top->cyc_rnw ? 'R' : 'W', top->cyc_data);
				ncyc++;
				if (fev && !top->cyc_rnw && (top->cyc_addr & 0xffe0) == 0xffc0)
					fprintf(fev, "%llu SAM %04x reg=%04x\n", (unsigned long long)t, top->cyc_addr, top->sam_cr);
				if (stopping) stop_bus = true;
			}
			if (fev && top->irq != prev_irq) fprintf(fev, "%llu IRQ %d\n", (unsigned long long)t, top->irq);
			if (fev && top->firq != prev_firq) fprintf(fev, "%llu FIRQ %d\n", (unsigned long long)t, top->firq);
			prev_irq = top->irq; prev_firq = top->firq;
		}
		media_ack(); xm_ack();
		top->clk = 1;
		top->eval();
		media_req(); xm_req();
		clk_n++;
		t++;
		if (t > (frames + 20) * 284544ull + 100000000ull) die("runaway");
	}
	double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
	if (fev) fprintf(fev, "%llu END frames=%ld\n", (unsigned long long)t, frames_seen - 1);
	if (fbus) fclose(fbus);
	if (ffr) fclose(ffr);
	if (fev) fclose(fev);
	for (int d = 0; d < 4; d++) {
		if (!disk_out[d]) continue;
		uint32_t g = mreg(false, 4 + d, 0);
		if (!(f = fopen(disk_out[d], "wb"))) die("can't write ", disk_out[d]);
		if (!(g >> 11 & 1)) {                     // as loaded: the image bytes
			if (fwrite(&sram[base[d]], 1, size[d], f) != size[d]) die("can't write ", disk_out[d]);
		} else {                                  // grown by a format: as XRoar's vdisk_save_vdk/_jvc
			const uint8_t *im = &sram[base[d]];
			unsigned nc = g & 0xff, nh = g >> 8 & 3, split = g >> 10 & 1, hs, std;
			bool vdk = size[d] >= 12 && im[0] == 'd' && im[1] == 'k';
			std::vector<uint8_t> o;
			if (vdk) {
				hs = im[2] | im[3] << 8;
				o = {'d', 'k', (uint8_t)hs, (uint8_t)(hs >> 8), 0x10, 0x10, 'X', 0, (uint8_t)nc, (uint8_t)nh, 0,
				     (uint8_t)(im[11] & 0xf8)};
				o.insert(o.end(), im + 12, im + hs);
			} else {
				hs = size[d] % 128;
				if (nh != 1) o = {18, (uint8_t)nh};
			}
			std = nc <= 35 ? 35 : nc <= 36 ? 36 : nc <= 40 ? 40 : nc <= 43 ? 43 : nc <= 80 ? 80 : nc <= 83 ? 83 : nc;
			for (unsigned c = 0; c < std; c++)
				for (unsigned h = 0; h < nh; h++) {
					size_t a = hs + (split && h ? 368640 + c * 4608 : (c * (split ? 1 : nh) + h) * 4608);
					for (unsigned i = 0; i < 4608; i++) o.push_back(c < nc ? im[a + i] : 0);
				}
			if (fwrite(o.data(), 1, o.size(), f) != o.size()) die("can't write ", disk_out[d]);
			printf("tb: drive %d grew to %u cylinders x %u sides%s\n", d, nc, nh, split ? " (split)" : "");
		}
		fclose(f);
	}
	top->mr_req = 0;
	if (rec_fn) {                             // XRoar's tape_close_writing at exit
		mreg(true, 0, present & ~0x20u | wp << 8);
		for (int n = 0; mreg(false, 1, 0) & 0x90000; n++) if (n > 10000) die("recorder: no disarm");
		uint32_t stat = mreg(false, 1, 0);
		for (uint32_t w = mreg(false, 0x1c, 0); rec_rp != w; rec_rp = rec_rp + 4 == REC_SIZE ? 0 : rec_rp + 4, rec_n++) {
			const uint8_t *b = &sram[REC_BASE + rec_rp];
			cw_rec(b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24);
		}
		if (stat & 0x20000) die("recorder: ring overflow");
		if (cw_err) die("recorder: file image or cue list full");
		if (!(f = fopen(rec_fn, "wb")) || fwrite(cw_img, 1, cw_len, f) != cw_len) die("can't write ", rec_fn);
		fclose(f);
		printf("tb: recorder: %u records, file %u bytes\n", rec_n, cw_len);
	}
	// dirty bitmap: read back, compare, clear, read back empty
	while (dsk_cnt) clock();
	for (int k = 0; k < 8; k++) clock();
	unsigned ndirty = 0;
	for (unsigned w = 0; w < 512; w++) {
		uint32_t v = mreg(false, 0x200 + w, 0), e = 0;
		for (int b = 0; b < 32; b++) e |= (uint32_t)(written[w * 32 + b] == 1) << b;
		if (v != e) { fprintf(stderr, "tb: dirty word %u = %08x, want %08x\n", w, v, e); die("dirty bitmap"); }
		ndirty += __builtin_popcount(v);
		if (v) mreg(true, 0x200 + w, v);
		if (mreg(false, 0x200 + w, 0)) die("dirty bitmap: W1C");
	}
	if (dsk_nreq) printf("tb: %llu media port requests (%llu writes), dirty bitmap OK (%u blocks)\n",
	                     (unsigned long long)dsk_nreq, (unsigned long long)dsk_nwr, ndirty);
	printf("tb: %llu ROM port reads, latency <= %d clks from cycle start\n", (unsigned long long)xm_n,
	       (int)top->rootp->dragon_core__DOT__xm_lmax);
	if (top->rootp->dragon_core__DOT__xm_late) { fprintf(stderr, "tb: %u ROM port reads late\n", top->rootp->dragon_core__DOT__xm_late); return 1; }
	if (npause) printf("tb: %zu pauses, %llu clks paused\n", pauses.size(), (unsigned long long)paused_clks);
	printf("tb: %llu ticks, %llu cycles, %llu lines, %ld frames in %.2f s (%.2f Mticks/s, %.2fx real time)\n",
	       (unsigned long long)t, (unsigned long long)ncyc, (unsigned long long)nlines, frames_seen - 1,
	       secs, t / secs / 1e6, t / secs / 14.218e6);
	delete top;
	return 0;
}
