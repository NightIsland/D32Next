// D32Next sim/hdmi: rtl/board/hdmi_tx.v against an independent HDMI sink model.
//
// Drives the board's 864 x 624 timing (hsync hc 12..75, de hc 144..863 on
// vc 48..623, vsync vc 5..9; ks3_board.v), random RGB and an audio ramp, and
// decodes the three TMDS symbol streams as a sink would:
//   * every symbol must be legal for its period (control codes, preambles of
//     exactly 8, guard bands of exactly 2, TERC4 in data islands, 8b/10b video);
//   * video: the recovered RGB equals the input, pixel for pixel, at a fixed
//     latency; HSYNC/VSYNC recovered from control codes and TERC4 equal the
//     input at every blanking clk; 8b/10b running disparity stays bounded;
//   * data islands: 32-clk packets, channel 0 bit 3 low on each packet's first
//     clk; header and subpacket BCH parity checked by polynomial division
//     (g = x^8 + x^7 + x^6 + 1, first transmitted bit = highest degree);
//   * packet contents: ACR (N, CTS), AVI and Audio InfoFrames (checksums,
//     fields), audio sample packets (sample values against the input sampled
//     at the transmitter's sample clock, which is checked against N/CTS:
//     128 * fs * CTS = f_pix * N; IEC 60958 parity, channel status, B flags).
//   tb [--frames N]
#include "Vhdmi_tx.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>

static int fails = 0;
#define FAIL(...) do { if (fails++ < 30) { printf("FAIL: " __VA_ARGS__); printf("\n"); } } while (0)

static const uint32_t N = 6144, CTS = 26941;
static const double F_PIX = 511875000.0 / 19.0;   // 28.4375 MHz * 18/19

static int ctl_dec(int s) {          // {C1,C0} or -1
	switch (s) {
	case 0x354: return 0; case 0x0ab: return 1; case 0x154: return 2; case 0x2ab: return 3;
	}
	return -1;
}
static const int TERC4[16] = { 0x29c, 0x263, 0x2e4, 0x2e2, 0x171, 0x11e, 0x18e, 0x13c,
                               0x2cc, 0x139, 0x19c, 0x2c6, 0x28e, 0x271, 0x163, 0x2c3 };
static int terc4_dec(int s) { for (int i = 0; i < 16; i++) if (TERC4[i] == s) return i; return -1; }
static const int GB_VID_02 = 0x2cc, GB_VID_1 = 0x133, GB_DI = 0x133;

static int tmds_dec(int s) {         // 8b/10b data, from q_out alone
	int x = s & 0xff;
	if (s & 0x200) x ^= 0xff;
	int d = x & 1;
	for (int i = 1; i < 8; i++) {
		int b = ((x >> i) ^ (x >> (i - 1))) & 1;
		if (!(s & 0x100)) b ^= 1;
		d |= b << i;
	}
	return d;
}

// BCH check by long division: bits in transmission order, first = highest degree
static bool bch_ok(const std::vector<int> &bits) {
	std::vector<int> r(bits);
	const int g[9] = { 1, 1, 1, 0, 0, 0, 0, 0, 1 };   // x^8 + x^7 + x^6 + 1, high degree first
	for (size_t i = 0; i + 8 < r.size(); i++)
		if (r[i]) for (int j = 0; j < 9; j++) r[i + j] ^= g[j];
	for (size_t i = r.size() - 8; i < r.size(); i++) if (r[i]) return false;
	return true;
}

struct In { int de, hs, vs, r, g, b; };

int main(int argc, char **argv) {
	int frames = 3;
	for (int i = 1; i < argc; i++)
		if (!strcmp(argv[i], "--frames")) frames = atoi(argv[++i]);
	Verilated::commandArgs(argc, argv);
	Vhdmi_tx *t = new Vhdmi_tx;

	const int LAT = 10;              // input clk -> symbol clk (input register + 9-clk delay + output register)
	std::deque<In> hist;
	std::deque<std::pair<int, int>> samples;   // expected audio samples (L, R)
	uint64_t acc = 0, nsamp = 0;
	uint32_t lcg = 12345;

	// sink state
	int pre_v = 0, pre_d = 0, gb = 0, period = 0;   // period: 0 ctl, 1 video, 2 island
	int island_clk = 0, nisl = 0;
	std::vector<int> hdr, sp[4];
	long npk[256] = {0}, vid_px = 0, sync_ck = 0, isl_ck = 0, aud_ok = 0;
	int disp[3] = {0, 0, 0}, maxdisp = 0, frame_no = 0, fcount = 0;
	long avi_in_frame = 0, aif_in_frame = 0, vs_falls = 0;
	int prev_vs = 1;
	long acr_last = -1, acr_gap_max = 0;

	long total = (long)frames * 864 * 624 + 2000;
	for (long clk = 0; clk < total; clk++) {
		int hc = clk % 864, vc = (clk / 864) % 624;
		In in;
		in.de = hc >= 144 && vc >= 48;
		in.hs = !(hc >= 12 && hc < 76);
		in.vs = !(vc >= 5 && vc < 10);
		lcg = lcg * 1103515245 + 12345;
		in.r = (lcg >> 8) & 255; in.g = (lcg >> 16) & 255; in.b = (lcg >> 24) & 255;
		t->de = in.de; t->hs_n = in.hs; t->vs_n = in.vs; t->r = in.r; t->g = in.g; t->b = in.b;
		uint16_t al = (uint16_t)(clk / 700 * 37), ar = (uint16_t)~(clk / 900 * 11);
		t->audio_l = al; t->audio_r = ar; t->audio_en = 1;
		// the transmitter's sample clock: a sample every 128*CTS/N clks
		acc += N;
		if (acc >= 128ull * CTS) { acc -= 128ull * CTS; samples.push_back({al, ar}); nsamp++; }
		t->clk = 0; t->eval(); t->clk = 1; t->eval();
		hist.push_back(in);
		if ((long)hist.size() <= LAT) continue;
		In ref = hist.front(); hist.pop_front();
		int s0 = t->tmds0, s1 = t->tmds1, s2 = t->tmds2;
		int c0 = ctl_dec(s0), c1 = ctl_dec(s1), c2 = ctl_dec(s2);
		if (!ref.vs && prev_vs) {
			vs_falls++;
			if (vs_falls > 1) {
				if (avi_in_frame != 1) FAIL("frame %ld: %ld AVI InfoFrames", vs_falls - 1, avi_in_frame);
				if (aif_in_frame != 1) FAIL("frame %ld: %ld Audio InfoFrames", vs_falls - 1, aif_in_frame);
			}
			avi_in_frame = aif_in_frame = 0;
		}
		prev_vs = ref.vs;

		if (period == 1) {           // video data until a control code
			if (c0 >= 0 && c1 >= 0 && c2 >= 0) period = 0;
			else {
				if (!ref.de) FAIL("clk %ld: video symbol outside de", clk);
				int r = tmds_dec(s2), g = tmds_dec(s1), b = tmds_dec(s0);
				if (r != ref.r || g != ref.g || b != ref.b)
					FAIL("clk %ld: pixel %02x%02x%02x want %02x%02x%02x", clk, r, g, b, ref.r, ref.g, ref.b);
				vid_px++;
				int ss[3] = { s0, s1, s2 };
				for (int k = 0; k < 3; k++) {
					disp[k] += 2 * __builtin_popcount(ss[k]) - 10;
					if (abs(disp[k]) > maxdisp) maxdisp = abs(disp[k]);
				}
				continue;
			}
		}
		if (ref.de) FAIL("clk %ld: de but no video symbol", clk);
		disp[0] = disp[1] = disp[2] = 0;
		if (period == 2) {           // data island: TERC4 on all channels
			int d0 = terc4_dec(s0), d1 = terc4_dec(s1), d2 = terc4_dec(s2);
			if (d0 < 0) FAIL("clk %ld: island ch0 not TERC4", clk);
			if ((d0 & 1) != ref.hs || ((d0 >> 1) & 1) != ref.vs) FAIL("clk %ld: island syncs", clk);
			isl_ck++;
			if (s1 == GB_DI && s2 == GB_DI) {   // trailing guard band
				if ((d0 & 12) != 12) FAIL("clk %ld: guard band ch0 %x", clk, d0);
				if (island_clk % 32) FAIL("clk %ld: island ends inside a packet", clk);
				if (++gb == 2) { period = 0; gb = 0; }
				continue;
			}
			if (gb) FAIL("clk %ld: data after a guard band", clk);
			if (d1 < 0 || d2 < 0) FAIL("clk %ld: island ch1/2 not TERC4", clk);
			int c = island_clk % 32;
			if (((d0 >> 3) & 1) != (c != 0)) FAIL("clk %ld: ch0 bit 3 = %d at packet clk %d", clk, (d0 >> 3) & 1, c);
			if (c == 0) { hdr.clear(); for (auto &v : sp) v.clear(); }
			hdr.push_back((d0 >> 2) & 1);
			for (int k = 0; k < 4; k++) { sp[k].push_back((d1 >> k) & 1); sp[k].push_back((d2 >> k) & 1); }
			island_clk++;
			if (c == 31) {           // packet complete
				if (!bch_ok(hdr)) FAIL("clk %ld: header BCH", clk);
				for (int k = 0; k < 4; k++) if (!bch_ok(sp[k])) FAIL("clk %ld: subpacket %d BCH", clk, k);
				uint8_t hb[3] = {0, 0, 0}, sb[4][7];
				for (int i = 0; i < 24; i++) hb[i / 8] |= hdr[i] << (i % 8);
				for (int k = 0; k < 4; k++) {
					memset(sb[k], 0, 7);
					for (int i = 0; i < 56; i++) sb[k][i / 8] |= sp[k][i] << (i % 8);
				}
				npk[hb[0]]++;
				if (hb[0] == 0x00) {
					for (int k = 0; k < 4; k++) for (int i = 0; i < 7; i++) if (sb[k][i]) FAIL("null packet data");
				} else if (hb[0] == 0x01) {   // ACR
					for (int k = 0; k < 4; k++) {
						uint32_t cts = (sb[k][1] & 15) << 16 | sb[k][2] << 8 | sb[k][3];
						uint32_t n = (sb[k][4] & 15) << 16 | sb[k][5] << 8 | sb[k][6];
						if (cts != CTS || n != N || sb[k][0]) FAIL("ACR subpacket %d: N %u CTS %u", k, n, cts);
					}
					if (acr_last >= 0 && clk - acr_last > acr_gap_max) acr_gap_max = clk - acr_last;
					acr_last = clk;
				} else if (hb[0] == 0x82 || hb[0] == 0x84) {   // InfoFrames
					int len = hb[2], sum = hb[0] + hb[1] + hb[2];
					uint8_t pb[28];
					for (int i = 0; i < 28; i++) pb[i] = sb[i / 7][i % 7];
					for (int i = 0; i <= len; i++) sum += pb[i];
					if (sum & 255) FAIL("InfoFrame %02x checksum", hb[0]);
					if (hb[0] == 0x82) {
						avi_in_frame++;
						if (hb[1] != 2 || len != 13) FAIL("AVI version/length");
						if (pb[1] != 0x10 || pb[2] != 0x18 || pb[3] != 0x08 || pb[4] != 17 || pb[5])
							FAIL("AVI fields %02x %02x %02x VIC %d", pb[1], pb[2], pb[3], pb[4]);
					} else {
						aif_in_frame++;
						if (hb[1] != 1 || len != 10 || pb[1] != 0x01 || pb[2] || pb[3] || pb[4] || pb[5])
							FAIL("Audio InfoFrame fields");
					}
				} else if (hb[0] == 0x02) {   // audio samples
					int pres = hb[1] & 15, blk = hb[2] >> 4;
					if ((hb[1] & 0xf0) || (hb[2] & 15)) FAIL("audio header layout/flat %02x %02x", hb[1], hb[2]);
					if (pres != 1 && pres != 3 && pres != 7 && pres != 15) FAIL("sample_present %x", pres);
					for (int k = 0; k < 4; k++) {
						if (!(pres >> k & 1)) {
							for (int i = 0; i < 7; i++) if (sb[k][i]) FAIL("unused subpacket data");
							continue;
						}
						int l = sb[k][1] | sb[k][2] << 8, r = sb[k][4] | sb[k][5] << 8;
						if (sb[k][0] || sb[k][3]) FAIL("24-bit words: low bytes not 0");
						if (samples.empty()) { FAIL("sample with none expected"); continue; }
						if (l != samples.front().first || r != samples.front().second)
							FAIL("sample %ld: %04x %04x want %04x %04x", aud_ok, l, r, samples.front().first, samples.front().second);
						samples.pop_front();
						int fl = sb[k][6];
						int vl = fl & 1, ul = fl >> 1 & 1, cl = fl >> 2 & 1, pl = fl >> 3 & 1;
						int vr = fl >> 4 & 1, ur = fl >> 5 & 1, cr = fl >> 6 & 1, pr = fl >> 7 & 1;
						if (vl || vr || ul || ur) FAIL("V/U bits");
						if (cl != (fcount == 25) || cr != cl) FAIL("channel status at frame %d", fcount);
						if (((__builtin_popcount(l) + cl + pl) & 1) || ((__builtin_popcount(r) + cr + pr) & 1)) FAIL("parity");
						if ((blk >> k & 1) != (fcount == 0)) FAIL("B flag at frame %d", fcount);
						fcount = (fcount + 1) % 192;
						aud_ok++;
					}
				} else FAIL("packet type %02x", hb[0]);
			}
			continue;
		}
		// control period, preambles, guard bands
		if (gb) {                    // second video guard band clk
			if (s0 != GB_VID_02 || s1 != GB_VID_1 || s2 != GB_VID_02) FAIL("clk %ld: video guard band", clk);
			gb = 0; period = 1; continue;
		}
		if (s0 == GB_VID_02 && s1 == GB_VID_1 && s2 == GB_VID_02) {
			if (pre_v != 8) FAIL("clk %ld: video guard band after %d preamble clks", clk, pre_v);
			pre_v = pre_d = 0; gb = 1; continue;
		}
		if (s1 == GB_DI && s2 == GB_DI) {   // leading island guard band
			int d0 = terc4_dec(s0);
			if (d0 < 0 || (d0 & 12) != 12 || (d0 & 1) != ref.hs || (d0 >> 1 & 1) != ref.vs) FAIL("clk %ld: island guard ch0", clk);
			if (pre_d == 8) { pre_d = 9; continue; }
			if (pre_d == 9) { pre_d = 0; period = 2; island_clk = 0; nisl++; continue; }
			FAIL("clk %ld: island guard band after %d preamble clks", clk, pre_d);
			continue;
		}
		if (c0 < 0 || c1 < 0 || c2 < 0) { FAIL("clk %ld: illegal control symbol %03x %03x %03x", clk, s0, s1, s2); continue; }
		if ((c0 & 1) != ref.hs || (c0 >> 1) != ref.vs) FAIL("clk %ld: control syncs", clk);
		sync_ck++;
		if (c1 == 1 && c2 == 0) { pre_v++; pre_d = 0; }
		else if (c1 == 1 && c2 == 1) { pre_d++; pre_v = 0; }
		else if (c1 == 0 && c2 == 0) { pre_v = pre_d = 0; }
		else FAIL("clk %ld: CTL %d %d", clk, c1, c2);
		if (pre_v > 8 || pre_d > 8) FAIL("clk %ld: preamble longer than 8", clk);
	}
	(void)frame_no;
	double fs = F_PIX * N / (128.0 * CTS);
	printf("video: %ld pixels decoded and compared with the input (latency %d clks), max |disparity| %d\n", vid_px, LAT, maxdisp);
	printf("syncs: %ld control + %ld data island clks checked\n", sync_ck, isl_ck);
	printf("islands: %d; packets: %ld audio, %ld ACR (max gap %ld clks = %.2f ms), %ld AVI, %ld AIF, %ld null; BCH and checksums checked\n",
	       nisl, npk[2], npk[1], acr_gap_max, acr_gap_max / F_PIX * 1e3, npk[0x82], npk[0x84], npk[0]);
	printf("audio: %ld samples sent, %ld decoded equal, %zu queued at the end; N=%u CTS=%u: fs = f_pix*N/(128*CTS) = %.3f Hz\n",
	       (long)nsamp, aud_ok, samples.size(), N, CTS, fs);
	if (samples.size() > 4) FAIL("%zu samples not sent", samples.size());
	if (maxdisp > 20) FAIL("disparity %d", maxdisp);
	if (npk[0x82] < frames - 1 || npk[2] == 0 || npk[1] == 0) FAIL("missing packet types");
	if (acr_gap_max / F_PIX > 0.0011) FAIL("ACR packets too sparse");
	printf("RESULT: %s\n", fails ? "FAIL" : "PASS");
	delete t;
	return fails ? 1 : 0;
}
