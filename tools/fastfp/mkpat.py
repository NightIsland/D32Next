#!/usr/bin/env python3
# mkpat.py - D32Next M10.4: build fastfp.pat from fastfp.s (lwasm), or apply it.
# Copyright (C) 2026 Claude Opus and Ian Wellock.  GPLv3 (D32Next).
#
#   mkpat.py OUT.pat [--wrong-crc]   build (lwasm: $LWASM or $D32_REF/tools/bin/lwasm);
#                                 --wrong-crc: every rom_crc inverted, so no ROM
#                                 matches (sim/board fastfp: the refusal)
#   mkpat.py apply PAT ROM OUT    patch a ROM file (16 KiB: $8000; 8 KiB: $A000)
#                                 for tests (the output is ROM-derived: never
#                                 commit or ship it)
# The file holds only our bytes (GPLv3), no ROM bytes.  Little-endian, in
# 32-bit words (the helper reads it as words):
#   "D32P", u8 version = 1, u8 nsect, u16 0
#   per section: u32 rom_crc   CRC-32 (zlib) of the ROM as the helper sees it:
#                              Dragon: the 16 KiB BASIC file (D32, D64 IC17);
#                              CoCo: Colour BASIC (the page's second 8 KiB)
#                u16 safe_pc   the opcode fetch at which the core may swap
#                              (BASIC's statement executor; patched-rom.md 2.)
#                u16 cpu_addr, u32 len, len bytes (0-padded to 4)
#   u32 CRC-32 of everything before it
# Only ROMs whose code was checked (tools/fastfp/harness.sh, safepc.sh) have
# a section; any other CRC (other ROM versions, Enhanced ROMs) is not patched.
import os, struct, subprocess, sys, tempfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
# name, CRCs, safe_pc, lwasm symbols
ROMS = [('Dragon 32 / Dragon 64 IC17', (0xe3879310, 0x84f68bf9), 0x84dc,
         dict(FP_ORG=0x9279, FP_END=0x92d8, SHIFT=0x91e0, COPY=0x93b6, NORM=0x9165)),
        ('CoCo Colour BASIC 1.3', (0xd8f4d15e,), 0xadc6,
         dict(FP_ORG=0xbad0, FP_END=0xbb2d, SHIFT=0xba97, COPY=0xbc0b, NORM=0xba1c))]

def build():
    lw = os.environ.get('LWASM') or os.path.join(os.environ.get('D32_REF', '/home/claude/ref'), 'tools/bin/lwasm')
    out = b''
    n = 0
    with tempfile.TemporaryDirectory() as t:
        for name, crcs, safe, sym in ROMS:
            b = os.path.join(t, 'p.bin')
            subprocess.check_call([lw, '--raw', '-o', b] + ['-D%s=0x%x' % kv for kv in sym.items()] +
                                  [os.path.join(HERE, 'fastfp.s')])
            code = open(b, 'rb').read()
            assert len(code) <= min(255, sym['FP_END'] + 1 - sym['FP_ORG'])
            for c in crcs:
                c ^= 0xffffffff if '--wrong-crc' in sys.argv else 0
                out += struct.pack('<IHHI', c, safe, sym['FP_ORG'], len(code)) + code + bytes(-len(code) % 4)
                n += 1
    out = b'D32P' + bytes([1, n, 0, 0]) + out
    return out + struct.pack('<I', zlib.crc32(out))

def apply(pat, rom):
    assert pat[:5] == b'D32P\x01' and struct.unpack('<I', pat[-4:])[0] == zlib.crc32(pat[:-4])
    base = 0x8000 if len(rom) == 16384 else 0xa000
    crc, p, r = zlib.crc32(rom), 8, bytearray(rom)
    for _ in range(pat[5]):
        c, safe, a, n = struct.unpack_from('<IHHI', pat, p); p += 12
        if c == crc:
            r[a - base:a - base + n] = pat[p:p + n]
            return bytes(r), safe
        p += n + -n % 4
    sys.exit('mkpat.py: ROM CRC %08x has no section' % crc)

if sys.argv[1:2] == ['apply']:
    r, safe = apply(open(sys.argv[2], 'rb').read(), open(sys.argv[3], 'rb').read())
    open(sys.argv[4], 'wb').write(r)
    print('safe_pc %04x' % safe)
else:
    open(sys.argv[1], 'wb').write(build())
