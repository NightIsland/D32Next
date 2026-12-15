# sheet.py before|after OUT.png [COLS] : contact sheet of the shots/26-space-<v>-*.png (half size, labelled), sorted by name
import sys, glob, os
from PIL import Image, ImageDraw
v, out = sys.argv[1], sys.argv[2]; cols = int(sys.argv[3]) if len(sys.argv) > 3 else 5
fs = sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)), "shots", "26-space-%s-*.png" % v)))
w, h, pad = 320, 256, 8
rows = (len(fs) + cols - 1) // cols
im = Image.new("RGB", (cols * (w + pad) + pad, rows * (h + 14 + pad) + pad), (40, 40, 40))
d = ImageDraw.Draw(im)
for i, f in enumerate(fs):
    x, y = pad + i % cols * (w + pad), pad + i // cols * (h + 14 + pad)
    im.paste(Image.open(f).convert("RGB").resize((w, h), Image.LANCZOS), (x, y + 14))
    d.text((x, y), os.path.basename(f)[len("26-space-%s-" % v):-4], fill=(255, 255, 255))
im.save(out)
print(len(fs), im.size)
