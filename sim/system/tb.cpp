// D32Next system testbench: rtl/dragon_core.v booting the Dragon 32 ROM.
// Emits the xroar-ref formats (tools/xroar-ref/README.md) so the run can be
// compared with tools/tracediff against an XRoar golden.
//
//   tb --rom roms/d32.rom --frames 70 --out DIR [--keys 'F:TEXT;...']
//      [--hold N] [--gap N] [--events] [--no-bus] [--no-frames]
//      [--irq SPEC] [--firq SPEC] [--nmi SPEC] [--halt SPEC]
//      [--cart FILE [--cart-autorun]] [--warm-reset T[,T...]] [--keydown SPEC]
//      [--dos ROM [--disk[N] IMAGE [--disk[N]-out FILE] [--wp N] [--dsk-seed N]]]
//      [--tape FILE [--tape-size] [--tape-cue] [--tape-fill B] [--tape-seed N] [--tape-fast]]
//      [--pause N[,SEED]] [--base0] [--rec FILE [--rec-in FILE]]
//      [--machine dragon32|dragon64 [--altbas FILE]|coco|cocous|coco2b|coco2bus]
//      [--dbg SCRIPT [--dbg-log FILE] [--dbg-seed N] [--dbg-hold N]]
//      [--turbo N[@T][,N@T...] [--iocheck]] [--mark ADDR] [--dump FILE] [--fastfp PAT]
//      [--becker X0[,X1..] [--becker-out FILE] [--becker-log FILE] [--becker-init N] [--becker-lat N]]
//      [--lat-tick] [--snap-save TICK FILE [--snap-save ...] [--snap-vbmut] | --snap-load FILE [--snap-drop FIELD] [--snap-flip FIELD]]
//
// --snap-save (D32Next snap1, docs/investigations/snapshots.md section 6): at
// tick TICK SNAP is armed (SCTL [2], in that tick's clk); at the stop (the
// next snap-safe boundary, reason 9) the tb waits 300 clks, reads the chain
// twice with rotate (the second read must equal the first: the chain is back
// in place) and the RAM through RADDR/RDATA, writes FILE (.D32S chunks, the
// format code tools/snap/snapfile.h: HEAD, CORE as named fields, RAM_, MMUR
// with --mmu, and TBST, the tb's own frame/line/key counters), and resumes:
// every output must equal the run without the save (several --snap-save:
// in tick order, each armed at its tick or after the previous stop, whichever
// is later; a save never reached fails the run).  --snap-load: SNAP armed
// during the reset, so the machine stops at the first boundary (tick 64);
// the tb reads the fresh chain, applies FILE's CORE fields to it, shifts it
// in (and reads it back with rotate: it must be what was written), writes
// the RAM, takes the tick and its counters from the file and resumes; the
// outputs written before the stop are discarded, so bus.txt, frames.bin and
// events.txt continue the saving run's (the media, ROMs and options must be
// the saving run's; the images must not have been written before the save).
// Mutants: --snap-drop FIELD keeps the fresh machine's value of that field
// (as a field missing from the chain), --snap-flip FIELD inverts its bit 0,
// --snap-vbmut forces the VDG's vertical-blank rule of snap_ok to 1.
// --lat-tick: the media port's answer latency (1..63 clks) comes from the tick of the request,
// not from rand(), so a loaded run sees the latencies of the saving run (tape fast loading's
// wait for a byte shows in the CPU's BRA * spin; the snapshot tests need it the same).
//
// --becker (D32Next P1): dragon_core becker = 1 (needs --dos) and the
// tools/dw/dwserver.h DriveWire server on the bk_* port, serving the images
// (drives 0..3; never changed on disk: --becker-out writes drive 0 after the
// run).  The Dragon's bytes are taken as soon as they are valid; a reply
// starts --becker-lat clks (default 100) after the byte that completed its
// command, then one byte per clk while bk_rx_ready.  --becker-log: the
// server's command log (the same as tools/dw/dwsrv's for an XRoar run);
// --becker-init: its OP_DWINIT reply (default 4).
//
// --turbo (D32Next M10.2): dragon_core turbo = N (0 = 1x, 1..4 = 2/4/8/16x)
// from tick T (default 0) on; the run then has the board's clock cadence,
// ce every other clk (a clk with ce = 0 after every tick), which turbo needs
// (a turbo memory cycle is >= 2 clks).  The bus trace has the CPU's cycles at
// their strobe's tick (turbo: several per SAM cycle; a posted write at its
// strobe; DEAD1: a strobe in a clk without ce at the tick before).  --iocheck: the I/O accesses ($FF00-$FFDF) as the devices see them
// (the SAM cycles that carry one) must be the CPU's I/O cycles, in the same
// order with the same data (at the end at most a posted write is left).
// --fastfp PAT (D32Next M10.4): as the helper (fw/media.c): the section of
// tools/fastfp/mkpat.py's PAT whose CRC is the BASIC ROM's (Dragon: --rom;
// CoCo: its Colour BASIC half) is applied to a copy of the ROM page at page
// 19 (xm_romp) and FASTFP (0x021) = {1, safe_pc}; no section: FASTFP stays 0.
// The swaps of the core's fp_on are counted ("tb: fastfp: N swaps").
// --mark ADDR: "tb: mark TICK VALUE" for every CPU write to ADDR (hex); a
// write of 2 ends the run 2 frames later.  --dump: the 64K RAM array at the
// end, by CPU address (read through the debug unit's RADDR/RDATA while
// stopped, translated with the SAM's M and P).
// --dbg SCRIPT (D32Next M11): the CPU debug unit driven through the mr_*
// port as the helper's monitor does (fw/dbg_hw.c, linked in, and
// fw/dis6809.c for "n").  At each stop the tb waits 1..--dbg-hold (20000)
// clks (random, --dbg-seed), logs "<tick> DBG <pc> <a> <b> <x> <y> <u> <s>
// <dp> <cc> r=<reason> c=<command that led here>" (as xroar-ref patch 0008's
// XREF_DBG lines plus the two tags; default OUT/dbg.txt), then runs script
// commands, a few random clks apart, up to the next one that resumes (none
// left: go).  Checks: the stop is at the tick after the last cycle end (TICK =
// t - 1), registers writable unless mid-instruction, no cycle ends while
// stopped, and the first tick after a resume starts a cycle (at PC, unless
// the stop was mid-instruction).  Script lines ('#' comments, "K*cmd"
// repeats cmd K times):
//   bp N ADDR | bc N            set / clear breakpoint N (hex address)
//   at ADDR N                   go until the N-th stop at PC ADDR (counted from the start)
//   e EDITS                     register/RAM edits as XREF_DBG_EDIT ("A=12,
//                               CC&=ef,X|=1,M3000=55 aa"), logged "<tick> EDIT EDITS"
//   go | s N | u ADDR | n | fin | tk T | fr N    resume: go, step N, until,
//                               next (over JSR/BSR/LBSR/SWIx: tbp PC+len with
//                               S >= S, else s 1), finish (S > S), stop at
//                               tick >= T, N frames from now
//   wp N LO HI r|w|rw | wc N    set / clear watchpoint N (phase 2); a stop
//                               for it logs "<tick> WP <n> <R|W> <data> <addr>
//                               <pc>" before its DBG line (as 0008's XREF_DBG_WP)
//   hist                        the trace ring: "<tick> HIST <pc> <cycles>
//                               <vector>" lines, oldest first
//   @T brk | @T bp N ADDR | @T bc N | @T wp .. | @T wc N   register writes
//                               in the clk of tick T while running (a break
//                               request is seen from tick T + 1, as XRoar's
//                               first hook at tick >= T; @T wp writes the
//                               range at T - 1 and the mode at T: the cycles
//                               ending after T are checked)
// At the end "<tick> END c=<pending command>" is logged.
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
// --fastdisk (M10.3): dragon_core fast_media = 1 (no FDC rotational latency,
// at any turbo, 1x too).
// --mmu N (M9.2): dragon_core mmu = N (i-MMU-nity: 1 512K, 2 2 MB); the board's
// RAM is the same model (writes: xm_we, only at its SRAM pages).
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
// --tape-fast (D32Next tapefast): fast loading on, configured as the helper
// firmware does (fw/media.c tape_fast): the ROM's CRC-32 (Dragon: --rom;
// CoCo: its Colour BASIC half) must be one XRoar has the symbols for (D64:
// --altbas 17893a42 enables 64K mode, xroar-ref 0012), the leader length
// (XRoar leader_count: $55/$AA bytes from the start; a CUE table starting
// with a silence: 0) the short-leader flag.  OUT/tapefast.txt: one line per
// trap as tools/xroar-ref 0011 (registers after the RTS, the variables, the
// tape's level, -1 at its end, and the remaining width of its pulse: the
// player's cnt + 1, XRoar's in_pulse_width from the hook's tick), then
// "END s=<S>" at the end of the run.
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
#include "../../tools/dw/dwserver.h"
#include "../../tools/snap/snapfile.h"
#include <unistd.h>
#include <functional>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <algorithm>
#include <vector>
#include <map>

static void die(const char *m, const char *a = "") { fprintf(stderr, "tb: %s%s\n", m, a); exit(1); }

// fw/dbg_hw.c host interface (--dbg)
static std::function<uint32_t(bool, unsigned, uint32_t)> g_mreg;
uint32_t dbg_mrd(unsigned w) { return g_mreg(false, w, 0); }
void dbg_mwr(unsigned w, uint32_t v) { g_mreg(true, w, v); }
uint8_t *dbg_sram;
#define DBG_HOST
#include "../../fw/dbg_hw.c"
#include "../../fw/dis6809.c"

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
	bool d64 = false, r64 = false;
	const char *cart_fn = nullptr, *keydown = getenv("XREF_KEYDOWN");
	const char *disk_fn[4] = {}, *disk_out[4] = {};
	unsigned wp = 0, npause = 0, pause_seed = 1;
	bool base0 = false;
	bool dos = false;
	unsigned dsk_seed = 1;
	bool cart_autorun = false;
	const char *tape_fn = nullptr, *rec_fn = nullptr, *rec_in = nullptr;
	const char *dbg_fn = nullptr, *dbg_log_fn = nullptr;
	const char *turbo_spec = nullptr, *dump_fn = nullptr, *fastfp_fn = nullptr;
	bool fastdisk = false;                    // --fastdisk: dragon_core fast_media (M10.3)
	int mmu = 0;                              // --mmu N: dragon_core mmu (M9.2 i-MMU-nity: 1 512K, 2 2 MB; its RAM in xs)
	bool iocheck = false;
	int mark = -1;
	unsigned dbg_seed = 1, dbg_hold = 20000;
	bool ntsc = false;
	bool tape_size = false, tape_cue = false, tape_fast = false;
	unsigned tape_fill = 0, tape_seed = 1;
	std::vector<uint64_t> warm;
	const char *becker = nullptr, *becker_out = nullptr;
	std::vector<std::pair<uint64_t, std::string>> snaps;   // --snap-save (tick, file) / --snap-load (snap1)
	size_t snap_i = 0;
	bool snap_armed = false;
	const char *snap_load = nullptr;
	std::vector<std::string> snap_drop, snap_flip;
	bool snap_vbmut = false, lat_tick = false;
	DwServer dw;
	unsigned bk_lat = 100;
	uint64_t bk_due = 0;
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
			std::string m = next(); d64 = m == "dragon64"; ntsc = m == "cocous" || m == "coco2bus";
			r64 = d64 || m.compare(0, 4, "coco") == 0;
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
		else if (a == "--dbg") dbg_fn = next();
		else if (a == "--dbg-log") dbg_log_fn = next();
		else if (a == "--dbg-seed") dbg_seed = strtoul(next(), nullptr, 0);
		else if (a == "--dbg-hold") dbg_hold = strtoul(next(), nullptr, 0);
		else if (a == "--rec") rec_fn = next();
		else if (a == "--rec-in") rec_in = next();
		else if (a == "--tape-size") tape_size = true;
		else if (a == "--tape-fast") tape_fast = true;
		else if (a == "--fastfp") fastfp_fn = next();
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
		else if (a == "--turbo") turbo_spec = next();
		else if (a == "--fastdisk") fastdisk = true;
		else if (a == "--mmu") mmu = atoi(next());
		else if (a == "--iocheck") iocheck = true;
		else if (a == "--dump") dump_fn = next();
		else if (a == "--mark") mark = strtol(next(), nullptr, 16);
		else if (a == "--becker") becker = next();
		else if (a == "--becker-out") becker_out = next();
		else if (a == "--becker-log") { if (!(dw.log = fopen(next(), "w"))) die("can't write ", argv[i]); }
		else if (a == "--becker-init") dw.init = strtoul(next(), nullptr, 0);
		else if (a == "--becker-lat") bk_lat = atoi(next());
		else if (a == "--snap-save") { uint64_t at = strtoull(next(), nullptr, 0); snaps.push_back({ at, next() }); }
		else if (a == "--snap-load") snap_load = next();
		else if (a == "--snap-drop") snap_drop.push_back(next());
		else if (a == "--snap-flip") snap_flip.push_back(next());
		else if (a == "--snap-vbmut") snap_vbmut = true;
		else if (a == "--lat-tick") lat_tick = true;
		else if (a[0] == '+') ;   // verilator plusargs
		else die("unknown option ", argv[i]);
	}
	std::stable_sort(snaps.begin(), snaps.end(), [](auto &x, auto &y) { return x.first < y.first; });
	if (!snaps.empty() && snap_load) die("--snap-save and --snap-load are exclusive");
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
	std::vector<std::pair<uint64_t, int>> tsched;   // --turbo: (from tick, value)
	for (const char *p = turbo_spec; p && *p; ) {
		char *end;
		int n = strtol(p, &end, 0);
		uint64_t at = *end == '@' ? strtoull(end + 1, &end, 0) : 0;
		tsched.push_back({at, n});
		p = *end == ',' ? end + 1 : end;
	}
	size_t tsi = 0;
	std::vector<uint32_t> ioq;                // --iocheck: the CPU's I/O cycles not yet seen by a device
	size_t ioq_h = 0;
	uint64_t nvec[4] = {0, 0, 0, 0};
	uint64_t t_on = 0, t_off = 0, t_auto = 0, t_late = 0;
	unsigned ffp_n = 0, ffp_on = 0;           // --fastfp: fp_on changes (per tick), its value   // --turbo: switches, auto-1x ticks, ticks in turbo after tw fell
	int t_tm = 0;          // vector fetches: FIRQ $FFF6, IRQ $FFF8, SWI $FFFA, NMI $FFFC
	uint64_t io_n = 0;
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
	top->mmu = mmu;
	top->fast_media = fastdisk;
	top->becker = becker != nullptr;
	if (becker && !dos) die("--becker needs --dos");
	for (unsigned d = 0; becker && *becker; d++) {
		std::string fn(becker, strcspn(becker, ","));
		if (d > 3 || !dw.load(d, fn.c_str())) die("--becker: can't read ", fn.c_str());
		becker += fn.size() + (becker[fn.size()] == ',');
	}
	top->pause = 0;
	top->med_ack = 0;
	top->med_rdata = 0;
	top->mr_req = 0;
	top->xm_rom0 = 12; top->xm_rom1 = 15; top->xm_romp = 19; top->xm_cart = 47; top->xm_cart8k = 0;
	top->xm_ack = 0;
	std::vector<uint8_t> xs(1 << 22, 0xff);  // ROM port SRAM model
	std::copy(rom.begin(), rom.begin() + 16384, xs.begin() + 12 * 16384);
	if (d64) std::copy(rom.begin() + 16384, rom.end(), xs.begin() + 15 * 16384);
	std::copy(cart.begin(), cart.end(), xs.begin() + 47 * 16384);
	int xm_cnt = 0;
	uint32_t xm_rng = 1, xm_a = 0;
	uint64_t xm_n = 0;
	int dsk_cnt = 0;                          // clks to the ack of the request in flight
	uint64_t t = 0;                           // the tick (main loop)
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
		dsk_cnt = lat_tick ? 1 + (unsigned)((t * 0x9e3779b97f4a7c15ull >> 40) % 63) : 1 + rand() % 63;
		dsk_nreq++;
	};
	auto xm_ack = [&]() {
		top->xm_ack = 0;
		if (xm_cnt > 0 && --xm_cnt == 0) { top->xm_ack = 1; top->xm_rdata = xs[xm_a]; }
	};
	auto xm_req = [&]() {
		if (!top->xm_req || xm_cnt) return;
		xm_a = top->xm_addr;
		if (top->xm_we) {
			if (xm_a < (mmu == 1 ? 0x380000u : 0x200000u)) die("xm: write outside the MMU RAM");
			xs[xm_a] = top->xm_wdata;
		}
		xm_rng = xm_rng * 1103515245u + 12345u;
		xm_cnt = 1 + (xm_rng >> 16) % 5;
		xm_n++;
	};
	bool in_stop = false;                     // --dbg: the machine is stopped (no cycle may end)
	bool tf_end = false, tf_on = false;       // --tape-fast: a trap's RTS fetched (last tick); its values
	unsigned tf_n = 0, tf_hits = 0;           // traps ended, traps begun (the rest: refused by the opcode check)
	unsigned tf_kind = 0, tf_pw = 0, tf_bc = 0, tf_bp = 0, tf_lvl = 0, tf_cnt = 0, tf_act = 0;
	auto clock = [&]() {
		top->clk = 0; top->eval();
		if (in_stop && top->cyc_end) die("--dbg: a cycle ended while stopped");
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

	// --dbg: script (see the header)
	struct DCmd { std::string op; std::vector<std::string> a; };
	std::vector<DCmd> dcmd;
	std::vector<std::pair<uint64_t, DCmd>> dtimed;
	FILE *dlog = nullptr;
	if (dbg_fn) {
		if (!(f = fopen(dbg_fn, "r"))) die("can't open ", dbg_fn);
		char l[512];
		while (fgets(l, sizeof l, f)) {
			if (char *h = strchr(l, '#')) *h = 0;
			std::vector<std::string> w;
			for (char *p = strtok(l, " \t\r\n"); p; p = strtok(nullptr, " \t\r\n")) w.push_back(p);
			if (w.empty()) continue;
			unsigned rep = 1;
			if (w[0].find('*') != std::string::npos) {
				rep = strtoul(w[0].c_str(), nullptr, 0); w[0] = w[0].substr(w[0].find('*') + 1);
			}
			if (w[0] == "e") {                    // the edits: the rest of the line, as one argument
				std::string e;
				for (size_t i = 1; i < w.size(); i++) e += (i > 1 ? " " : "") + w[i];
				w.resize(1); w.push_back(e);
			}
			if (w[0][0] == '@') {
				uint64_t tt = strtoull(w[0].c_str() + 1, nullptr, 0);
				if (w.at(1) == "wp") dtimed.push_back({ tt - 1, { "wpr", std::vector<std::string>(w.begin() + 2, w.end()) } });
				dtimed.push_back({ tt, { w.at(1), std::vector<std::string>(w.begin() + 2, w.end()) } });
				continue;
			}
			for (unsigned k = 0; k < rep; k++) dcmd.push_back({ w[0], std::vector<std::string>(w.begin() + 1, w.end()) });
		}
		fclose(f);
		std::stable_sort(dtimed.begin(), dtimed.end(), [](auto &x, auto &y) { return x.first < y.first; });
		std::string lf = dbg_log_fn ? dbg_log_fn : std::string(out) + "/dbg.txt";
		if (!(dlog = fopen(lf.c_str(), "w"))) die("can't write ", lf.c_str());
		g_mreg = mreg;
		dbg_map = { 12 * 16384, 15 * 16384, 47 * 16384, 0 };
	}
	size_t dpos = 0, dti = 0;
	uint64_t dlast_brk = 0, drng = dbg_seed * 2654435761u + 1, dstops = 0, dheld = 0;
	std::string dtag = "go";
	std::map<unsigned, unsigned> dhits;       // stops per PC
	int dchk = 0, dchk_pc = -1, dgo_pc = 0;   // check the first tick after a resume (pc: -1 = any)
	auto drand = [&](unsigned n) { drng = drng * 6364136223846793005ull + 1442695040888963407ull; return (unsigned)(drng >> 33) % n; };
	auto didle = [&](unsigned n) { for (unsigned k = 0; k < n; k++) clock(); dheld += n; };
	auto dregs = [&]() { struct dbg_regs r; dbg_hw.get(&r); return r; };
	// run script commands up to one that resumes; returns its tag
	auto drun = [&](uint64_t t) {
		char tag[64];
		for (;;) {
			if (in_stop) didle(1 + drand(50));
			struct dbg_regs r = dregs();
			dgo_pc = r.pc;                        // (no register access after a resume: the machine runs)
			if (dpos >= dcmd.size()) { dbg_hw.go(DBG_GO, 0, 0); return std::string("go"); }
			DCmd &c = dcmd[dpos++];
			auto arg = [&](size_t i, int base) { if (i >= c.a.size()) die("--dbg: missing argument for ", c.op.c_str()); return strtoull(c.a[i].c_str(), nullptr, base); };
			if (c.op == "at") {
				if (r.pc != arg(0, 16) || dhits[r.pc] != arg(1, 0)) { dpos--; dbg_hw.go(DBG_GO, 0, 0); return std::string("go"); }
			}
			else if (c.op == "bp") dbg_hw.bp(arg(0, 0), 1, arg(1, 16));
			else if (c.op == "bc") dbg_hw.bp(arg(0, 0), 0, 0);
			else if (c.op == "wp") dbg_hw.wp(arg(0, 0), c.a.at(3) == "r" ? 1 : c.a.at(3) == "w" ? 2 : 3, arg(1, 16), arg(2, 16));
			else if (c.op == "wc") dbg_hw.wp(arg(0, 0), 0, 0, 0);
			else if (c.op == "hist") {
				static uint32_t he[512];
				int hn = dbg_hw.hist(he, 512);
				for (int k = 0; k < hn; k++)
					fprintf(dlog, "%llu HIST %04x %u %u\n", (unsigned long long)(t - 1), HIST_PC(he[k]), HIST_CYC(he[k]), HIST_VEC(he[k]));
			}
			else if (c.op == "e") {
				const char *p = c.a.at(0).c_str();
				while (*p) {
					char *end;
					if (*p == 'M') {
						unsigned a = strtoul(p + 1, &end, 16);
						for (p = end + 1; ; a++) {
							unsigned v = strtoul(p, &end, 16);
							if (end == p) break;
							if (dbg_hw.poke(a, v)) die("--dbg: poke failed at ", p);
							for (p = end; *p == ' '; p++) ;
						}
					} else {
						size_t n = strcspn(p, "&|=");
						int o = p[n];
						unsigned v = strtoul(p + n + (o == '=' ? 1 : 2), &end, 16);
						std::string reg(p, n);
						uint16_t *q = reg == "D" ? &r.d : reg == "X" ? &r.x : reg == "Y" ? &r.y : reg == "U" ? &r.u :
						              reg == "S" ? &r.s : reg == "PC" ? &r.pc : nullptr;
						int w = q ? *q : reg == "A" ? r.d >> 8 : reg == "B" ? r.d & 0xff : reg == "DP" ? r.dp : reg == "CC" ? r.cc : -1;
						if (w < 0) die("--dbg: bad edit ", p);
						w = o == '&' ? w & v : o == '|' ? w | v : v;
						if (q) *q = w;
						else if (reg == "A") r.d = (r.d & 0xff) | w << 8;
						else if (reg == "B") r.d = (r.d & 0xff00) | (w & 0xff);
						else if (reg == "DP") r.dp = w;
						else r.cc = w;
						p = end;
					}
					if (*p == ',') p++;
				}
				if (dbg_hw.set(&r)) die("--dbg: registers not writable");
				fprintf(dlog, "%llu EDIT %s\n", (unsigned long long)(t - 1), c.a[0].c_str());
			}
			else if (c.op == "go") { dbg_hw.go(DBG_GO, 0, 0); return std::string("go"); }
			else if (c.op == "s") { unsigned n = arg(0, 0); dbg_hw.go(DBG_STEP, n, 0); snprintf(tag, sizeof tag, "s:%u", n); return std::string(tag); }
			else if (c.op == "u") { unsigned a = arg(0, 16); dbg_hw.go(DBG_UNTIL, a, 0); snprintf(tag, sizeof tag, "u:%04x", a); return std::string(tag); }
			else if (c.op == "n") {
				uint8_t b[8];
				for (int k = 0; k < 8; k++) { int v = dbg_hw.peek(r.pc + k); b[k] = v < 0 ? 0xff : v; }
				int l = dis6809(r.pc, b, nullptr);
				if (!(l & DIS_CALL)) { dbg_hw.go(DBG_STEP, 1, 0); return std::string("s:1"); }
				unsigned a = (r.pc + (l & 0xff)) & 0xffff;
				dbg_hw.go(DBG_OVER, a, r.s); snprintf(tag, sizeof tag, "tbp:%04x:%04x", a, r.s); return std::string(tag);
			}
			else if (c.op == "fin") { dbg_hw.go(DBG_FINISH, r.s, 0); snprintf(tag, sizeof tag, "fin:%04x", r.s); return std::string(tag); }
			else if (c.op == "tk" || c.op == "fr") {
				uint64_t tt = c.op == "tk" ? arg(0, 0) : t - 1 + arg(0, 0) * (ntsc ? 238944 : 284544);
				dbg_hw.go(DBG_TICK, (uint32_t)tt, tt >> 32); snprintf(tag, sizeof tag, "tk:%llu", (unsigned long long)tt); return std::string(tag);
			}
			else die("--dbg: unknown command ", c.op.c_str());
		}
	};
	// a stop: log it, run the script, resume
	auto dstop = [&](uint64_t t) {
		in_stop = true;
		top->mr_req = 0;                          // (a timed write was for the tick's clk only)
		didle(1 + drand(dbg_hold));
		struct dbg_stat st;
		dbg_hw.status(&st);
		struct dbg_regs r = dregs();
		if (!st.stopped) die("--dbg: DCTL not stopped");
		if (st.tick != t - 1) { fprintf(stderr, "tb: TICK %llu at tick %llu\n", (unsigned long long)st.tick, (unsigned long long)t); die("--dbg: TICK"); }
		if (st.why != WHY_MID && !st.at_bnd) die("--dbg: stopped, not at a boundary (late stop: the cycle has started)");
		if (st.why == WHY_BRK || st.why == WHY_MID) { char b[32]; snprintf(b, sizeof b, "brk:%llu", (unsigned long long)dlast_brk); dtag = b; }
		if (st.why == WHY_WP)
			fprintf(dlog, "%llu WP %u %c %02x %04x %04x\n", (unsigned long long)st.tick, st.whit >> 25 & 3, st.whit >> 24 & 1 ? 'R' : 'W',
			        st.whit >> 16 & 255, st.whit & 0xffff, st.wpc);
		fprintf(dlog, "%llu DBG %04x %02x %02x %04x %04x %04x %04x %02x %02x r=%d c=%s\n", (unsigned long long)st.tick,
		        r.pc, r.d >> 8, r.d & 0xff, r.x, r.y, r.u, r.s, r.dp, r.cc, st.why, dtag.c_str());
		dstops++;
		dhits[r.pc]++;
		dtag = drun(t);
		dchk = 1;
		dchk_pc = st.why == WHY_MID ? -1 : dgo_pc;
		if (top->dbg_stop) die("--dbg: still stopped after go");
		in_stop = false;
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
	FILE *ftf = nullptr;
	if (tape_fast && tape_fn) {               // as fw/media.c tape_fast()
		bool coco = r64 && !d64;
		uint32_t cr[2] = { ~0u, ~0u };        // the 32K BASIC page; D64: IC18 (64K mode, bit 2)
		for (int j = 0; j < 1 + d64; j++) {
			for (size_t i = coco ? 8192 : 0; i < 16384; i++) {
				cr[j] ^= rom[16384 * j + i]; for (int k = 0; k < 8; k++) cr[j] = cr[j] >> 1 ^ (0xedb88320u & -(cr[j] & 1)); }
			cr[j] = ~cr[j];
		}
		uint32_t c = cr[0];
		static const uint32_t kd[] = { 0xe3879310, 0xff7bf41e, 0x9c7eed69, 0x84f68bf9, 0x60a4634c, 0xee33ae92, 0x95af0a0a },
		                      kc[] = { 0x00b50aaa, 0x6270955a, 0x54368805, 0xd8f4d15e, 0xd918156e, 0xd11b1c96 };
		bool ok = false;
		for (uint32_t k : coco ? std::vector<uint32_t>(kc, kc + 6) : std::vector<uint32_t>(kd, kd + 7)) ok |= k == c;
		uint32_t lead = 0, p = 0;
		if (cue_off) {                        // the first entry after the timing ones
			uint32_t e = base[4] + cue_off;
			while (sram[e] == 3) e += 7;
			p = sram[e] == 2 ? sram[e + 1] | sram[e + 2] << 8 | sram[e + 3] << 16 : tape_len;
		}
		while (p < tape_len && (sram[base[4] + p] == 0x55 || sram[base[4] + p] == 0xaa)) { lead++; p++; }
		bool ok64 = d64 && cr[1] == 0x17893a42u;   // XRoar "d64_2" (xroar-ref 0012)
		uint32_t v = ok | (lead < (coco ? 130u : 114u)) << 1 | ok64 << 2;
		if (mreg(true, 0x20, v), mreg(false, 0x20, 0) != v) die("tape-fast register readback");
		fprintf(stderr, "tape-fast: ROM CRC %08x %s, %sleader %u\n", c, ok ? "known" : "unknown (off)", ok64 ? "64K BASIC known, " : "", lead);
		if (!(ftf = fopen((std::string(out) + "/tapefast.txt").c_str(), "w"))) die("can't write tapefast.txt");
	}
	if (fastfp_fn) {                          // as fw/media.c's patcher
		std::vector<uint8_t> pat;
		if (!(f = fopen(fastfp_fn, "rb"))) die("can't open ", fastfp_fn);
		for (int c; (c = fgetc(f)) != EOF; ) pat.push_back(c);
		fclose(f);
		auto crc = [](const uint8_t *p, size_t n) { uint32_t c = ~0u;
			while (n--) { c ^= *p++; for (int k = 0; k < 8; k++) c = c >> 1 ^ (0xedb88320u & -(c & 1)); } return ~c; };
		auto u = [&](size_t i, int n) { uint32_t v = 0; while (n--) v = v << 8 | pat.at(i + n); return v; };
		if (pat.size() < 10 || memcmp(pat.data(), "D32P\x01", 5) || u(pat.size() - 4, 4) != crc(pat.data(), pat.size() - 4))
			die("--fastfp: not a fastfp.pat");
		bool coco = r64 && !d64;
		uint32_t c = crc(rom.data() + coco * 8192, 16384 - coco * 8192), v = 0;
		for (size_t p = 8, k = 0; k < pat[5]; k++, p += 12 + (u(p + 8, 4) + 3) / 4 * 4)
			if (u(p, 4) == c) {
				std::copy(xs.begin() + 12 * 16384, xs.begin() + 13 * 16384, xs.begin() + 19 * 16384);
				std::copy(pat.begin() + p + 12, pat.begin() + p + 12 + u(p + 8, 4), xs.begin() + 19 * 16384 + u(p + 6, 2) - 0x8000);
				v = 1u << 16 | u(p + 4, 2);
			}
		if (mreg(true, 0x21, v), mreg(false, 0x21, 0) != v) die("fastfp register readback");
		fprintf(stderr, "fastfp: ROM CRC %08x: %s\n", c, v ? "patched page 19" : "no section (off)");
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
	if (dbg_fn) {
		dbg_sram = xs.data();
		if (!dbg_hw.present()) die("--dbg: no debug unit (DEBUG = 0)");
		dtag = drun(0);
	}
	if (snap_load) {                          // stop at the first snap-safe boundary
		mreg(true, 0xc4, 4);
		if (!(mreg(false, 0x80, 0) >> 29 & 1)) die("--snap-load: SNAP not armed (no debug unit?)");
	}
	top->rootp->dragon_core__DOT__tb_vbmut = snap_vbmut;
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

	uint64_t ncyc = 0, nlines = 0;
	long fs_count = 0;          // FS rises since reset
	bool keys_pre = false;      // the coming FS rise's keys already applied
	bool stop_bus = false, stopping = false;
	int prev_fs = 1, prev_hs = 1, prev_irq = 0, prev_firq = 0, prev_vmode = 0;
	int prev_motor = 0, prev_tlevel = 1;
	long frames_seen = 0;       // frame_start lines seen in the pixel stream
	std::vector<uint8_t> line(912);
	int lpos = -1;
	auto t0 = std::chrono::steady_clock::now();
	// --snap-save / --snap-load: at the SNAP stop (see the header)
	struct TbSt { uint64_t t, nlines; long fs_count, frames_seen; int lpos, keys_pre, stop_bus, stopping, prev_fs, prev_hs,
	              prev_irq, prev_firq, prev_vmode, prev_motor, prev_tlevel; uint8_t kcol[8], line[912]; };
	auto snap_stop = [&](uint64_t &tt) {
		top->mr_req = 0;
		for (int k = 0; k < 300; k++) clock();
		uint32_t dc = mreg(false, 0x80, 0), sc = mreg(false, 0xc4, 0);
		uint64_t tick = mreg(false, 0xa5, 0) | (uint64_t)mreg(false, 0xa6, 0) << 32;
		if (!(dc & 1) || (dc >> 4 & 15) != 9 || !(sc >> 3 & 1)) die("--snap: not stopped by SNAP");
		if (tick != tt - 1) die("--snap: TICK is not the tick before the stop");
		if (sc >> 16 != SNAP_ID || (sc >> 4 & 0xfff) != SNAP_LEN) die("--snap: SCTL layout differs from tools/snap/snap_layout.h");
		auto shift = [&](uint32_t ctl) {
			mreg(true, 0xc4, ctl);
			for (int n = 0; mreg(false, 0xc4, 0) & 1; n++) if (n > 1000) die("--snap: shift never ends");
		};
		std::vector<uint32_t> cs(SNAP_WORDS), c2(SNAP_WORDS);
		for (auto *v : { &cs, &c2 })
			for (unsigned w = 0; w < SNAP_WORDS; w++) { shift(3); (*v)[w] = mreg(false, 0xc5, 0); }
		if (cs != c2) die("--snap: the rotated chain is not back in place");
		const uint32_t mb = mmu == 1 ? 0x380000 : 0x200000, ml = mmu ? 0x400000 - mb : 0;
		std::vector<uint8_t> f;
		if (snap_i < snaps.size()) {
			const char *snap_save = snaps[snap_i].second.c_str();
			std::vector<uint8_t> ram(65536), core(16384);
			for (unsigned i = 0; i < 65536; i++) { mreg(true, 0xa8, i); ram[i] = mreg(false, 0xa9, 0); }
			TbSt b = { tt - 1, nlines, fs_count, frames_seen, lpos, keys_pre, stop_bus, stopping, prev_fs, prev_hs, prev_irq,
			           prev_firq, prev_vmode, prev_motor, prev_tlevel, {}, {} };
			memcpy(b.kcol, kcol, 8); memcpy(b.line, line.data(), 912);
			uint32_t head[3] = { 1, SNAP_ID, (uint32_t)tick }, nc = snap_core_put(core.data(), cs.data());
			f.resize(8 + 65536 + ml + nc + sizeof b + 256);
			memcpy(f.data(), SNAP_MAGIC, 8);
			uint32_t n = 8;
			n += snap_chunk(&f[n], "HEAD", head, sizeof head);
			n += snap_chunk(&f[n], "CORE", core.data(), nc);
			n += snap_chunk(&f[n], "RAM_", ram.data(), ram.size());
			if (ml) n += snap_chunk(&f[n], "MMUR", &xs[mb], ml);
			n += snap_chunk(&f[n], "TBST", &b, sizeof b);
			FILE *o = fopen(snap_save, "wb");
			if (!o || fwrite(f.data(), 1, n, o) != n) die("can't write ", snap_save);
			fclose(o);
			printf("tb: snapshot at tick %llu: %u-bit chain, %u bytes\n", (unsigned long long)tick, SNAP_LEN, n);
		} else {
			FILE *i = fopen(snap_load, "rb");
			if (!i) die("can't open ", snap_load);
			for (int ch; (ch = fgetc(i)) != EOF; ) f.push_back(ch);
			fclose(i);
			uint32_t n;
			const uint8_t *hd = snap_find(f.data(), f.size(), "HEAD", &n), *co, *ra, *tb, *mm;
			if (!hd || n != 12) die("--snap-load: no HEAD in ", snap_load);
			if (!(co = snap_find(f.data(), f.size(), "CORE", &n))) die("--snap-load: no CORE");
			unsigned got = snap_core_get(co, n, cs.data());
			if (got != SNAP_NFIELD) printf("tb: --snap-load: %u of %u fields in the file\n", got, SNAP_NFIELD);
			for (auto &nm : snap_drop) {              // mutant: the field keeps the fresh machine's value
				const struct snap_field *e = nullptr;
				for (auto &x : snap_fields) if (nm == x.name) e = &x;
				if (!e) die("--snap-drop: no field ", nm.c_str());
				for (unsigned b = e->off; b < e->off + e->w; b++) cs[b >> 5] = (cs[b >> 5] & ~(1u << (b & 31))) | (c2[b >> 5] & 1u << (b & 31));
			}
			for (auto &nm : snap_flip) {
				const struct snap_field *e = nullptr;
				for (auto &x : snap_fields) if (nm == x.name) e = &x;
				if (!e) die("--snap-flip: no field ", nm.c_str());
				cs[e->off >> 5] ^= 1u << (e->off & 31);
			}
			for (unsigned w = 0; w < SNAP_WORDS; w++) { mreg(true, 0xc5, cs[w]); shift(1); }
			for (unsigned w = 0; w < SNAP_WORDS; w++) { shift(3); c2[w] = mreg(false, 0xc5, 0); }
			if (cs != c2) die("--snap-load: the chain read back differs from what was shifted in");
			if (!(ra = snap_find(f.data(), f.size(), "RAM_", &n)) || n != 65536) die("--snap-load: no RAM_");
			mreg(true, 0xa8, 0);
			for (unsigned k = 0; k < 65536; k++) mreg(true, 0xa9, ra[k]);
			if (ml) {
				if (!(mm = snap_find(f.data(), f.size(), "MMUR", &n)) || n != ml) die("--snap-load: no MMUR for this --mmu");
				memcpy(&xs[mb], mm, ml);
			}
			if (!(tb = snap_find(f.data(), f.size(), "TBST", &n)) || n != sizeof(TbSt)) die("--snap-load: no TBST");
			TbSt b;
			memcpy(&b, tb, sizeof b);
			tt = b.t + 1; nlines = b.nlines; fs_count = b.fs_count; frames_seen = b.frames_seen; lpos = b.lpos;
			keys_pre = b.keys_pre; stop_bus = b.stop_bus; stopping = b.stopping; prev_fs = b.prev_fs; prev_hs = b.prev_hs;
			prev_irq = b.prev_irq; prev_firq = b.prev_firq; prev_vmode = b.prev_vmode; prev_motor = b.prev_motor;
			prev_tlevel = b.prev_tlevel;
			memcpy(kcol, b.kcol, 8); memcpy(line.data(), b.line, 912);
			top->keys = kmatrix();
			uint64_t lt = mreg(false, 0xa5, 0) | (uint64_t)mreg(false, 0xa6, 0) << 32;
			if (lt != b.t) die("--snap-load: TICK after the load is not the file's");
			for (FILE *o : { fbus, ffr, fev })      // the outputs continue the saving run's
				if (o) { fflush(o); if (ftruncate(fileno(o), 0)) die("--snap-load: truncate"); rewind(o); }
			for (int k = 0; k < 8; k++) clock();   // (the keyboard matrix settles)
			printf("tb: snapshot loaded at tick %llu\n", (unsigned long long)b.t);
		}
		mreg(true, 0x80, 2);                      // GO
		if (top->dbg_stop) die("--snap: still stopped after go");
		if (snap_load) snap_load = nullptr; else snap_i++;
		snap_armed = false;
	};
	auto bk = [&]() {                         // --becker: the DriveWire server on bk_* (before the posedge)
		if (!top->becker) return;
		top->bk_tx_ready = top->bk_tx_valid;
		if (top->bk_tx_valid) {
			bool idle = dw.out.empty();
			dw.rx(top->bk_tx_data);
			if (idle && !dw.out.empty()) bk_due = clk_n + bk_lat;
		}
		top->bk_rx_valid = !dw.out.empty() && clk_n >= bk_due && top->bk_rx_ready;
		if (top->bk_rx_valid) { top->bk_rx_data = dw.out.front(); dw.out.pop_front(); }
	};

	for (;;) {
		// --dbg: a stop before tick t (the machine holds; t does not advance)
		if (dbg_fn && top->dbg_stop) dstop(t);
		if ((snap_armed || snap_load) && top->dbg_stop) snap_stop(t);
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
		// The scripted keys of a frame change at its FS rise, before a read
		// ending at that tick (XRoar runs the tick's events first); the core
		// sees a key change 5 clks late (dragon_core.v keyboard), so they are
		// applied 6 ticks early when the VDG is counting to the FS rise
		// (pos 911 of scanline 261, not paused; else at the rise itself).
		// fs_count: the frame that rise starts (counted below).
		long kf = -1;           // the frame whose scripted keys change now
		if (!keys_pre && !fs && top->rootp->dragon_core__DOT__vdg__DOT__pos == 906 &&
		    top->rootp->dragon_core__DOT__vdg__DOT__scan == 261 && top->rootp->dragon_core__DOT__vdg__DOT__pad == 0 &&
		    !top->rootp->dragon_core__DOT__vdg__DOT__vq_on)
			kf = fs_count, keys_pre = true;
		if (fev && hs != prev_hs) fprintf(fev, "%llu HS %d pad=%d\n", (unsigned long long)t, hs, top->in_padding);
		if (fs != prev_fs) {
			if (fev) fprintf(fev, "%llu FS %d frame=%ld\n", (unsigned long long)t, fs, fs ? fs_count : fs_count - 1);
			if (fs) {
				fs_count++;
				if ((long)frames < fs_count) stopping = true;
				else if (keys_pre) keys_pre = false;
				else kf = fs_count - 1;
			}
		}
		if (kf >= 0) {
			bool changed = false;
			for (auto &k : kev) {
				if (k.frame != (unsigned)kf) continue;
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
				fprintf(fev, "%llu KEYS", (unsigned long long)(t + (kf == fs_count ? 6 : 0)));   // at the FS rise
				for (int c = 0; c < 8; c++) fprintf(fev, " %02x", kcol[c]);
				fprintf(fev, "\n");
			}
		}
		prev_fs = fs; prev_hs = hs;
		int motor = top->cas_motor, tlevel = top->rootp->dragon_core__DOT__tape__DOT__level;
		if (fev && motor != prev_motor) fprintf(fev, "%llu MOTOR %d\n", (unsigned long long)(t - 1), motor);
		if (fev && tlevel != prev_tlevel)
			fprintf(fev, "%llu TAPE %d\n", (unsigned long long)(t - (motor && !prev_motor)), tlevel);
		prev_motor = motor; prev_tlevel = tlevel;
		if (ftf) {                            // --tape-fast: a trap ended (its RTS done, the player held until then)
			auto *rp = top->rootp;
			bool tend = rp->dragon_core__DOT__tfast__DOT__on && rp->dragon_core__DOT__tfast__DOT__fin;
			bool on = rp->dragon_core__DOT__tfast__DOT__on;
			tf_hits += on && !tf_on; tf_on = on;
			if (tf_end && !tend) {
				tf_n++;
				const uint32_t *g = rp->dragon_core__DOT__tb_regs.data();   // {pc, dp, cc, u, s, y, x, b, a}
				fprintf(ftf, "%c pc=%04x a=%02x b=%02x x=%04x cc=%02x pw=%02x bc=%02x bp=%02x lvl=%d rem=%u\n",
				        "MSWBC"[tf_kind], g[3] & 0xffff, g[0] & 0xff, g[0] >> 8 & 0xff, g[0] >> 16, g[2] >> 16 & 0xff,
				        tf_pw, tf_bc, tf_bp, tf_act ? tf_lvl : -1, tf_act ? tf_cnt + 1 : 0);
			}
			if (tend) {
				tf_kind = rp->dragon_core__DOT__tfast__DOT__kind; tf_pw = rp->dragon_core__DOT__tfast__DOT__pw;
				tf_bc = rp->dragon_core__DOT__tfast__DOT__bc; tf_bp = rp->dragon_core__DOT__tfast__DOT__bp;
				tf_act = rp->dragon_core__DOT__tape__DOT__active; tf_lvl = rp->dragon_core__DOT__tape__DOT__level;
				tf_cnt = rp->dragon_core__DOT__tape__DOT__cnt;
			}
			tf_end = tend;
		}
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

		// --dbg: timed register writes in the clk of tick t (one per tick)
		if (dbg_fn) {
			top->mr_req = 0;
			if (dti < dtimed.size() && dtimed[dti].first <= t) {
				DCmd &c = dtimed[dti++].second;
				top->mr_req = 1; top->mr_we = 1;
				if (c.op == "brk") { top->mr_addr = 0x80; top->mr_wdata = 1; dlast_brk = t; }
				else if (c.op == "bp") { top->mr_addr = 0x90 + strtoul(c.a.at(0).c_str(), nullptr, 0); top->mr_wdata = 1 << 16 | strtoul(c.a.at(1).c_str(), nullptr, 16); }
				else if (c.op == "bc") { top->mr_addr = 0x90 + strtoul(c.a.at(0).c_str(), nullptr, 0); top->mr_wdata = 0; }
				else if (c.op == "wpr") { top->mr_addr = 0x98 + 2 * strtoul(c.a.at(0).c_str(), nullptr, 0);
				                          top->mr_wdata = strtoul(c.a.at(2).c_str(), nullptr, 16) << 16 | strtoul(c.a.at(1).c_str(), nullptr, 16); }
				else if (c.op == "wp") { top->mr_addr = 0x99 + 2 * strtoul(c.a.at(0).c_str(), nullptr, 0);
				                         top->mr_wdata = c.a.at(3) == "r" ? 1 : c.a.at(3) == "w" ? 2 : 3; }
				else if (c.op == "wc") { top->mr_addr = 0x99 + 2 * strtoul(c.a.at(0).c_str(), nullptr, 0); top->mr_wdata = 0; }
				else die("--dbg: not a timed command: ", c.op.c_str());
			}
		}
		if (snap_i < snaps.size() && !dbg_fn) {   // --snap-save: arm SNAP in the clk of its tick
			top->mr_req = !snap_armed && t >= snaps[snap_i].first;
			top->mr_we = 1; top->mr_addr = 0xc4; top->mr_wdata = 4;
			snap_armed |= top->mr_req;
		}
		// Combinational outputs for tick t.
		top->reset_warm = warm_i < warm.size() && warm[warm_i] == t;
		for (; tsi < tsched.size() && tsched[tsi].first <= t; tsi++) top->turbo = tsched[tsi].second;
		top->clk = 0;
		top->eval();
		ffp_n += top->rootp->dragon_core__DOT__fp_on != ffp_on;
		ffp_on = top->rootp->dragon_core__DOT__fp_on;
		if (turbo_spec && !top->dbg_stop) {          // auto 1x: back at 1x within two SAM cycles
			int tm = top->rootp->dragon_core__DOT__tb_tm, tw = top->rootp->dragon_core__DOT__tb_tw;
			if (tm != t_tm) (tm ? t_on : t_off)++;
			t_tm = tm;
			t_auto += top->turbo && !tw;
			t_late = tm && !tw ? t_late + 1 : 0;
			if (t_late > 60) die("--turbo: still in turbo 60 ticks after the auto-1x condition");
		}

		if (dchk) {                               // the first tick after a resume starts the cycle (at PC)
			uint16_t a = top->rootp->dragon_core__DOT__tb_a;
			// (turbo: the CPU may start the fetch without a SAM cycle_start)
			if (!(top->rootp->dragon_core__DOT__tb_cs || top->rootp->dragon_core__DOT__tb_tm) || (dchk_pc >= 0 && a != dchk_pc)) {
				fprintf(stderr, "tb: tick %llu after a resume: cycle_start %d, A %04x, PC %04x\n", (unsigned long long)t,
				        top->rootp->dragon_core__DOT__tb_cs, a, dchk_pc);
				die("--dbg: the resume is not at a cycle start (late stop)");
			}
			dchk = 0;
		}

		if (top->reset_warm) {
			if (!top->cyc_end) die("--warm-reset tick is not a cycle end");
			if (fev) fprintf(fev, "%llu RESET soft\n", (unsigned long long)t);
			warm_i++;
		}
		// a CPU cycle end (turbo with DEAD1: also in a clk without ce, at the tick before)
		auto cyc_done = [&](uint64_t tk) {
			if (iocheck && top->cyc_addr >= 0xff00 && top->cyc_addr < 0xffe0)
				ioq.push_back(top->cyc_addr << 9 | top->cyc_rnw << 8 | top->cyc_data);
			if (!stop_bus) {
				if (fbus) fprintf(fbus, "%llu %04x %c %02x\n", (unsigned long long)tk, top->cyc_addr,
				                  top->cyc_rnw ? 'R' : 'W', top->cyc_data);
				ncyc++;
				if (top->cyc_rnw && top->cyc_addr >= 0xfff6 && top->cyc_addr <= 0xfffc && !(top->cyc_addr & 1)) nvec[(top->cyc_addr - 0xfff6) >> 1]++;   // FIRQ, IRQ, SWI, NMI vector (high byte)
				if (mark >= 0 && !top->cyc_rnw && top->cyc_addr == mark) {
					printf("tb: mark %llu %02x fs=%ld irq=%llu firq=%llu nmi=%llu\n", (unsigned long long)tk, top->cyc_data, fs_count,
					       (unsigned long long)nvec[1], (unsigned long long)nvec[0], (unsigned long long)nvec[3]);
					if (top->cyc_data == 2 && frames > (unsigned)fs_count + 2) frames = fs_count + 2;
				}
				if (fev && !top->cyc_rnw && (top->cyc_addr & 0xffe0) == 0xffc0)
					fprintf(fev, "%llu SAM %04x reg=%04x\n", (unsigned long long)tk, top->cyc_addr, top->sam_cr);
				if (stopping) stop_bus = true;
			}
			if (fev && top->irq != prev_irq) fprintf(fev, "%llu IRQ %d\n", (unsigned long long)tk, top->irq);
			if (fev && top->firq != prev_firq) fprintf(fev, "%llu FIRQ %d\n", (unsigned long long)tk, top->firq);
			prev_irq = top->irq; prev_firq = top->firq;
		};
		if (top->cyc_end) cyc_done(t);
		if (iocheck && top->rootp->dragon_core__DOT__tb_io) {
			uint32_t d = top->rootp->dragon_core__DOT__tb_ac << 9 | top->rootp->dragon_core__DOT__tb_iorw << 8 | top->rootp->dragon_core__DOT__tb_iod;
			if (ioq_h == ioq.size() || ioq[ioq_h] != d) {
				fprintf(stderr, "tb: tick %llu: device access %05x, CPU %05x\n", (unsigned long long)t, d, ioq_h < ioq.size() ? ioq[ioq_h] : 0);
				die("--iocheck: I/O order");
			}
			if (++ioq_h > 4096) { ioq.erase(ioq.begin(), ioq.begin() + ioq_h); ioq_h = 0; }
			io_n++;
		}
		media_ack(); xm_ack(); bk();
		top->clk = 1;
		top->eval();
		media_req(); xm_req();
		clk_n++;
		t++;
		if (turbo_spec) {                          // the board's cadence: a clk without ce
			top->ce = 0;
			top->clk = 0; top->eval();
			if (top->rootp->dragon_core__DOT__tb_io) die("--turbo: a device access in a clk without ce");
			if (top->cyc_end) cyc_done(t - 1);
			media_ack(); xm_ack(); bk();
			top->clk = 1; top->eval();
			media_req(); xm_req();
			clk_n++;
			top->ce = 1;
		}
		if (t > (frames + 20) * 284544ull + 100000000ull) die("runaway");
	}
	if (snap_i < snaps.size()) die("--snap-save: the run ended before a snap-safe point after tick ", std::to_string(snaps[snap_i].first).c_str());
	if (snap_load) die("--snap-load: no snap-safe point", "");
	double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
	if (fev) fprintf(fev, "%llu END frames=%ld\n", (unsigned long long)t, frames_seen - 1);
	if (fbus) fclose(fbus);
	if (ffr) fclose(ffr);
	if (fev) fclose(fev);
	if (ftf) {
		fprintf(ftf, "END s=%04x\n", top->rootp->dragon_core__DOT__tb_regs.data()[1] >> 16); fclose(ftf);
		fprintf(stderr, "tape-fast: %u traps, %u refused (not BASIC's first byte)\n", tf_n, tf_hits - tf_n);
	}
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
	if (fastfp_fn) printf("tb: fastfp: %u swaps\n", ffp_n);
	if (turbo_spec)
		printf("tb: turbo: %llu switches to turbo, %llu back to 1x, %llu ticks auto 1x\n", (unsigned long long)t_on,
		       (unsigned long long)t_off, (unsigned long long)t_auto);
	if (iocheck) {
		if (ioq.size() - ioq_h > 1) die("--iocheck: CPU I/O cycles never seen by a device");
		printf("tb: io order: %llu I/O accesses, devices = CPU\n", (unsigned long long)io_n);
	}
	if (dump_fn) {                            // RAM through the debug unit: stop, RADDR = 0, RDATA x 65536
		mreg(true, 0x80, 1);
		for (int n = 0; !(mreg(false, 0x80, 0) & 1); n++) { if (n > 1000000) die("--dump: no stop"); clock(); }
		std::vector<uint8_t> raw(65536), m(65536);
		for (unsigned i = 0; i < 65536; i++) {   // RADDR each time (back-to-back RDATA reads would see the BRAM a clk late)
			mreg(true, 0xa8, i);
			raw[i] = mreg(false, 0xa9, 0);
		}
		for (unsigned ad = 0; ad < 65536; ad++) {   // by CPU address: the SAM's translation (sam6883.v xlate) with M, P now
			unsigned cr = top->sam_cr, mm = cr >> 13 & 3, rb, row, col;
			if (mm == 0) { rb = ad >> 12 & 1; row = ad & 0x7f; col = ad >> 6 & 0x3f; }
			else if (mm == 1) { rb = ad >> 14 & 1; row = ad & 0x7f; col = ad >> 7 & 0x7f; }
			else { rb = 1; row = ad & 0xff; col = ad >> 8; }
			unsigned r1 = mm <= 1 && !rb ? 0x80 : 0;
			col |= r1 | (mm >= 2 && (cr >> 10 & 1) ? 0x80 : 0); row |= r1;
			m[ad] = raw[(col & 0x80 && r64 ? 0x8000 : 0) | (col & 0x7f) << 8 | row];
		}
		if (!(f = fopen(dump_fn, "wb")) || fwrite(m.data(), 1, m.size(), f) != m.size()) die("can't write ", dump_fn);
		fclose(f);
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
	if (top->becker) {
		printf("tb: becker: %lu DriveWire commands, %lu sector reads, %lu writes\n", dw.ncmd, dw.nread, dw.nwrite);
		if (dw.log) fprintf(dw.log, "# %lu commands, %lu sector reads, %lu writes\n", dw.ncmd, dw.nread, dw.nwrite), fclose(dw.log);
		if (becker_out && !dw.save(0, becker_out)) die("can't write ", becker_out);
	}
	if (npause) printf("tb: %zu pauses, %llu clks paused\n", pauses.size(), (unsigned long long)paused_clks);
	if (dlog) {
		fprintf(dlog, "%llu END c=%s\n", (unsigned long long)t, dtag.c_str());
		fclose(dlog);
		printf("tb: --dbg: %llu stops, %llu clks stopped\n", (unsigned long long)dstops, (unsigned long long)dheld);
	}
	printf("tb: %llu ticks, %llu cycles, %llu lines, %ld frames in %.2f s (%.2f Mticks/s, %.2fx real time)\n",
	       (unsigned long long)t, (unsigned long long)ncyc, (unsigned long long)nlines, frames_seen - 1,
	       secs, t / secs / 1e6, t / secs / 14.218e6);
	delete top;
	return 0;
}
