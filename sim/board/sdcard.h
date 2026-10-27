// sdcard.h - behavioural SD card, SPI mode, for sim/board (D32Next, GPLv3).
// Backed by an image file held in memory (written back by save()).  SDHC v2
// (block addressing, CCS = 1) or SDSC v1 (byte addressing: CMD8 illegal, no
// CCS) for the driver's two paths.  Commands: CMD0, CMD8, CMD9 (not
// supported: illegal), CMD13, CMD16, CMD17, CMD24, CMD55, ACMD41 (ready on the
// third call), CMD58; anything else answers "illegal command".  Command CRCs
// are checked for CMD0 and CMD8 (the only ones SPI mode checks by default);
// data CRCs are ignored.  Timing: SPI mode 0, MOSI sampled at the SCLK rising
// edge, MISO changed at the falling edge (bit 7 of a byte at the falling edge
// that ends the previous byte); R1 comes one byte after the command, read data
// two bytes after R1, writes stay busy for 3 bytes.
#pragma once
#include <cstdint>
#include <cstdio>
#include <deque>
#include <string>
#include <vector>

struct SdCard {
	std::vector<uint8_t> img;
	std::string fn;
	bool sdhc = true, present = false;
	int cs_prev = 1, clk_prev = 0, miso = 1;
	uint8_t rx = 0, tx = 0xff; int nbits = 0;
	std::deque<uint8_t> q;                 // bytes to send
	uint8_t cmd[6]; int ncmd = 0;
	bool idle = true, app = false;
	int acmd41 = 0;
	// write data phase: 0 none, 1 waiting for the token, 2 data
	int wst = 0, wn = 0; uint32_t wblk = 0;
	long reads = 0, writes = 0, bad_crc = 0;

	bool load(const std::string &f, bool hc) {
		FILE *fp = fopen(f.c_str(), "rb");
		if (!fp) { perror(f.c_str()); return false; }
		fseek(fp, 0, SEEK_END); img.resize(ftell(fp)); fseek(fp, 0, SEEK_SET);
		if (fread(img.data(), 1, img.size(), fp) != img.size()) { fclose(fp); return false; }
		fclose(fp);
		fn = f; sdhc = hc; present = true;
		return true;
	}
	void save() {
		if (!present || !writes) return;
		FILE *fp = fopen(fn.c_str(), "wb");
		fwrite(img.data(), 1, img.size(), fp); fclose(fp);
	}
	static uint8_t crc7(const uint8_t *d, int n) {
		uint8_t c = 0;
		for (int i = 0; i < n; i++)
			for (int b = 7; b >= 0; b--) {
				int x = ((d[i] >> b) & 1) ^ ((c >> 6) & 1);
				c = (c << 1) & 0x7f;
				if (x) c ^= 0x09;
			}
		return (c << 1) | 1;
	}
	void r1(uint8_t v) { q.push_back(0xff); q.push_back(v); }
	void command() {
		int c = cmd[0] & 0x3f;
		uint32_t arg = (uint32_t)cmd[1] << 24 | cmd[2] << 16 | cmd[3] << 8 | cmd[4];
		bool a = app; app = false;
		q.clear();
		if ((c == 0 || c == 8) && crc7(cmd, 5) != cmd[5]) { bad_crc++; r1(0x08 | idle); return; }
		uint8_t ill = 0x04 | (idle ? 1 : 0);
		if (a && c == 41) {
			if (++acmd41 >= 3 && (!sdhc || (arg & 0x40000000))) idle = false;
			r1(idle);
			return;
		}
		switch (c) {
		case 0: idle = true; acmd41 = 0; r1(1); break;
		case 8:
			if (!sdhc) { r1(ill); break; }
			r1(idle); q.push_back(0); q.push_back(0); q.push_back(arg >> 8 & 15); q.push_back(arg & 0xff); break;
		case 55: app = true; r1(idle); break;
		case 58: r1(idle); q.push_back(idle ? 0x00 : sdhc ? 0xc0 : 0x80); q.push_back(0xff); q.push_back(0x80); q.push_back(0); break;
		case 13: r1(idle); q.push_back(0); break;
		case 16: r1(idle || arg != 512 ? ill : 0); break;
		case 17: case 24: {
			if (idle) { r1(ill); break; }
			uint32_t blk = sdhc ? arg : arg >> 9;
			if ((!sdhc && (arg & 511)) || (uint64_t)(blk + 1) * 512 > img.size()) { r1(0x40); break; }  // address error
			r1(0);
			if (c == 17) {
				q.push_back(0xff); q.push_back(0xff); q.push_back(0xfe);
				for (int i = 0; i < 512; i++) q.push_back(img[blk * 512 + i]);
				q.push_back(0x12); q.push_back(0x34);
				reads++;
			} else { wst = 1; wblk = blk; }
			break;
		}
		default: r1(ill); break;
		}
	}
	void byte_in(uint8_t b) {
		if (wst == 1) { if (b == 0xfe) { wst = 2; wn = 0; } return; }
		if (wst == 2) {
			if (wn < 512) img[wblk * 512 + wn] = b;
			if (++wn == 514) {
				wst = 0; writes++;
				q.clear(); q.push_back(0x05); q.push_back(0); q.push_back(0); q.push_back(0);
			}
			return;
		}
		if (ncmd == 0 && (b & 0xc0) != 0x40) return;
		cmd[ncmd++] = b;
		if (ncmd == 6) { ncmd = 0; command(); }
	}
	// call after every clk_sys edge with the pin levels; returns MISO
	int pins(int cs_n, int sclk, int mosi) {
		if (!present) return 1;
		if (cs_n) { cs_prev = 1; clk_prev = sclk; miso = 1; return 1; }
		if (cs_prev) { nbits = 0; ncmd = 0; tx = 0xff; miso = 1; }   // selected
		cs_prev = 0;
		if (sclk && !clk_prev) {
			rx = rx << 1 | (mosi & 1);
			if (++nbits == 8) {
				nbits = 0;
				byte_in(rx);
				if (q.empty()) tx = 0xff; else { tx = q.front(); q.pop_front(); }
			}
		} else if (!sclk && clk_prev) {
			miso = tx >> 7 & 1;
			tx = tx << 1 | 1;
		}
		clk_prev = sclk;
		return miso;
	}
};
