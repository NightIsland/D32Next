#!/usr/bin/env python3
# mknxi.py - make a Spectrum Next .nxi image (core.nxi splash) (GPLv3).
#
#   mknxi.py IN.png OUT.nxi        any picture, fitted into 258x108 (letterboxed)
#
# The 26.11 core browser's core.nxi (28 376 bytes, as the QL core's and the
# C64 picture that shows on a KS3): a 512-byte palette (256 entries as written
# to nextreg 0x44: RRRGGGBB, then 0000000B with the low blue bit) + a 258x108
# picture stored column by column (108 bytes, top to bottom, per column).
# A full-screen 256x192 row-major picture (49 664 bytes) is not shown.
import sys
from PIL import Image

W, H = 258, 108

out = sys.argv[2]
src = Image.open(sys.argv[1]).convert('RGBA')
src.thumbnail((W, H), Image.LANCZOS)
# letterbox in the photo's background (black where the photo is transparent)
im = Image.new('RGB', (W, H), src.getpixel((0, 0))[:3] if src.getpixel((0, 0))[3] else (0, 0, 0))
im.paste(src, ((W - src.width) // 2, (H - src.height) // 2), src)

# 256 adaptive colours (smooth), each rounded to the Next's 9-bit RGB333; then
# the picture is dithered again against the rounded palette, so the rounding
# error is diffused instead of tinting large areas (cream turned pink)
p = im.quantize(256, method=Image.MEDIANCUT)
q = [round(c * 7 / 255) for c in (p.getpalette() + [0] * 768)[:768]]
ref = Image.new('P', (1, 1))
ref.putpalette([c * 255 // 7 for c in q])
p = im.quantize(palette=ref, dither=Image.FLOYDSTEINBERG)
hdr = bytearray()
for i in range(256):
    r, g, b = q[3 * i:3 * i + 3]
    hdr += bytes((r << 5 | g << 2 | b >> 1, b & 1))
open(out, 'wb').write(bytes(hdr) + p.transpose(Image.TRANSPOSE).tobytes())
