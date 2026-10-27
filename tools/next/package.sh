#!/bin/sh
# package.sh - assemble the Next SD-card tree for D32Next (GPLv3).
#
#   tools/next/package.sh BITSTREAM ROMDIR OUTDIR
#
#   BITSTREAM  build/ks3*/ks3_top.bit from tools/vivado/build.tcl
#   ROMDIR     local directory holding d32.rom (16 KiB) and ddos10.rom (8 KiB)
#              (ROMs are never in git; a standalone bitstream already holds
#              them, the files are copied anyway)
#   OUTDIR     created: OUTDIR/machines/DIR/{core.bit, core2.bit, core.cfg,
#              README.txt, d32.rom, ddos10.rom, carts/, disks/, tapes/}
#   DIR, NAME  optional: core directory (default dragon) and menu name
#              (default "Dragon 32"), e.g. dragonfb "Dragon 32 HDMI-FB" to
#              keep a second build on the same card
#
# The media directories get our own test files (docs/TESTPLAN.md):
# carts/TESTAUTO.ROM, TESTEXEC.ROM (tools/cart/mkcart.py), disks/TEST.DSK
# (tools/dos/mkdisk.py --test), tapes/TEST.CAS (tools/next/mkcas.py).
#
# Copy OUTDIR/machines onto the root of the Next SD card.
set -e
[ $# -ge 3 ] && [ $# -le 5 ] || { sed -n '2,23p' "$0"; exit 2; }
bit=$1; roms=$2; out=$3; dir=${4:-dragon}; name=${5:-Dragon 32}
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../..
d=$out/machines/$dir

[ -f "$bit" ] || { echo "no bitstream: $bit" >&2; exit 1; }
size() { wc -c < "$1" | tr -d ' '; }
crc() { python3 -c 'import sys, zlib; print("%08X" % zlib.crc32(open(sys.argv[1], "rb").read()))' "$1"; }
for r in d32.rom:16384:E3879310 ddos10.rom:8192:B44536F6; do
    n=${r%%:*}; c=${r##*:}; l=${r#*:}; l=${l%:*}; f=$roms/$n
    [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }
    [ "$(size "$f")" = "$l" ] || { echo "$f: $(size "$f") bytes, want $l" >&2; exit 1; }
    [ "$(crc "$f")" = "$c" ] || { echo "$f: CRC-32 $(crc "$f"), want $c (the build is tested with that ROM)" >&2; exit 1; }
done

mkdir -p "$d/carts" "$d/disks" "$d/tapes"
cp "$bit" "$d/core.bit"
cp "$bit" "$d/core2.bit"            # name used by KS2 forked firmware (QL core)
sed "s/^name=.*/name=$name/" "$here/core.cfg" > "$d/core.cfg"
python3 "$root/tools/cart/mkcart.py" auto "$d/carts/TESTAUTO.ROM"
python3 "$root/tools/cart/mkcart.py" exec "$d/carts/TESTEXEC.ROM"
python3 "$root/tools/dos/mkdisk.py" "$d/disks/TEST.DSK" --test
python3 "$root/tools/next/mkcas.py" "$d/tapes/TEST.CAS"
install -m 644 "$roms/d32.rom" "$roms/ddos10.rom" "$d/"
cat > "$d/README.txt" <<EOF
D32Next - Dragon 32 core for the ZX Spectrum Next (KS3), GPLv3
Built $(date -u +%Y-%m-%d) from $(cd "$here/../.." && git describe --always --dirty 2>/dev/null || echo unknown)
Bitstream: $(basename "$bit"), $(size "$bit") bytes

Files: core.bit (core2.bit = same, for firmware that expects that name),
core.cfg, d32.rom (Dragon 32 BASIC, CRC-32 E3879310), ddos10.rom
(DragonDOS 1.0, CRC-32 B44536F6).
carts/  16 KiB cartridge ROMs (double 8 KiB images), 8.3 names
        TESTAUTO.ROM starts by itself; TESTEXEC.ROM: EXEC 49152
disks/  180 KiB DragonDOS images (40 track single sided), 8.3 names
        TEST.DSK: DIR, LOAD"HELLO", RUN -> LOADED OK 42
tapes/  .CAS cassette images up to 192 KiB, 8.3 names
        TEST.CAS: CLOAD"HELLO", RUN -> TAPE OK 42; CLOADM"BYTES"
Choose a disk OR a tape at launch, not both.  Without a cartridge,
DragonDOS 1.0 is in the cartridge slot (disk or not).  Disk writes stay in
the Next's memory (lost when the core restarts).  The tape plays while the
Dragon's motor is on; a Dragon reset keeps its position, restarting the
core rewinds it.

Keys: F1 / NMI+1 / RESET held 1 s = back to the Next.  F4, F12, NMI+4,
RESET short = Dragon reset.  F2 / NMI+2 = VGA 15/31 kHz.  F7 / NMI+7 =
scanlines.  Hold NMI while the core starts, or press NMI+D or F10, for the
diagnostics screen.  Test checklist: docs/TESTPLAN.md in the source.
EOF
echo "SD tree in $d:"
ls -lR "$d"
