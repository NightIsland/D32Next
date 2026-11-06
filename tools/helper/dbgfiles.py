#!/usr/bin/env python3
"""Check the files the monitor saved in sim/board dbg.script (M11).

usage: dbgfiles.py ROM DIR    (DIR holds MON.BIN, MON.S19, MON.CAS, MON.RAW)

MON.BIN: DragonDOS binary ($55, type 2, load $8000, length 256, exec $8000,
$AA) of ROM $8000-$80FF; MON.S19: S1 records of $8000-$801F, S9 $8000;
MON.CAS: leader, namefile "MON" (machine code, exec $B3B4, load $8000),
leader, data block(s), EOF, checksums right; MON.RAW: $8000-$800F.
"""
import sys

rom = open(sys.argv[1], 'rb').read()
d = sys.argv[2] + '/'
b = open(d + 'MON.BIN', 'rb').read()
assert b == bytes([0x55, 2, 0x80, 0, 1, 0, 0x80, 0, 0xaa]) + rom[:256], 'MON.BIN'
mem = {}
ex = None
for l in open(d + 'MON.S19').read().split():
    r = bytes.fromhex(l[2:])
    assert r[0] == len(r) - 1 and (sum(r) & 255) == 255, 'MON.S19 checksum: ' + l
    a = r[1] << 8 | r[2]
    if l[1] == '1':
        for i, v in enumerate(r[3:-1]):
            mem[a + i] = v
    elif l[1] == '9':
        ex = a
assert sorted(mem) == list(range(0x8000, 0x8020)) and bytes(mem[a] for a in sorted(mem)) == rom[:32] and ex == 0x8000, 'MON.S19'
c = open(d + 'MON.CAS', 'rb').read()
assert c[:128] == b'\x55' * 128, 'MON.CAS leader'
i, blocks = 128, []
while i < len(c):
    if c[i] == 0x55:
        i += 1
        continue
    assert c[i] == 0x3c, 'MON.CAS sync at %d' % i
    t, n = c[i + 1], c[i + 2]
    data = c[i + 3:i + 3 + n]
    assert (t + n + sum(data)) & 255 == c[i + 3 + n] and c[i + 4 + n] == 0x55, 'MON.CAS checksum'
    blocks.append((t, data))
    i += 5 + n
assert blocks[0] == (0, b'MON     ' + bytes([2, 0, 0, 0xb3, 0xb4, 0x80, 0])), 'MON.CAS namefile'
assert b''.join(x for t, x in blocks if t == 1) == rom[:256] and blocks[-1] == (0xff, b''), 'MON.CAS data'
assert open(d + 'MON.RAW', 'rb').read() == rom[:16], 'MON.RAW'
print('dbgfiles: MON.BIN, MON.S19, MON.CAS (%d blocks), MON.RAW equal the ROM' % len(blocks))
