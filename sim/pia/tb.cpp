// Randomised lockstep test: rtl/pia6821.v against XRoar's mc6821.c.
// usage: Vpia6821 [ticks] [seed]
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include "Vpia6821.h"
#include "Vpia6821___024root.h"
#include "verilated.h"
#include "golden.h"

static uint64_t rs_state;
static uint32_t rnd() {
	rs_state ^= rs_state << 13; rs_state ^= rs_state >> 7; rs_state ^= rs_state << 17;
	return (uint32_t)(rs_state >> 16);
}
static bool chance(uint32_t n) { return n && rnd() % n == 0; }

static Vpia6821 *t;
static uint64_t tick, errors;

#define CHK(name, hw, gd) do { int h_ = (hw), g_ = (gd); if (h_ != g_) { \
	if (errors < 20) printf("tick %llu: %s hw=%02x xroar=%02x\n", (unsigned long long)tick, name, h_, g_); \
	errors++; } } while (0)

int main(int argc, char **argv) {
	uint64_t nticks = argc > 1 ? strtoull(argv[1], 0, 0) : 10000000;
	uint64_t seed = argc > 2 ? strtoull(argv[2], 0, 0) : 1;
	rs_state = seed * 0x9E3779B97F4A7C15ull + 1;
	Verilated::commandArgs(1, argv);
	t = new Vpia6821;
	g_init();

	struct g_in in = {};
	in.ca2_in_sink = 1; in.cb2_in_sink = 1;
	in.pa_in_sink = 0xff; in.pb_in_sink = 0xff;
	uint32_t p_acc = 12, p_c1 = 16, p_c2 = 64, p_ce0 = 0;
	uint64_t n_acc = 0, n_rd = 0, n_wr = 0, n_reset = 0, n_cr_cfg[64] = {};
	int reset_hold = 0;

	t->clk = 0; t->ce = 1; t->eval();
	for (tick = 0; tick < nticks; ) {
		if (rnd() % 2048 == 0) {   // new stimulus regime
			static const uint32_t pa[] = { 1, 2, 4, 12, 40 };
			static const uint32_t pc1[] = { 2, 8, 16, 100, 1000, 0 };
			static const uint32_t pc2[] = { 4, 16, 64, 1000, 0 };
			static const uint32_t pce[] = { 0, 0, 0, 2, 5 };
			p_acc = pa[rnd() % 5]; p_c1 = pc1[rnd() % 6]; p_c2 = pc2[rnd() % 5]; p_ce0 = pce[rnd() % 5];
		}
		bool ce = !chance(p_ce0);
		if (reset_hold) reset_hold--;
		else if (chance(200000)) { reset_hold = rnd() % 3; n_reset++; }
		in.reset = reset_hold != 0 || (chance(200000));
		in.access = chance(p_acc);
		in.rnw = rnd() & 1;
		in.rs = rnd() & 3;
		in.din = rnd() & 0xff;
		if (chance(4)) in.din = (in.din & ~0x3f) | ((rnd() & 1) ? 0x24 : 0x2c) | (in.din & 3);  // strobe modes, PR selected
		in.pa_in_sink = rnd() & 0xff;
		if (chance(2)) in.pa_in_sink |= rnd() & 0xff;
		in.pb_in_source = rnd() & 0xff;
		in.pb_in_sink = rnd() & 0xff | (rnd() & 0xff);
		if (chance(p_c1)) in.ca1 ^= 1;
		if (chance(p_c1)) in.cb1 ^= 1;
		if (chance(p_c2)) in.ca2_in_sink ^= 1;
		if (chance(p_c2 * 2)) in.cb2_in_source ^= 1;
		if (chance(p_c2 * 2)) in.cb2_in_sink ^= 1;

		t->ce = ce; t->reset = in.reset; t->access = in.access; t->rnw = in.rnw;
		t->rs = in.rs; t->din = in.din;
		t->pa_in_sink = in.pa_in_sink; t->pb_in_source = in.pb_in_source; t->pb_in_sink = in.pb_in_sink;
		t->ca1 = in.ca1; t->cb1 = in.cb1; t->ca2_in_sink = in.ca2_in_sink;
		t->cb2_in_source = in.cb2_in_source; t->cb2_in_sink = in.cb2_in_sink;
		t->clk = 0; t->eval();

		if (!ce) {
			// no state change allowed; golden model does not advance
			uint8_t s0 = t->cra, s1 = t->crb, s2 = t->pb_out_sink, s3 = t->ca2_out_sink;
			t->clk = 1; t->eval();
			CHK("ce0 cra", t->cra, s0); CHK("ce0 crb", t->crb, s1);
			CHK("ce0 pb_out_sink", t->pb_out_sink, s2); CHK("ce0 ca2", t->ca2_out_sink, s3);
			CHK("ce0 strobes", t->pa_postwrite | t->pb_postwrite | t->ca_postwrite | t->cb_postwrite, 0);
			continue;
		}

		struct g_out g;
		g_tick(&in, &g);
		if (in.access && !in.reset) {
			n_acc++;
			if (in.rnw) n_rd++; else n_wr++;
			if (in.rs & 1) n_cr_cfg[(in.rs & 2 ? g.crb : g.cra) & 0x3f]++;
		}
		// combinational, before the edge
		CHK("irqa", t->irqa, g.irqa);
		CHK("irqb", t->irqb, g.irqb);
		if (g.dout >= 0) CHK("dout", t->dout, g.dout);
		CHK("pa_preread", t->pa_preread && !in.reset, g.pa_pre);
		CHK("pb_preread", t->pb_preread && !in.reset, g.pb_pre);

		t->clk = 1; t->eval();
		CHK("pa_out_sink", t->pa_out_sink, g.pa_out_sink);
		CHK("pb_out_source", t->pb_out_source, g.pb_out_source);
		CHK("pb_out_sink", t->pb_out_sink, g.pb_out_sink);
		CHK("ca2_out_sink", t->ca2_out_sink, g.ca2_out_sink);
		CHK("cb2_out_source", t->cb2_out_source, g.cb2_out_source);
		CHK("cb2_out_sink", t->cb2_out_sink, g.cb2_out_sink);
		CHK("ddra", t->ddra, g.ddra); CHK("ora", t->ora, g.ora); CHK("cra", t->cra, g.cra);
		CHK("ddrb", t->ddrb, g.ddrb); CHK("orb", t->orb, g.orb); CHK("crb", t->crb, g.crb);
		CHK("irqa_post", t->rootp->pia6821__DOT__side_a__DOT__irq_r, g.irqa_post);
		CHK("irqb_post", t->rootp->pia6821__DOT__side_b__DOT__irq_r, g.irqb_post);
		CHK("pa_postwrite", t->pa_postwrite, g.pa_post);
		CHK("pb_postwrite", t->pb_postwrite, g.pb_post);
		CHK("ca_postwrite", t->ca_postwrite, g.ca_post);
		CHK("cb_postwrite", t->cb_postwrite, g.cb_post);
		tick++;
		if (errors >= 20) break;
	}
	int cfgs = 0;
	for (int i = 0; i < 64; i++) cfgs += n_cr_cfg[i] != 0;
	printf("seed %llu: %llu ticks, %llu accesses (%llu rd, %llu wr), %llu resets, %d/64 CR configs accessed\n",
	       (unsigned long long)seed, (unsigned long long)tick, (unsigned long long)n_acc,
	       (unsigned long long)n_rd, (unsigned long long)n_wr, (unsigned long long)n_reset, cfgs);
	printf("  coverage: irq-delay fires %lu, strobes %lu, E restores %lu, Cx1 restores %lu, flagged CR reads %lu\n",
	       g_cov.irq_delay, g_cov.strobe, g_cov.restore, g_cov.cx1_restore, g_cov.flag_reads);
	printf(errors ? "FAIL: %llu mismatches\n" : "PASS\n", (unsigned long long)errors);
	delete t;
	return errors ? 1 : 0;
}
