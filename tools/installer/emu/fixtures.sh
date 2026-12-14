#!/bin/sh
# fixtures.sh DEST : the card folders and ROM files the choice-screen walks (shots 19-22) copy beside INSTALL.NEX
# (EXTRA="..." of run.sh).  ROMs come from the local ROM set (/home/claude/d32next/roms, never committed).
#   DEST/inst-<d>-<c>/machines : what is installed; <d>, <c> = none | 11 (core.cfg + VERSION.TXT 1.1) | 12 | 99 (newer)
#   DEST/rom-<set>/            : ROM files (set: all | d32 | d64 | ddos | color | coco | zip) to put beside INSTALL.NEX
set -e
d=${1:?dest}; r=${ROMS:-/home/claude/d32next/roms}
rm -rf "${d:?}"; mkdir -p "$d"
for dv in none 11 12 99; do for cv in none 11 12 99; do
  m=$d/inst-$dv-$cv/machines; mkdir -p "$m"
  for c in dragon:$dv coco:$cv; do
    n=${c%%:*}; v=${c##*:}; [ "$v" = none ] && continue
    mkdir -p "$m/$n"; echo "core=$n" >"$m/$n/core.cfg"
    case $v in 11) ;; 12) echo 1.2 >"$m/$n/VERSION.TXT" ;; 99) echo 9.9 >"$m/$n/VERSION.TXT" ;; esac
    [ $v = 11 ] && echo 1.1 >"$m/$n/VERSION.TXT"
  done
done; done
mk() { mkdir -p "$d/rom-$1"; shift; for f in "$@"; do cp "$r/$f" "$d/rom-$s/"; done; }
s=all;   mk all d32.rom d64_1.rom d64_2.rom ddos10.rom bas13.rom extbas11.rom disk11.rom
s=d32;   mk d32 d32.rom
s=d64;   mk d64 d64_1.rom d64_2.rom
s=ddos;  mk ddos ddos10.rom
s=color; mk color bas13.rom
s=coco;  mk coco bas13.rom extbas11.rom disk11.rom
#   DEST/inst-same-<c>/machines: the Dragon core as the package has it (same version, files match): c = none | same (CoCo too)
#   DEST/inst-none-same/machines: only the CoCo core as the package has it
z=${ZIPS:-/home/claude/inst-pkg}
same() { python3 -I - "$1" "$2" "$z" <<'PY'
import sys, zipfile, os
dest, cores, z = sys.argv[1], sys.argv[2].split(","), sys.argv[3]
for c in cores:
    zf = zipfile.ZipFile("%s/D32Next-1.2-test-%s.zip" % (z, "Dragon" if c == "dragon" else "CoCo"))
    for i in zf.infolist():
        p = i.filename.split("/")
        if len(p) == 3 and p[0] == "machines" and p[1] == c and p[2] and p[2] != "d32next.cfg":
            os.makedirs(os.path.join(dest, "machines", c), exist_ok=True)
            open(os.path.join(dest, "machines", c, p[2]), "wb").write(zf.read(i))
PY
}
same "$d/inst-same-none" dragon
same "$d/inst-same-same" dragon,coco
same "$d/inst-none-same" coco
# DEST/rom-zip/roms.zip: a zip that is not a D32Next package, with Dragon 64 ROM 1 and DragonDOS
mkdir -p "$d/rom-zip"; python3 -I - "$r" "$d/rom-zip/roms.zip" <<'PY'
import sys, zipfile
z = zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED)
for n in ("d64_1.rom", "ddos10.rom"): z.write(sys.argv[1] + "/" + n, n)
z.close()
PY
# DEST/ch-tree: folders for the file chooser walks (23-chooser-*), copied beside INSTALL.NEX (the folder the chooser opens in):
#   ROMS: every ROM, BAD.ROM (16 KiB, no known CRC, no ROM content), EIGHT.ROM (8 KiB), ROMS.ZIP (d64_1, ddos10, bas13), NOTES.TXT (not listed), DEEP/X.ROM
#   SWAP: the Dragon 64 pair; MANY: 20 small files (paging); FOLDERAA/FOLDERBB/FOLDERCC/FOLDERDD: a file whose path is over 39 characters, FOLDEREE under it (a path over 37: not entered)
t=$d/ch-tree; mkdir -p "$t/ROMS/DEEP" "$t/SWAP" "$t/MANY" "$t/FOLDERAA/FOLDERBB/FOLDERCC/FOLDERDD/FOLDEREE"
for n in d32 d64_1 d64_2 ddos10 bas13 extbas11 disk11; do cp "$r/$n.rom" "$t/ROMS/"; done
python3 -I - "$r" "$t" <<'PY'
import sys, zipfile, os
r, t = sys.argv[1:]
open(t + "/ROMS/BAD.ROM", "wb").write(bytes((i * 31 + 7) & 0x7F for i in range(16384)))
open(t + "/ROMS/EIGHT.ROM", "wb").write(bytes((i * 17 + 3) & 255 for i in range(8192)))
open(t + "/ROMS/NOTES.TXT", "w").write("not a ROM\n")
open(t + "/ROMS/DEEP/X.ROM", "wb").write(open(r + "/d32.rom", "rb").read())
z = zipfile.ZipFile(t + "/ROMS/ROMS.ZIP", "w", zipfile.ZIP_DEFLATED)
for n in ("d64_1.rom", "ddos10.rom", "bas13.rom"): z.write(r + "/" + n, n)
z.close()
for n in ("d64_1.rom", "d64_2.rom"): open(t + "/SWAP/" + n.upper(), "wb").write(open(r + "/" + n, "rb").read())
for i in range(20): open(t + "/MANY/F%02d.ROM" % i, "wb").write(bytes([i]) * 100)
open(t + "/FOLDERAA/FOLDERBB/FOLDERCC/FOLDERDD/ABCDEFGH.ROM", "wb").write(open(r + "/d32.rom", "rb").read())
PY
