# mktestzips.py OUTDIR : the zips the host test of work.c unpacks (made with zlib via zipfile), and the files they hold
# (OUTDIR/<core>/<name>) to compare with.  Packages D32Next-1.2-Dragon.zip / -CoCo.zip, roms.zip, and plain ROM files.
import os, random, sys, zipfile, zlib

out = sys.argv[1]
rnd = random.Random(32)
def rb(n): return bytes(rnd.getrandbits(8) for _ in range(n))

blk = rb(32768)
words = b"the dragon core for the next with basic and dos ".split()
text = b" ".join(rnd.choice(words) for _ in range(9000))
big = text[:30000] + blk + rb(5000) + bytes(9000) + blk + text[30000:60000] + (b"ab" * 4000) + blk[:20000] + blk
members = {  # name: (data, compress_type, level)
    "core3.bit": (big, zipfile.ZIP_DEFLATED, 6),
    "d32mon.bin": (text[:20000], zipfile.ZIP_DEFLATED, 9),
    "VERSION.TXT": (b"1.2\n", zipfile.ZIP_DEFLATED, 6),
    "README.txt": (text[:3000], zipfile.ZIP_DEFLATED, 1),
    "d32next.cfg": (b"machine=d32\nrom=\ndos=\nd64rom1=\nd64rom2=\n", zipfile.ZIP_DEFLATED, 6),
    "zeros.bin": (bytes(70000), zipfile.ZIP_DEFLATED, 6),
    "rand.bin": (rb(40000), zipfile.ZIP_DEFLATED, 6),
    "level0.bin": (text[:9000], zipfile.ZIP_DEFLATED, 0),
    "stored.bin": (rb(3000), zipfile.ZIP_STORED, 0),
    "empty.dat": (b"", zipfile.ZIP_DEFLATED, 6),
    "empty2.dat": (b"", zipfile.ZIP_STORED, 0),
    "one.dat": (b"x", zipfile.ZIP_DEFLATED, 6),
    "carts/A.ROM": (rb(16384), zipfile.ZIP_DEFLATED, 6),
    "carts/B.ROM": (text[:16384], zipfile.ZIP_DEFLATED, 6),
    "disks/T.DSK": (text[:50000] + bytes(30000), zipfile.ZIP_DEFLATED, 6),
    "tapes/T.CAS": (b"tape", zipfile.ZIP_STORED, 0),
}
def info(name, t, lvl):
    zi = zipfile.ZipInfo(name, (2026, 12, 14, 12, 0, 0)); zi.compress_type = t; zi.external_attr = 0o644 << 16
    return zi
fixcas = rb(2000) + text[:9000]
os.makedirs(out, exist_ok=True)
open(out + "/FIXCAS.DOT", "wb").write(fixcas)
for core in ("dragon", "coco"):
    d = {k: v for k, v in members.items()}
    if core == "coco": d["d32next.cfg"] = (b"machine=coco\nrom=\next=\ndos=\n", zipfile.ZIP_DEFLATED, 6)
    d["core3.bit"] = (big[::-1] if core == "coco" else big, zipfile.ZIP_DEFLATED, 6)
    man = "".join("%s %d %08X\n" % (k, len(v[0]), zlib.crc32(v[0])) for k, v in sorted(d.items()))
    allm = dict(d); allm["MANIFEST.TXT"] = (man.encode(), zipfile.ZIP_DEFLATED, 6)
    allm["extra.txt"] = (b"not in the manifest\n", zipfile.ZIP_DEFLATED, 6)     # a member the manifest does not list
    z = zipfile.ZipFile("%s/D32Next-1.2-%s.zip" % (out, "Dragon" if core == "dragon" else "CoCo"), "w")
    z.writestr(zipfile.ZipInfo("GUIDE.md", (2026, 12, 14, 12, 0, 0)), b"guide", zipfile.ZIP_DEFLATED)
    z.writestr(zipfile.ZipInfo("FIXCAS.DOT", (2026, 12, 14, 12, 0, 0)), fixcas, zipfile.ZIP_DEFLATED)    # top level: the installer puts it in C:/dot/FIXCAS
    for k in ("machines/", "machines/%s/" % core, "machines/%s/carts/" % core):
        zi = zipfile.ZipInfo(k, (2026, 12, 14, 12, 0, 0)); zi.external_attr = 0o40755 << 16; z.writestr(zi, b"")
    for k, (data, t, lvl) in allm.items():
        z.writestr(info("machines/%s/%s" % (core, k), t, lvl), data, t, lvl)
    z.close()
    for k, (data, t, lvl) in allm.items():
        p = "%s/%s/%s" % (out, core, k); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "wb").write(data)
os.makedirs(out + "/rom", exist_ok=True)
roms = {"d32.rom": rb(16384), "ddos10.rom": rb(8192), "d64_1.rom": rb(16384), "bas13.rom": rb(8192)}
z = zipfile.ZipFile(out + "/roms.zip", "w")
z.writestr("junk.txt", b"junk" * 100, zipfile.ZIP_DEFLATED)
for i, (k, v) in enumerate(roms.items()):
    z.writestr(k, v, zipfile.ZIP_DEFLATED if i % 2 == 0 else zipfile.ZIP_STORED)
    open(out + "/rom/" + k, "wb").write(v)
z.close()
