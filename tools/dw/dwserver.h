// tools/dw/dwserver.h - a small deterministic DriveWire 4 server (D32Next P1,
// GPLv3).  Used by the sim testbenches (sim/system --becker, sim/board) and
// by tools/dw/dwsrv.cpp (TCP, for XRoar's Becker port), so every run serves
// the same bytes.  Byte in: rx(b); bytes out: the `out` queue.
//
// Implemented from the DriveWire 4.0.0 specification (B. Pitre's DriveWire
// repo, read as a reference only) and NitrOS-9 defs/drivewire.d:
//   $00 NOP, $FE/$FF/$F8 RESET1-3, 'I' INIT, 'T' TERM (one byte), 'G' GETSTAT, 'S'
//   SETSTAT (no reply); 'Z' DWINIT (reply: `init`, default 4 = DriveWire 4,
//   which makes NitrOS-9's dwio install its serial-poll VIRQ); '#' TIME (a
//   fixed date, `when`); '$' SETTIME; $D2/$F2 READEX/REREADEX (256 bytes,
//   then the client's checksum, reply 0 or E$CRC $F3; no image or beyond its
//   end: 256 zero bytes, then E$Read $F4); 'W'/'w' WRITE/REWRITE (reply 0, $F3 on a bad checksum,
//   $F2 E$WP for a drive without an image); serial: 'C' SERREAD (reply 0 0:
//   nothing waiting), 'c' SERREADM (n zero bytes), $C3 SERWRITE, 'd' SERWRITEM, 'D'/$C4
//   SERGETSTAT/SERSETSTAT (+26 bytes for SS.ComSt $28), 'E'/$C5
//   SERINIT/SERTERM, $80-$9E FASTWRITE, 'B' WIREBUG, 'P' PRINT, 'F' PRINTFLUSH (all
//   swallowed); $01/$02 NAMEOBJ MOUNT/CREATE (reply 0: not found).  Any other
//   byte is logged and dropped.  Lengths cross-checked with VCC Plus
// (GPLv3, src/devices/DriveWireDevice.cpp).
// Log (log != nullptr): one line per command, "> <hex sent by the client>"
// then "< <hex reply>" (if any); sector data is abbreviated to its checksum
// ("[256 bytes sum XXXX]"), so a log is short and compares across emulators.
#include <cstdint>
#include <cstdio>
#include <deque>
#include <string>
#include <vector>

struct DwServer {
	std::vector<uint8_t> img[4];        // drive images (256-byte LSNs), empty = none
	std::deque<uint8_t> out;            // bytes for the client
	std::vector<uint8_t> c;             // the command being received
	uint8_t init = 4;
	uint8_t when[6] = { 126, 11, 17, 12, 0, 0 };   // 2026-11-17 12:00:00
	FILE *log = nullptr;
	unsigned long ncmd = 0, nread = 0, nwrite = 0;

	void hex(const char *tag, const uint8_t *p, size_t n) {
		if (!log) return;
		fprintf(log, "%s", tag);
		if (n == 256) {
			unsigned s = 0;
			for (size_t i = 0; i < n; i++) s += p[i];
			fprintf(log, " [256 bytes sum %04x]", s & 0xffff);
		} else for (size_t i = 0; i < n; i++) fprintf(log, " %02x", p[i]);
		fprintf(log, "\n");
	}
	void reply(const uint8_t *p, size_t n) { out.insert(out.end(), p, p + n); hex("<", p, n); }
	uint8_t *sector(unsigned d, uint32_t lsn) {
		return d < 4 && (lsn + 1) * 256 <= img[d].size() ? &img[d][lsn * 256] : nullptr;
	}
	void rx(uint8_t b) {
		c.push_back(b);
		uint8_t op = c[0];
		size_t n = c.size(), need;
		switch (op) {
		case 0x00: case 0xfe: case 0xff: case 0xf8: case 'F': case 'C': case '#': case 'I': case 'T': need = 1; break;
		case 'Z': case 'E': case 0xc5: case 'P': need = 2; break;
		case 'G': case 'S': case 0xc3: case 'D': case 'c': need = 3; break;
		case 0xc4: need = n >= 3 && c[2] == 0x28 ? 29 : 3; break;
		case '$': need = 7; break;
		case 0xd2: case 0xf2: need = 7; break;
		case 'W': case 'w': need = 263; break;
		case 0x01: case 0x02: need = n >= 2 ? 2 + c[1] : 2; break;
		case 'd': need = n >= 3 ? 3 + c[2] : 3; break;
		default:
			if (op >= 0x80 && op <= 0x9e) { need = 2; break; }   // FASTWRITE (serial, window channels)
			if (op == 'B') { need = 24; break; }                // WIREBUG mode (swallowed)
			if (log) fprintf(log, "? %02x dropped\n", op);
			c.clear();
			return;
		}
		if ((op == 0xd2 || op == 0xf2) && n == 5) {          // READEX: the sector now, checksum follows
			hex(">", c.data(), 5);
			uint8_t *s = sector(c[1], c[2] << 16 | c[3] << 8 | c[4]);
			std::vector<uint8_t> z(256, 0);
			reply(s ? s : z.data(), 256);
			nread++;
			return;
		}
		if (n < need) return;
		ncmd++;
		if (op == 0xd2 || op == 0xf2) {
			hex(">", c.data() + 5, 2);
			uint8_t *s = sector(c[1], c[2] << 16 | c[3] << 8 | c[4]);
			unsigned sum = 0;
			for (int i = 0; i < 256; i++) sum += s ? s[i] : 0;
			uint8_t r = !s ? 0xf4 : (sum & 0xffff) == (unsigned)(c[5] << 8 | c[6]) ? 0 : 0xf3;
			reply(&r, 1);
		} else if (op == 'W' || op == 'w') {
			hex(">", c.data(), 5); hex(">", c.data() + 5, 256); hex(">", c.data() + 261, 2);
			uint8_t *s = sector(c[1], c[2] << 16 | c[3] << 8 | c[4]);
			unsigned sum = 0;
			for (int i = 5; i < 261; i++) sum += c[i];
			uint8_t r = (sum & 0xffff) != (unsigned)(c[261] << 8 | c[262]) ? 0xf3 : !s ? 0xf2 : 0;
			if (!r) std::copy(c.begin() + 5, c.begin() + 261, s);
			nwrite++;
			reply(&r, 1);
		} else {
			hex(">", c.data(), n);
			if (op == 'Z') reply(&init, 1);
			else if (op == '#') reply(when, 6);
			else if (op == 'C') { uint8_t z[2] = { 0, 0 }; reply(z, 2); }
			else if (op == 'c') { std::vector<uint8_t> z(c[2], 0); reply(z.data(), z.size()); }
			else if (op == 0x01 || op == 0x02) { uint8_t z = 0; reply(&z, 1); }
		}
		c.clear();
	}
	bool load(unsigned d, const char *fn) {
		FILE *f = fopen(fn, "rb");
		if (!f) return false;
		uint8_t buf[65536];
		size_t k;
		while ((k = fread(buf, 1, sizeof buf, f)) > 0) img[d].insert(img[d].end(), buf, buf + k);
		fclose(f);
		return true;
	}
	bool save(unsigned d, const char *fn) {
		FILE *f = fopen(fn, "wb");
		if (!f) return false;
		bool ok = fwrite(img[d].data(), 1, img[d].size(), f) == img[d].size();
		return fclose(f) == 0 && ok;
	}
};
