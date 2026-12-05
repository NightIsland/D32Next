// tools/snap/snapfile.h - .D32S snapshot file chunks (D32Next, GPLv3;
// docs/investigations/snapshots.md section 3).  Header-only C for the test
// bench (sim/system tb --snap-save/--snap-load) and, in phase 2, the helper
// firmware: no libc.
//
// File: the magic "D32SNAP\0", then chunks {4-char id, uint32 length LE,
// data, zero pad to 4}; a reader skips the chunks it doesn't know.
// CORE: the state chain as named fields, one record per field: {id uint16
// LE, width uint8, value LE in (width + 7) / 8 bytes}.  The chain is a stream
// of SNAP_WORDS words as SDATA gives them (stream bit p = word p / 32, bit p %
// 32); a field's bit k is stream bit off + k (snap_layout.h).  A loader starts
// from the machine's own chain (read with rotate) and overwrites the fields
// the file has with the same id and width: a field missing from the file
// keeps that value (a newer core loading an older file).
#ifndef SNAPFILE_H
#define SNAPFILE_H
#include <stdint.h>
#define SNAP_FIELDS
#include "snap_layout.h"

#define SNAP_MAGIC "D32SNAP"   // + NUL: 8 bytes

// one chunk at d; returns its size with the pad
static uint32_t snap_chunk(uint8_t *d, const char *id, const void *data, uint32_t n) {
	const uint8_t *s = (const uint8_t *)data;
	uint32_t i;
	for (i = 0; i < 4; i++) d[i] = (uint8_t)id[i];
	for (i = 0; i < 4; i++) d[4 + i] = (uint8_t)(n >> 8 * i);
	for (i = 0; i < n; i++) d[8 + i] = s[i];
	for (; i & 3; i++) d[8 + i] = 0;
	return 8 + i;
}

// the data of chunk id in a file of len bytes (0: none); *n = its length
static const uint8_t *snap_find(const uint8_t *f, uint32_t len, const char *id, uint32_t *n) {
	uint32_t p = 8;
	for (int i = 0; i < 8; i++) if (f[i] != (uint8_t)SNAP_MAGIC[i]) return 0;
	while (p + 8 <= len) {
		uint32_t l = f[p + 4] | f[p + 5] << 8 | f[p + 6] << 16 | (uint32_t)f[p + 7] << 24;
		if (l > len - p - 8) return 0;
		if (f[p] == id[0] && f[p + 1] == id[1] && f[p + 2] == id[2] && f[p + 3] == id[3]) { *n = l; return f + p + 8; }
		p += 8 + ((l + 3) & ~3u);
	}
	return 0;
}

// CORE payload from the chain stream s; returns its length
static uint32_t snap_core_put(uint8_t *d, const uint32_t *s) {
	uint32_t n = 0;
	for (unsigned f = 0; f < SNAP_NFIELD; f++) {
		const struct snap_field *e = &snap_fields[f];
		d[n++] = (uint8_t)e->id; d[n++] = (uint8_t)(e->id >> 8); d[n++] = e->w;
		for (unsigned k = 0; k < e->w; k += 8) {
			uint8_t v = 0;
			for (unsigned b = k; b < e->w && b < k + 8; b++) {
				unsigned p = e->off + b;
				v |= (uint8_t)((s[p >> 5] >> (p & 31) & 1) << (b - k));
			}
			d[n++] = v;
		}
	}
	return n;
}

// apply a CORE payload to the stream s (fields of the same id and width);
// returns the number of this layout's fields the payload had
static unsigned snap_core_get(const uint8_t *d, uint32_t n, uint32_t *s) {
	unsigned got = 0;
	uint32_t i = 0;
	while (i + 3 <= n) {
		unsigned id = d[i] | d[i + 1] << 8, w = d[i + 2], nb = (w + 7) / 8;
		if (i + 3 + nb > n) break;
		for (unsigned f = 0; f < SNAP_NFIELD; f++) {
			const struct snap_field *e = &snap_fields[f];
			if (e->id != id || e->w != w) continue;
			for (unsigned b = 0; b < w; b++) {
				unsigned p = e->off + b;
				uint32_t m = 1u << (p & 31);
				s[p >> 5] = d[i + 3 + b / 8] >> (b & 7) & 1 ? s[p >> 5] | m : s[p >> 5] & ~m;
			}
			got++;
			break;
		}
		i += 3 + nb;
	}
	return got;
}
#endif
