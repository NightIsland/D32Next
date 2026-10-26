// D32Next VDG unit test: rtl/vdg6847.v against XRoar's mc6847.c + vdg_pal.c.
//
// Both models get the same RAM, the same linear "SAM" address counter
// (reset to a reload value at FS rise) and the same mode changes.  Compared
// every tick: hs_n, fs_n, in_padding, vdg_fetch; and every line: the 912
// palettised pixels handed to render_line(), burst, frame start and the
// hand-over tick.
//
// usage: tb [--pal 0|1] [--inhibit 0|1] [--frames N] [--seed S] [--ce-gaps N]
//           [--soft-resets N] [--trace-line L] [--verbose]
// --ce-gaps N inserts 0..N idle (ce=0) clks before every tick.
// --soft-resets N: about N machine soft resets per 100 frames (soft_reset vs
// XRoar's dragon_reset(soft): PIA1 reset -> set_mode(0), SAM counter preset,
// mc6847_reset()), at random ticks and at chosen ones: HS low / HS rise
// edge / line end, during PAL padding (last line or not), and bursts every 16
// ticks (reset button held).  A line cut short by the re-phased HS fall is
// compared up to the cut.  Skipped (documented deviation): a reset at the
// tick of a padding HS fall with >= 2 padding lines left.

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>
#include <deque>
#include <random>
#include <vector>

#include "Vvdg.h"
#include "Vvdg___024root.h"
#include "verilated.h"
#include "golden.h"

#ifndef T1
#define T1 0
#endif

struct Line {
	uint32_t tick;
	unsigned burst;
	int fs;
	int pad;
	uint8_t d[912];
	uint8_t blank[912];
};
static std::deque<Line> glines;

extern "C" void golden_line_cb(uint32_t tick, unsigned burst, unsigned n, const uint8_t *data, int fs, int pad) {
	if (n != 912) { fprintf(stderr, "golden line of %u pixels\n", n); exit(2); }
	Line l;
	l.tick = tick; l.burst = burst; l.fs = fs; l.pad = pad;
	memcpy(l.d, data, 912);
	glines.push_back(l);
}

static uint8_t ram[65536];
static std::mt19937 rng;
static unsigned rnd(unsigned n) { return rng() % n; }

static int errors;
// debug: mode history per line (line number = tick / 912)
#include <map>
static std::map<unsigned, std::vector<std::pair<unsigned, unsigned>>> hist;
static void dump_line(unsigned line, const uint8_t *g, const uint8_t *r, int first) {
	fprintf(stderr, "  line %u mode changes (pos:mode):", line);
	for (auto &e : hist[line]) fprintf(stderr, " %u:%02x", e.first, e.second);
	fprintf(stderr, "\n");
	int a = first - 24 < 0 ? 0 : first - 24;
	fprintf(stderr, "  idx %d..\n  gold:", a);
	for (int i = a; i < a + 48 && i < 912; i++) fprintf(stderr, "%x", g[i]);
	fprintf(stderr, "\n  rtl :");
	for (int i = a; i < a + 48 && i < 912; i++) fprintf(stderr, "%x", r[i]);
	fprintf(stderr, "\n");
}
#define FAIL(...) do { fprintf(stderr, "MISMATCH t=%u line=%u pos=%u: ", t, t / 912, t % 912); \
	fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); if (++errors >= 10) exit(1); } while (0)

static bool is32(unsigned mode) {
	unsigned gm = (mode >> 4) & 7;
	return !(mode & 0x80) || !(gm == 0 || ((gm & 1) && gm != 7));
}

static void init_ram() {
	for (unsigned a = 0; a < 65536; a++) {
		unsigned blk = (a >> 11) % 8;
		switch (blk) {
		case 0: ram[a] = a & 0xff; break;                  // every char/attr
		case 1: ram[a] = rng(); break;                     // random
		case 2: ram[a] = 0x80 | rng(); break;              // semigraphics
		case 3: ram[a] = rng() & 0x7f; break;              // text, ¬A/S=0
		case 4: { static const uint8_t p[] = {0x00, 0xff, 0x55, 0xaa, 0x0f, 0xf0, 0x33, 0xcc};
			ram[a] = p[(a >> 4) & 7]; break; }
		case 5: ram[a] = (a & 1) ? 0x60 : 0x20; break;      // spaces/inverse
		default: ram[a] = rng(); break;
		}
	}
}

int main(int argc, char **argv) {
	int pal = 1, inhibit = 0, verbose = 0, trace_line = -1;
	unsigned ce_gaps = 0;
	unsigned frames = 50, seed = 1, soft_rate = 0;
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "--pal") && i + 1 < argc) pal = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--inhibit") && i + 1 < argc) inhibit = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--frames") && i + 1 < argc) frames = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--seed") && i + 1 < argc) seed = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--verbose")) verbose = 1;
		else if (!strcmp(argv[i], "--ce-gaps") && i + 1 < argc) ce_gaps = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--trace-line") && i + 1 < argc) trace_line = atoi(argv[++i]);
		else if (!strcmp(argv[i], "--soft-resets") && i + 1 < argc) soft_rate = atoi(argv[++i]);
	}
	rng.seed(seed);
	init_ram();

	Verilated::commandArgs(argc, argv);
	Vvdg *top = new Vvdg;
	top->pal = pal;
	top->pal_hs_inhibit = inhibit;
	top->ce = 1;
	top->reset = 1;
	top->gm = 0; top->ag = 0; top->css = 0; top->vdata = 0;
	for (int i = 0; i < 4; i++) {
		top->clk = 0; top->eval();
		top->clk = 1; top->eval();
	}
	top->reset = 0;

	golden_init(pal, inhibit, T1, ram);

	const uint32_t frame_ticks = (pal ? 312 : 262) * 912;
	const uint64_t nticks = (uint64_t)frames * frame_ticks;
	unsigned gmode = 0;        // golden mode after this tick's set_mode
	unsigned rtl_mode = 0;     // = gmode of the previous tick
	unsigned q = 0;            // golden fetches not yet strobed by the RTL
	unsigned line_fetched = 0; // golden bytes fetched this line
	unsigned rctr = 0;         // RTL-side linear address counter
	unsigned new_reload = 0;
	uint8_t vdata_next = 0;
	int vdata_valid = 0;
	int prev_fs = 1;
	unsigned profile = 0, plan_left = 0;
	std::vector<std::pair<unsigned, unsigned>> plan;   // (pos, mode) this line
	size_t plan_i = 0;
	Line rline;
	int rcollect = -1;
	uint64_t n_lines = 0, n_fetch = 0, n_changes = 0, n_skipped = 0, n_frames = 0, n_pad_lines = 0;
	uint64_t n_soft = 0, n_soft_pad = 0, n_soft_hs = 0, n_soft_skip = 0, n_short = 0;
	uint64_t soft_next = soft_rate ? 1000 + rnd(frame_ticks) : ~0ull;
	unsigned soft_kind = 0, soft_burst = 0;

	static const unsigned hot[] = {0, 1, 2, 63, 64, 65, 132, 133, 134, 135, 136, 182, 183, 184, 185,
		198, 199, 200, 201, 252, 253, 254, 255, 256, 257, 258, 764, 765, 766, 767, 768, 769,
		838, 839, 840, 841, 870, 871, 872, 873, 876, 877, 878, 879, 880, 908, 909, 910, 911};

	for (uint64_t tt = 0; tt < nticks; tt++) {
		uint32_t t = (uint32_t)tt;
		// ---- golden: events + per-tick update ----
		golden_tick(t);
		// position in the current VDG (or padding) line; soft resets re-phase it
		unsigned pos = golden.pal_count ? (t + 912 - golden.pal_fall_at) % 912 : golden.vpos % 912;
		if (pos == 0) {
			if (q) FAIL("golden fetch queue %u at line end (stimulus rule broken)", q);
			line_fetched = 0;
			// new line plan
			if (plan_left == 0) {
				profile = rnd(5);
				plan_left = 50 + rnd(400);
				if (profile == 0) {
					unsigned m = (rnd(2) << 7) | (rnd(8) << 4) | (rnd(2) << 3);
					plan.assign(1, std::make_pair(1u + rnd(900), m));
				}
				new_reload = rnd(65536);
			}
			plan_left--;
			if (profile != 0) {
				plan.clear();
				unsigned n = 0;
				switch (profile) {
				case 1: n = rnd(4); for (unsigned i = 0; i < n; i++) plan.push_back(std::make_pair(rnd(912), 0u)); break;
				case 2: for (unsigned p = 0; p < 912; p++) if (!rnd(40)) plan.push_back(std::make_pair(p, 0u)); break;
				case 3: n = 1 + rnd(4); for (unsigned i = 0; i < n; i++) {
						unsigned p = hot[rnd(sizeof(hot) / sizeof(hot[0]))];
						if (rnd(2)) p = 254 + rnd(32) * 16 + rnd(4) - 1;  // byte boundaries
						plan.push_back(std::make_pair(p % 912, 0u));
					}
					break;
				case 4: if (rnd(4) == 0) plan.push_back(std::make_pair(rnd(912), 0u)); break;
				}
				std::sort(plan.begin(), plan.end());
				for (auto &e : plan) {
					unsigned m = gmode;
					switch (rnd(6)) {
					case 0: m ^= 0x08; break;                  // CSS
					case 1: m ^= 0x80; break;                  // A/G
					case 2: m ^= 0x10 << rnd(3); break;        // one GM bit
					default: m = (rnd(2) << 7) | (rnd(8) << 4) | (rnd(2) << 3); break;
					}
					e.second = m;
				}
			}
			plan_i = 0;
		}
		line_fetched += golden.nfetch;
		q += golden.nfetch;
		n_fetch += golden.nfetch;

		// ---- stimulus: PIA write at the end of tick t ----
		unsigned newmode = gmode;
		while (plan_i < plan.size() && plan[plan_i].first <= pos) {
			if (plan[plan_i].first == pos) newmode = plan[plan_i].second;
			plan_i++;
		}
		if (newmode != gmode && !is32(gmode) && is32(newmode)) {
			// Known deviations (docs/ISSUES.md): a 16->32 fetch burst that
			// cannot be strobed before the HS fall, or whose bytes are
			// needed by the renderer before they can be strobed.
			unsigned vidx, vnb, vrem;
			golden_vram_state(&vidx, &vnb, &vrem);
			unsigned p1 = pos + 1, t32 = p1 < 184 ? 0 : std::min(42u, (p1 - 168) >> 4);
			if (pos + 1 + q + (42 - line_fetched) > 911 || (vrem && vidx >= vnb && vidx < t32)) {
				newmode = gmode;
				n_skipped++;
			}
		}
		if (pos == 0) {
			hist[t / 912].push_back(std::make_pair(9999u, gmode));
			hist.erase(t / 912 - 8);
		}
		if (newmode != gmode) {
			hist[t / 912].push_back(std::make_pair(pos, newmode));
			golden_set_mode(newmode);
			gmode = newmode;
			n_changes++;
		}

		// ---- soft reset at the end of tick t (after the mode change) ----
		bool soft = false;
		if (tt >= soft_next) {
			switch (soft_kind) {
			case 0: soft = true; break;                                   // anywhere
			case 1: soft = pos < 64; break;                               // HS low, rise pending
			case 2: soft = pos == 0 || pos == 1 || pos == 62 || pos == 63 || pos == 64 || pos >= 910; break;
			case 3: soft = golden.pal_count >= 2; break;                       // padding, more lines left
			case 4: soft = golden.pal_count == 1; break;                 // last padding line
			default: soft = true; if (!soft_burst) soft_burst = 4 + rnd(30); break;
			}
			if (soft && golden.pal_count >= 2 && golden.pal_fall_at == t + 912) {
				soft = false;                                             // deviation case
				n_soft_skip++;
			}
			if (soft) {
				if (soft_burst > 1) { soft_burst--; soft_next = tt + 16; }
				else {
					soft_burst = 0;
					soft_next = tt + 1000 + rnd(2 * 100 * frame_ticks / soft_rate);
					soft_kind = rnd(6);
					if (!pal && (soft_kind == 3 || soft_kind == 4)) soft_kind = 0;   // no padding
				}
			}
		}

		// ---- RTL: clk of tick t ----
		top->soft_reset = soft;
		top->ag = (rtl_mode >> 7) & 1;
		top->gm = (rtl_mode >> 4) & 7;
		top->css = (rtl_mode >> 3) & 1;
		// optional idle clks (ce=0) before this tick's ce clk; vdata is only
		// valid in the single clk after a strobe, garbage otherwise
		for (unsigned gap = ce_gaps ? rnd(ce_gaps + 1) : 0; gap; gap--) {
			top->ce = 0;
			top->soft_reset = rnd(2);      // ignored without ce
			top->vdata = vdata_valid ? vdata_next : (uint8_t)rng();
			vdata_valid = 0;
			top->clk = 0; top->eval();
			if (top->vdg_fetch) FAIL("vdg_fetch without ce");
			top->clk = 1; top->eval();
		}
		top->ce = 1;
		top->soft_reset = soft;
		top->vdata = vdata_valid ? vdata_next : (uint8_t)rng();
		vdata_valid = 0;
		top->clk = 0;
		top->eval();
		if (top->hs_n != golden.hs) FAIL("hs_n rtl=%d golden=%d", top->hs_n, golden.hs);
		if (top->fs_n != golden.fs) FAIL("fs_n rtl=%d golden=%d", top->fs_n, golden.fs);
		if (top->in_padding != golden.padding) FAIL("in_padding rtl=%d golden=%d", top->in_padding, golden.padding);
		if (top->rootp->vdg6847__DOT__pad != golden.pal_count) FAIL("pal_count rtl=%u golden=%u", top->rootp->vdg6847__DOT__pad, golden.pal_count);
		if (!golden.pal_count && top->rootp->vdg6847__DOT__pos != golden.vpos) FAIL("line position rtl=%u golden=%u", top->rootp->vdg6847__DOT__pos, golden.vpos);
		if (top->rootp->vdg6847__DOT__scan != golden.scanline) FAIL("scanline rtl=%u golden=%u", top->rootp->vdg6847__DOT__scan, golden.scanline);
		if (pal && top->rootp->vdg6847__DOT__pal_line != std::min(golden.pal_line, 511u))   // RTL saturates
			FAIL("pal_line rtl=%u golden=%u", top->rootp->vdg6847__DOT__pal_line, golden.pal_line);
		if (top->fs_n && !prev_fs) rctr = golden.ctr_reload;
		prev_fs = top->fs_n;
		int exp_fetch = q > 0;
		if (top->vdg_fetch != exp_fetch) FAIL("vdg_fetch rtl=%d golden=%d (queue %u)", top->vdg_fetch, exp_fetch, q);
		if (q) q--;
		if (top->vdg_fetch) { vdata_next = ram[rctr++ & 0xffff]; vdata_valid = 1; }
		{
			// RTL renderer about to load a byte that XRoar has fetched but
			// the RTL has not strobed yet?
			auto *r = top->rootp;
			bool ract = r->vdg6847__DOT__d_scan >= 38 && r->vdg6847__DOT__d_scan < 230;
			if (ract && r->vdg6847__DOT__beam_pos == ((r->vdg6847__DOT__d_pos - 1) & 1023) &&
			    r->vdg6847__DOT__lborder_remaining == 0 && r->vdg6847__DOT__vram_remaining != 0 &&
			    r->vdg6847__DOT__vram_bit == 0 &&
			    r->vdg6847__DOT__vram_index >= r->vdg6847__DOT__issued &&
			    r->vdg6847__DOT__vram_index < r->vdg6847__DOT__nb)
				FAIL("renderer needs byte %u not yet strobed (deviation case reached)", r->vdg6847__DOT__vram_index);
		}
		top->clk = 1;
		top->eval();
		if ((int)(t / 912) == trace_line || (int)((t - 1) / 912) == trace_line) {
			char buf[256];
			golden_debug(buf, sizeof buf);
			auto *r = top->rootp;
			fprintf(stderr, "%3u gm=%02x gf=%d rf=%d vd=%02x | %s\n      rtl(g-1): beam=%u nb=%u iss=%u vidx=%u vbit=%u vrem=%u g=%02x rm=%u fg=%u bg=%u cssa=%d cssb=%d row=%u\n",
				pos, gmode, golden.nfetch, top->vdg_fetch, top->vdata, buf,
				r->vdg6847__DOT__beam_pos, r->vdg6847__DOT__nb, r->vdg6847__DOT__issued,
				r->vdg6847__DOT__vram_index, r->vdg6847__DOT__vram_bit, r->vdg6847__DOT__vram_remaining,
				r->vdg6847__DOT__vram_g_data, r->vdg6847__DOT__render_mode, r->vdg6847__DOT__fg_colour,
				r->vdg6847__DOT__bg_colour, r->vdg6847__DOT__CSSa, r->vdg6847__DOT__CSSb, r->vdg6847__DOT__row);
		}
		top->soft_reset = 0;
		if (soft) {
			n_soft++;
			if (verbose) fprintf(stderr, "soft reset t=%u pos=%u kind=%u pal_count=%u pal_fall_at=%u hs=%d\n",
			                     t, pos, soft_kind, golden.pal_count, golden.pal_fall_at, golden.hs);
			n_soft_pad += golden.pal_count != 0;
			n_soft_hs += pos < 64;
			golden_soft_reset();
			gmode = 0;
			q = 0;
			line_fetched = 0;
			rctr = golden.ctr_reload;
		}
		rtl_mode = gmode;

		// ---- RTL pixel stream ----
		auto compare = [&](int n) {
			if (glines.empty()) {
				FAIL("RTL line at %u with no golden line", rline.tick);
				return;
			}
			Line &g = glines.front();
			if (g.tick + 2 != rline.tick) FAIL("line tick rtl=%u golden=%u(+2)", rline.tick, g.tick);
			if (g.burst != rline.burst) FAIL("burst rtl=%u golden=%u (line handed at %u)", rline.burst, g.burst, g.tick);
			if (g.fs != rline.fs) FAIL("frame_start rtl=%d golden=%d (line handed at %u)", rline.fs, g.fs, g.tick);
			for (int i = 0; i < n; i++) {
				if (g.d[i] != rline.d[i]) {
					FAIL("pixel[%d] rtl=%u golden=%u (line handed at %u, line %u)", i, rline.d[i], g.d[i], g.tick, g.tick / 912);
					dump_line(g.tick / 912 - 1, g.d, rline.d, i);
					break;
				}
			}
			for (int i = 0; i < n; i++) {
				if (rline.blank[i] != (g.pad || i < 134 || i >= 878)) {
					FAIL("pix_blank[%d]=%d (padding line %d)", i, rline.blank[i], g.pad);
					break;
				}
			}
			n_pad_lines += g.pad;
			n_frames += g.fs;
			glines.pop_front();
			n_lines++;
		};
		if (top->line_start) {
			if (rcollect >= 0) {
				// HS fall re-phased by a soft reset: the line is cut short
				if (!n_soft) FAIL("line_start after %d pixels", rcollect);
				compare(rcollect);
				n_short++;
			}
			if (!top->pix_valid) FAIL("line_start without pix_valid");
			rline.tick = t;
			rline.burst = top->burst;
			rline.fs = top->frame_start;
			rcollect = 0;
		}
		if (rcollect >= 0) {
			rline.blank[rcollect] = top->pix_blank;
			rline.d[rcollect++] = top->pixel;
			if (rcollect == 912) {
				rcollect = -1;
				compare(912);
			}
		}

		// ---- RAM writes, kept away from fetch bursts ----
		if (pos == 500) golden.ctr_reload = new_reload;  // never at an FS edge
		if (pos == 100) {
			for (int i = 0; i < 8; i++) ram[rnd(65536)] = rng();
		}
		if (verbose && pos == 0 && (t / 912) % 1000 == 0)
			fprintf(stderr, "line %u\n", t / 912);
	}
	printf("vdg: T1=%d pal=%d inhibit=%d ce_gaps=%u seed=%u: %llu ticks, %llu lines compared (%llu padding), "
	       "%llu frame starts, %llu fetches, %llu mode changes (%llu skipped), %d mismatches\n",
	       T1, pal, inhibit, ce_gaps, seed, (unsigned long long)nticks, (unsigned long long)n_lines,
	       (unsigned long long)n_pad_lines, (unsigned long long)n_frames, (unsigned long long)n_fetch,
	       (unsigned long long)n_changes, (unsigned long long)n_skipped, errors);
	if (soft_rate)
		printf("     soft resets: %llu (%llu in padding, %llu with HS low), %llu lines cut short, %llu skipped (deviation case)\n",
		       (unsigned long long)n_soft, (unsigned long long)n_soft_pad, (unsigned long long)n_soft_hs,
		       (unsigned long long)n_short, (unsigned long long)n_soft_skip);
	delete top;
	return errors ? 1 : 0;
}
