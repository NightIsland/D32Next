#!/usr/bin/env python3
# mknxi.py - make a Spectrum Next .nxi image (core.nxi splash) (GPLv3).
#
#   mknxi.py IN.png OUT.nxi        any picture, fitted into 256x192 (letterboxed)
#   mknxi.py --title dragon OUT.nxi    the built-in title splash (dragon | coco)
#
# NXI = 512-byte palette (256 entries as written to nextreg 0x44: RRRGGGBB,
# then 0000000B with the low blue bit) + 256x192 bytes of Layer 2, row-major.
# System/Next 26.11 shows machines/<core>/core.nxi in its core browser.
import sys
from PIL import Image, ImageDraw, ImageFont

W, H = 256, 192
F = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'

if sys.argv[1] == '--title':
    coco = sys.argv[2] == 'coco'
    out = sys.argv[3]
    # MC6847-ish colours: green text screen for the Dragon, buff/orange for the CoCo
    bg, fg, hi = ((0, 40, 0), (0, 255, 0), (255, 255, 255)) if not coco else ((40, 16, 0), (255, 160, 32), (255, 255, 255))
    im = Image.new('RGB', (W, H), bg)
    d = ImageDraw.Draw(im)
    d.rectangle([8, 8, W - 9, H - 9], outline=fg, width=2)
    for y in range(12, H - 12, 4):                      # faint scanlines
        d.line([10, y, W - 11, y], fill=tuple(c // 2 + b // 2 for c, b in zip(bg, (0, 0, 0))))
    t = 'CoCo 1/2' if coco else 'Dragon 32/64'
    s = 'Colour Computer' if coco else '6809 home computer'
    for text, size, y, col in ((t, 30, 40, hi), (s, 13, 82, fg), ('D32Next for the ZX Spectrum Next', 11, 120, fg),
                               ('Claude Opus & Ian Wellock', 10, 146, fg), ('GPLv3', 10, 162, fg)):
        f = ImageFont.truetype(F, size)
        w = d.textlength(text, font=f)
        d.text(((W - w) / 2, y), text, font=f, fill=col)
else:
    out = sys.argv[2]
    src = Image.open(sys.argv[1]).convert('RGB')
    src.thumbnail((W, H), Image.LANCZOS)
    im = Image.new('RGB', (W, H), src.getpixel((0, 0)))   # letterbox in the photo's background
    im.paste(src, ((W - src.width) // 2, (H - src.height) // 2))

# 256 adaptive colours first (smooth), then each entry rounded to the Next's
# 9-bit RGB333; quantising pixels to 3 bits per channel first posterises photos
p = im.quantize(256, method=Image.MEDIANCUT, dither=Image.FLOYDSTEINBERG)
pal = (p.getpalette() + [0] * 768)[:768]
hdr = bytearray()
for i in range(256):
    r, g, b = (round(c * 7 / 255) for c in pal[3 * i:3 * i + 3])
    hdr += bytes((r << 5 | g << 2 | b >> 1, b & 1))
open(out, 'wb').write(bytes(hdr) + p.tobytes())
