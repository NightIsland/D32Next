// sim/board make dac: rtl/board/sd_dac.v (W = 12, as ks3_top) against a C
// model of the XAPP154 first-order delta-sigma DAC the board used before
// (14-bit sigma latch, reset 2^12, output = last latch MSB), bit for bit, every
// clk: reset, every constant level (and its pulse count over 4096 clks), a
// full-scale square wave, a sine and random samples, with resets in between.
#include "Vsd_dac.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>

int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	Vsd_dac *top = new Vsd_dac;
	unsigned sigma = 0, out = 0;   // model state
	long clks = 0, fails = 0;
	auto clock = [&](int reset, unsigned din) {
		top->reset = reset; top->din = din;
		top->clk = 0; top->eval(); top->clk = 1; top->eval();
		if (reset) { sigma = 1u << 12; out = 0; }
		else {
			unsigned msb = sigma >> 13 & 1;
			out = msb;
			sigma = (din + (msb ? 0x3000u : 0u) + sigma) & 0x3fff;
		}
		clks++;
		if (top->dout != out && fails++ < 5)
			printf("dac: clk %ld din %u: dout %d, model %u\n", clks, din, top->dout, out);
		return out;
	};
	clock(1, 0); clock(1, 0);
	for (unsigned l = 0; l < 4096; l++) {          // constant levels
		for (int i = 0; i < 64; i++) clock(0, l);
		unsigned ones = 0;
		for (int i = 0; i < 4096; i++) ones += clock(0, l);
		if ((ones > l + 1 || ones + 1 < l) && fails++ < 5) printf("dac: level %u: %u ones in 4096\n", l, ones);
	}
	clock(1, 0);
	for (int i = 0; i < 1000000; i++) clock(0, (i >> 7 & 1) ? 4095 : 0);
	clock(1, 0);
	for (int i = 0; i < 2000000; i++) clock(0, (unsigned)lrint(2047.5 + 2047.5 * sin(i * 2e-4)));
	clock(1, 0);
	srand(1);
	for (int i = 0; i < 4000000; i++) clock(i % 999983 == 0, rand() & 4095);
	printf("dac: %ld clks, %s\n", clks, fails ? "FAIL" : "PASS (bit-identical to the XAPP154 model)");
	delete top;
	return fails != 0;
}
