# checkc.py DIR : what a WRITABLE=1 walk left in DIR (the stub's C:): every core folder against its MANIFEST.TXT (size, CRC-32), extra files,
# d32next.cfg, and whether tmp/d32next is gone.
import os, sys, zlib
d = sys.argv[1]
for core in sorted(os.listdir(d + "/machines")) if os.path.isdir(d + "/machines") else []:
    base = d + "/machines/" + core
    have = {}
    for r, _, fs in os.walk(base):
        for f in fs: have[os.path.relpath(r + "/" + f, base).lower()] = r + "/" + f
    if "manifest.txt" not in have: print(core, "(no manifest)", sorted(have)); continue
    bad = 0
    for ln in open(have["manifest.txt"]):
        p = ln.split()
        if len(p) != 3: continue
        f = have.pop(p[0].lower(), None)
        b = open(f, "rb").read() if f else None
        if b is None or len(b) != int(p[1]) or "%08X" % zlib.crc32(b) != p[2].upper():
            if p[0].lower() != "d32next.cfg" or b is None: bad += 1; print(core, "BAD", p[0])
    have.pop("manifest.txt")
    print(core, "manifest ok" if not bad else "manifest FAILED", "; other files:", sorted(have))
    if "d32next.cfg" in [os.path.basename(x) for x in have] or os.path.exists(base + "/d32next.cfg"):
        print(open(base + "/d32next.cfg").read().strip().replace("\n", " | "))
print("tmp/d32next:", "left: " + str(os.listdir(d + "/tmp/d32next")) if os.path.exists(d + "/tmp/d32next") else "gone")
print("tmp:", "left: " + str(os.listdir(d + "/tmp")) if os.path.exists(d + "/tmp") else "gone")
