#!/usr/bin/env python3
"""Convert an xroar-ref / D32Next frame dump to PPM images.

Frame dump = raw bytes, 912 per output line (one per crystal tick, value =
XRoar enum vdg_colour index 0..11), 312 lines per PAL Dragon frame.

usage: frame2ppm.py DUMP OUTPREFIX [--frame N|--all|--last] [--lines 312]
                    [--crop] [--ydouble]
Writes OUTPREFIX_fNNN.ppm (binary P6).  --crop keeps ticks 134..877 (left
border..right border) only.  Indices >= 12 are shown as magenta-ish error.
"""
import sys, argparse

# Approximate RGB for enum vdg_colour (mc6847.h order).
PAL = [
    (0x0a, 0xff, 0x0a),  # 0 GREEN
    (0xff, 0xff, 0x43),  # 1 YELLOW
    (0x22, 0x14, 0xb4),  # 2 BLUE
    (0xb6, 0x05, 0x22),  # 3 RED
    (0xff, 0xff, 0xff),  # 4 WHITE (buff)
    (0x0a, 0xd4, 0x70),  # 5 CYAN
    (0xff, 0x1c, 0xff),  # 6 MAGENTA
    (0xff, 0x43, 0x0a),  # 7 ORANGE
    (0x09, 0x09, 0x09),  # 8 BLACK
    (0x00, 0x41, 0x00),  # 9 DARK GREEN
    (0x6c, 0x0e, 0x00),  # 10 DARK ORANGE
    (0xff, 0xb4, 0x00),  # 11 BRIGHT ORANGE
]
LUT = [bytes(PAL[i]) if i < len(PAL) else b'\x80\x00\x80' for i in range(256)]
W = 912

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('dump'); ap.add_argument('prefix')
    g = ap.add_mutually_exclusive_group()
    g.add_argument('--frame', type=int); g.add_argument('--all', action='store_true')
    g.add_argument('--last', action='store_true')
    ap.add_argument('--lines', type=int, default=312)
    ap.add_argument('--crop', action='store_true')
    ap.add_argument('--ydouble', action='store_true')
    a = ap.parse_args()
    data = open(a.dump, 'rb').read()
    fsize = W * a.lines
    n = len(data) // fsize
    if n == 0:
        sys.exit('no complete frame in dump (%d bytes)' % len(data))
    frames = range(n) if a.all else [n - 1] if a.last or a.frame is None else [a.frame]
    x0, x1 = (134, 878) if a.crop else (0, W)
    for f in frames:
        out = bytearray()
        for y in range(a.lines):
            line = data[f * fsize + y * W:f * fsize + (y + 1) * W][x0:x1]
            row = b''.join(LUT[c] for c in line)
            out += row
            if a.ydouble:
                out += row
        h = a.lines * (2 if a.ydouble else 1)
        fn = '%s_f%03d.ppm' % (a.prefix, f)
        with open(fn, 'wb') as fo:
            fo.write(b'P6\n%d %d\n255\n' % (x1 - x0, h))
            fo.write(out)
        print(fn)

if __name__ == '__main__':
    main()
