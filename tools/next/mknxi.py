#!/usr/bin/env python3
# mknxi.py - make a Spectrum Next .nxi image (core.nxi splash) (GPLv3).
#
#   mknxi.py IN.png OUT.nxi        any picture, fitted into 258x108 (letterboxed)
#
# The 26.11 core browser's core.nxi (28 376 bytes, as the QL core's and the
# C64 picture that shows on a KS3): a 512-byte palette (256 entries as written
# to nextreg 0x44: RRRGGGBB, then 0000000B with the low blue bit) + a 258x108
# picture stored column by column (108 bytes, top to bottom, per column).
# Tested on a KS3 (30 Nov): a full-screen 256x192 row-major picture (49 664
# bytes) is not shown, nor is one whose palette entry 227 is not $E3.
import sys
from PIL import Image

W, H = 258, 108

out = sys.argv[2]
src = Image.open(sys.argv[1]).convert('RGBA')
src.thumbnail((W, H), Image.LANCZOS)
# letterbox in the photo's background (black where the photo is transparent)
im = Image.new('RGB', (W, H), src.getpixel((0, 0))[:3] if src.getpixel((0, 0))[3] else (0, 0, 0))
im.paste(src, ((W - src.width) // 2, (H - src.height) // 2), src)

# Palette as in every picture known to show: entries 0-15 are the browser's
# own colours (RGB333 below, identical in all of them), the picture's own
# colours are 16-111 (96 adaptive colours, each rounded to the Next's RGB333;
# no working picture uses an index above 111) and entry 227 is $E3, the
# Layer 2 transparent colour. The picture is dithered against entries 0-111,
# so the rounding error is diffused (cream turned pink).
ui = [(0,0,0), (0,0,2), (1,2,5), (7,7,7), (4,4,5), (1,1,3), (3,6,7), (7,1,1),
      (2,6,2), (0,0,7), (7,7,2), (7,4,0), (7,7,1), (5,5,6), (2,5,2), (0,5,6)]
p = im.quantize(96, method=Image.MEDIANCUT)
q = [c for rgb in ui for c in rgb] + [round(c * 7 / 255) for c in p.getpalette()[:288]]
q += [0] * (768 - len(q))
q[681:684] = [7, 0, 7]                      # entry 227 = $E3
ref = Image.new('P', (1, 1))
ref.putpalette([c * 255 // 7 for c in q[:336]] + [0] * 432)
p = im.quantize(palette=ref, dither=Image.FLOYDSTEINBERG)
hdr = bytearray()
for i in range(256):
    r, g, b = q[3 * i:3 * i + 3]
    hdr += bytes((r << 5 | g << 2 | b >> 1, b & 1))
open(out, 'wb').write(bytes(hdr) + p.transpose(Image.TRANSPOSE).tobytes())
