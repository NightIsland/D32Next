#!/usr/bin/env python3
"""mkcas.py - D32Next test cassette image (Dragon .CAS), GPLv3.

usage: mkcas.py OUT.CAS

Two files, as CSAVE / CSAVEM write them: a leader of 128 x $55, the name
block, a second leader, the data blocks (up to 255 bytes) and the EOF block.
Block: $55 $3C type length data... checksum $55, checksum = type + length +
data (mod 256); name block data = name (8, space padded), file type (0 BASIC,
2 machine code), ASCII flag, gap flag, exec address, load address.

  HELLO   BASIC: 10 A=42 / 20 PRINT "TAPE OK";A     CLOAD"HELLO" then RUN
                                                   prints TAPE OK 42
  BYTES   binary, 256 bytes 0..255 at $3000          CLOADM"BYTES" then
                                                   ?PEEK(12288),PEEK(12543)
                                                   prints 0 255 (don't EXEC it)

Checked with XRoar 1.12.1 (tools/xroar-ref/run.sh ... -- -load-tape FILE).
"""
import sys

TOKENS = {'PRINT': 0x87, '=': 0xcb}


def basic(lines, start=0x1e01):
    out = bytearray()
    for num, parts in lines:
        body = b''.join(bytes([TOKENS[p]]) if p in TOKENS else p.encode() for p in parts)
        nxt = start + len(out) + 4 + len(body) + 1
        out += bytes([nxt >> 8, nxt & 0xff, num >> 8, num & 0xff]) + body + b'\0'
    return bytes(out + b'\0\0')


def block(btype, data):
    return bytes([0x55, 0x3c, btype, len(data)]) + data + bytes([(btype + len(data) + sum(data)) & 0xff, 0x55])


def cas_file(name, ftype, data, exe=0, load=0):
    hdr = name.encode().ljust(8, b' ') + bytes([ftype, 0, 0, exe >> 8, exe & 0xff, load >> 8, load & 0xff])
    out = b'\x55' * 128 + block(0, hdr) + b'\x55' * 128
    for i in range(0, len(data), 255):
        out += block(1, data[i:i + 255])
    return out + block(0xff, b'')


def main(a):
    if len(a) != 1:
        sys.exit(__doc__)
    prog = basic([(10, ['A', '=', '42']), (20, ['PRINT', '"TAPE OK";A'])])
    img = cas_file('HELLO', 0, prog) + cas_file('BYTES', 2, bytes(range(256)), 0x3000, 0x3000)
    open(a[0], 'wb').write(img)


if __name__ == '__main__':
    main(sys.argv[1:])
