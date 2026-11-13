// sam6883 unit test: RTL vs XRoar mc6883.c (golden), identical randomised
// stimulus, compared every clock.
//
// usage: Vsam6883 [ticks] [seed]

#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <random>

#include "Vsam6883.h"
#include "Vsam6883___024root.h"
#include "verilated.h"
#include "gm.h"

static Vsam6883 *top;
static std::mt19937_64 rng;
static unsigned rnd(unsigned n) { return (unsigned)(rng() % n); }
static bool chance(double p) { return (rng() >> 11) * (1.0 / 9007199254740992.0) < p; }

static uint64_t clk_count, tick;
static unsigned long errors;

#define FAIL(...) do { \
	fprintf(stderr, "MISMATCH clk %llu tick %llu: ", (unsigned long long)clk_count, (unsigned long long)tick); \
	fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); \
	if (++errors >= 10) exit(1); \
} while (0)

static void check_state(const char *when) {
	gm_state g; gm_get(&g);
	auto *r = top->rootp;
	unsigned rv[9] = { r->sam6883__DOT__b3, r->sam6883__DOT__xdiv2, r->sam6883__DOT__xdiv3,
	                   r->sam6883__DOT__b4, r->sam6883__DOT__ydiv2, r->sam6883__DOT__ydiv3,
	                   r->sam6883__DOT__ydiv4, r->sam6883__DOT__b15, r->sam6883__DOT__vin };
	unsigned gv[9] = { g.b3, g.xdiv2, g.xdiv3, g.b4, g.ydiv2, g.ydiv3, g.ydiv4, g.b15, g.vin };
	static const char *nm[9] = { "B3_0", "XDIV2", "XDIV3", "B4", "YDIV2", "YDIV3", "YDIV4", "B15_5", "inputs" };
	for (int i = 0; i < 9; i++)
		if (rv[i] != gv[i]) FAIL("%s: counter %s rtl %x xroar %x", when, nm[i], rv[i], gv[i]);
}

static void do_clock(void) {
	top->clk = 1; top->eval();
	top->clk = 0; top->eval();
	clk_count++;
}

int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	uint64_t nticks = argc > 1 ? strtoull(argv[1], 0, 0) : 20000000;
	uint64_t seed = argc > 2 ? strtoull(argv[2], 0, 0) : 1;
	rng.seed(seed);
#ifdef IS_785
	gm_init(1);
#else
	gm_init(0);
#endif
	top = new Vsam6883;

	// reset both
	top->clk = 0; top->ce = 1; top->reset = 1; top->hs_n = 1; top->fs_n = 1;
	top->a = top->wa = 0; top->rnw = top->wrnw = 1; top->vdg_fetch = 0;
	top->eval(); do_clock(); top->reset = 0; top->eval();

	unsigned hs = 1, fs = 1;
	uint64_t cycle_next = 0, cycle_end = 0;
	unsigned cyc_n = 16;
	gm_state cur; gm_get(&cur);

	// phase parameters
	uint64_t phase_end = 0;
	double p_reg = 0, p_vbias = 0, p_ce = 1, p_chaos_fetch = 0, p_chaos_sync = 0;
	bool chaos = false, wide32 = true;
	unsigned line_len = 912, frame_lines = 312, hpos = 0, line = 0;

	// statistics
	unsigned long n_cycles = 0, n_len[26] = {0}, n_fetch = 0, n_fast_fetch = 0, n_hs = 0, n_fs = 0,
	              n_regw = 0, n_vw = 0, n_reset = 0, co_w_fetch = 0, co_w_hs = 0, co_fetch_hs = 0,
	              co_hs_fs = 0, co_w_fs = 0;

	while (tick < nticks) {
		if (tick >= phase_end) {
			phase_end = tick + 10000 + rnd(500000);
			p_reg = chance(0.5) ? 0.01 : chance(0.5) ? 0.08 : 0.3;
			p_vbias = chance(0.3) ? 0.9 : 0.4;
			p_ce = chance(0.7) ? 1.0 : 0.6;
			chaos = chance(0.35);
			p_chaos_fetch = chance(0.5) ? 0.06 : 0.3;
			p_chaos_sync = chance(0.5) ? 0.002 : 0.03;
			line_len = chaos ? 100 + rnd(813) : 912;
			frame_lines = chaos ? 20 + rnd(293) : 312;
		}

		// ce=0 clocks: noise on a/rnw/vdg_fetch, nothing must happen
		if (!chance(p_ce)) {
			top->ce = 0;
			top->a = top->wa = rnd(65536); top->rnw = top->wrnw = rnd(2); top->vdg_fetch = rnd(2);
			top->eval();
			if (top->cycle_start || top->e_fall || top->q_fall) FAIL("strobe with ce=0");
			do_clock();
			check_state("ce=0");
			continue;
		}
		top->ce = 1;

		// occasional reset, at a cycle boundary
		if (tick == cycle_next && chance(2e-5)) {
			top->reset = 1; top->vdg_fetch = 0;
			top->eval();
			gm_reset();
			do_clock();
			top->reset = 0;
			check_state("reset");
			n_reset++;
			tick++;
			cycle_next = tick;
			continue;
		}

		// --- syncs and fetch for this tick
		unsigned nhs = hs, nfs = fs;
		bool fetch;
		if (!chaos) {
			nhs = hpos >= 64;
			if (hpos == 0) nfs = !(line >= 230);
			if (hpos == 0 && (line == 0 || line == 38)) wide32 = chance(0.7);
			if (hpos == 0 && line >= 38 && line < 230 && chance(0.05)) wide32 = !wide32;  // mid-frame mode change
			fetch = false;
			if (line >= 38 && line < 230) {
				if (wide32) fetch = hpos >= 184 && hpos < 184 + 16 * 42 && (hpos - 184) % 16 == 0;
				else        fetch = hpos >= 200 && hpos < 200 + 32 * 22 && (hpos - 200) % 32 == 0;
			}
			if (++hpos == line_len) { hpos = 0; if (++line == frame_lines) line = 0; }
		} else {
			if (++hpos >= line_len) { hpos = 0; nhs = 0; if (++line >= frame_lines) { line = 0; nfs = 1; } else if (line == frame_lines * 3 / 4) nfs = 0; }
			else if (hpos == 64) nhs = 1;
			if (chance(p_chaos_sync)) nhs = !nhs;
			if (chance(p_chaos_sync / 4)) nfs = !nfs;
			fetch = chance(p_chaos_fetch);
		}
		top->hs_n = nhs; top->fs_n = nfs; top->vdg_fetch = fetch;

		// --- CPU bus
		bool start = (tick == cycle_next);
		bool regw = false;
		if (start) {
			unsigned A, RnW;
			if (chance(p_reg)) {
				A = 0xffc0 | (chance(p_vbias) ? rnd(6) : rnd(32));
				RnW = chance(0.05);
			} else if (chance(0.15)) {
				A = 0xff00 | rnd(256); RnW = rnd(2);
			} else {
				A = rnd(65536); RnW = rnd(2);
			}
			// keep the machine out of fast mode much of the time
			if (!RnW && (A & 0xfffe) == 0xffd8 && (A & 1) && chance(0.5)) A &= ~1u;
			top->a = top->wa = A; top->rnw = top->wrnw = RnW;
			regw = !RnW && (A & 0xffe0) == 0xffc0;
			if (regw) { n_regw++; if ((A & 0x1f) < 6) n_vw++; }
			cyc_n = gm_mem_cycle(RnW, A);
			gm_get(&cur);
			cycle_end = tick + cyc_n - 1;
			cycle_next = tick + cyc_n;
			n_cycles++; n_len[cyc_n]++;
		} else if (chance(0.3)) {
			top->a = top->wa = rnd(65536); top->rnw = top->wrnw = rnd(2);     // a ignored mid-cycle
		}
		if (fetch) {
			gm_fetch();
			n_fetch++;
		}
		bool hs_fall = hs && !nhs, fs_rise = !fs && nfs;
		if (nhs != hs) { gm_hsync(nhs); if (!nhs) n_hs++; }
		if (nfs != fs) { gm_fsync(nfs); if (nfs) n_fs++; }
		hs = nhs; fs = nfs;
		co_w_fetch += regw && fetch; co_w_hs += regw && hs_fall; co_fetch_hs += fetch && hs_fall;
		co_hs_fs += hs_fall && fs_rise; co_w_fs += regw && fs_rise;

		top->eval();
		gm_state g; gm_get(&g);
		if (fetch && (g.reg & 0x1000)) n_fast_fetch++;

		// --- compare combinational outputs in this tick
		if (top->cycle_start != start) FAIL("cycle_start rtl %d expected %d", top->cycle_start, start);
		if (top->e_fall != (tick == cycle_end)) FAIL("e_fall rtl %d expected %d (n=%u)", top->e_fall, tick == cycle_end, cyc_n);
		unsigned qlead = cyc_n == 8 ? 2 : 4;
		if (top->q_fall != (tick == cycle_end - qlead)) FAIL("q_fall rtl %d", top->q_fall);
		uint64_t p = tick - (cycle_end + 1 - cyc_n);
		unsigned half = cyc_n == 8 ? 4 : 8;
		if (top->e != (p >= cyc_n - half)) FAIL("E waveform pos %llu", (unsigned long long)p);
		if (top->q != (p + qlead + half >= cyc_n && p + qlead < cyc_n)) FAIL("Q waveform pos %llu", (unsigned long long)p);
		if (top->s != cur.S) FAIL("S rtl %u xroar %u", top->s, cur.S);
		if (top->ram_we_n != cur.nWE) FAIL("nWE rtl %u xroar %u", top->ram_we_n, cur.nWE);
		if (top->ras0 != cur.RAS0) FAIL("RAS0 rtl %u xroar %u", top->ras0, cur.RAS0);
		if (top->ras1 != cur.RAS1) FAIL("RAS1 rtl %u xroar %u", top->ras1, cur.RAS1);
		if (top->zrow != cur.Zrow || top->zcol != cur.Zcol)
			FAIL("Z rtl %02x/%02x xroar %02x/%02x (a %04x cr %04x)", top->zrow, top->zcol, cur.Zrow, cur.Zcol, top->a, g.reg);
		if (top->cr != g.reg) FAIL("CR rtl %04x xroar %04x", top->cr, g.reg);
		if (fetch && (top->vrow != g.Vrow || top->vcol != g.Vcol))
			FAIL("V rtl %02x/%02x xroar %02x/%02x", top->vrow, top->vcol, g.Vrow, g.Vcol);

		do_clock();
		check_state("after tick");
		tick++;
	}

	printf("seed %llu: %llu ticks, %llu clocks, %lu CPU cycles, %lu errors\n",
	       (unsigned long long)seed, (unsigned long long)tick, (unsigned long long)clk_count, n_cycles, errors);
	printf("  cycle lengths: 8:%lu 15:%lu 16:%lu 17:%lu 25:%lu\n", n_len[8], n_len[15], n_len[16], n_len[17], n_len[25]);
	printf("  reg writes %lu (V %lu), fetches %lu (fast-rate %lu), HS falls %lu, FS rises %lu, resets %lu\n",
	       n_regw, n_vw, n_fetch, n_fast_fetch, n_hs, n_fs, n_reset);
	printf("  same-tick: write+fetch %lu, write+HS %lu, write+FS %lu, fetch+HS %lu, HS+FS %lu\n",
	       co_w_fetch, co_w_hs, co_w_fs, co_fetch_hs, co_hs_fs);
	printf("  glitch paths (taken: no count / count):\n");
	for (int i = 0; i < GL_N; i++)
		printf("    %-28s %9lu / %lu\n", gm_glitch_name[i], gm_glitch[i][0], gm_glitch[i][1]);
	static const char *cn[3] = { "CLRN", "CLR3", "CLR4" };
	printf("  HS clears (plain / with carry):");
	for (int i = 0; i < 3; i++) printf(" %s %lu/%lu", cn[i], gm_clr[i][0], gm_clr[i][1]);
	printf("\n");
	bool cov = true;
	for (int i = 0; i < GL_N; i++) cov &= gm_glitch[i][0] && gm_glitch[i][1];
	for (int i = 0; i < 3; i++) cov &= gm_clr[i][0] > 0;
	cov &= gm_clr[1][1] && gm_clr[2][1] && n_len[8] && n_len[15] && n_len[16] && n_len[17] && n_len[25];
	cov &= co_w_fetch && co_w_hs && co_fetch_hs && co_hs_fs && n_fast_fetch && n_reset;
	printf("  coverage %s\n", cov ? "complete" : "INCOMPLETE");
	delete top;
	return errors || !cov ? 1 : 0;
}
