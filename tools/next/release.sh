#!/bin/sh
# release.sh - the public D32Next release zips (GPLv3): no ROMs, no ROM-derived data.
#
#   tools/next/release.sh VERSION BUILDDIR OUTDIR
#
#   VERSION   e.g. 1.0-RC1
#   BUILDDIR  the Vivado outputs of tools/vivado/build.tcl (README.md, "Building the bitstreams"):
#             ks3/ks3_top.bit (Dragon) and coco/ks3_top.bit (CoCo, D32_MACHINE=coco),
#             optional ks3-fb/ and coco-fb/ (D32_FB=1: machines/dragonfb, cocofb);
#             "none" = the source zip only
#   OUTDIR    gets D32Next-VERSION-KS3.zip (machines/ for the SD card's root,
#             INSTALL.BAS + INSTALL.TXT (the installer, run on the Next; needs txt2bas,
#             see package.sh), README.txt, GUIDE.md, RELEASE-NOTES.md, COPYING; tools/next/package.sh
#             with ROMDIR "none": no ROMs, d32next.cfg with none chosen) and
#             D32Next-VERSION-src.zip (git archive of HEAD as core-<hash>/, without
#             the ROM-derived golden traces and the private chat/e-mail archives)
#
# A private tester package with ROMs is still tools/next/package.sh with a ROMDIR.
set -e
[ $# = 3 ] || { sed -n '2,17p' "$0"; exit 2; }
ver=$1; bld=$2; out=$(mkdir -p "$3" && cd "$3" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
h=$(git -C "$root" rev-parse --short HEAD)
git -C "$root" diff --quiet HEAD || echo "warning: uncommitted changes are not in the source zip (HEAD $h)" >&2

rm -f "$out/D32Next-$ver-src.zip"
# sim/golden/d32_boot: XRoar's Dragon 32 cold boot (bus cycles, events, frames)
# holds ROM bytes and ROM screen output; RELEASE-NOTES "Source" says how to make it
git -C "$root" archive --format=zip --prefix="core-$h/" -o "$out/D32Next-$ver-src.zip" HEAD -- . \
    ':(exclude)sim/golden/d32_boot/bus.txt.gz' ':(exclude)sim/golden/d32_boot/events.txt.gz' \
    ':(exclude)sim/golden/d32_boot/frames.bin.gz' ':(exclude)sim/golden/d32_boot/last_frame.ppm'
echo "source: $out/D32Next-$ver-src.zip (core-$h/)"
[ "$bld" = none ] && exit 0

s=$out/D32Next-$ver-KS3; rm -rf "$s" "$s.zip"; mkdir -p "$s"
sh "$root/tools/next/package.sh" "$bld/ks3/ks3_top.bit" none "$s" > /dev/null
MACHINE=coco sh "$root/tools/next/package.sh" "$bld/coco/ks3_top.bit" none "$s" > /dev/null
[ -f "$bld/ks3-fb/ks3_top.bit" ] && sh "$root/tools/next/package.sh" "$bld/ks3-fb/ks3_top.bit" none "$s" dragonfb "Dragon 32/64 HDMI-FB" > /dev/null
[ -f "$bld/coco-fb/ks3_top.bit" ] && MACHINE=coco sh "$root/tools/next/package.sh" "$bld/coco-fb/ks3_top.bit" none "$s" cocofb "Tandy CoCo 1/2 HDMI-FB" > /dev/null
cp "$root/docs/GUIDE.md" "$root/docs/RELEASE-NOTES.md" "$root/COPYING" "$s/"
[ -f "$s/INSTALL.BAS" ] || { echo "no INSTALL.BAS: install txt2bas (npm install txt2bas@1.22.3) and set TXT2BAS" >&2; exit 1; }
cat > "$s/README.txt" <<EOF
D32Next $ver - Dragon 32/64 and Tandy CoCo 1/2 cores for the ZX Spectrum Next KS3
By Claude Opus and Ian Wellock.  GPLv3 (COPYING).  Built $(date -u +%Y-%m-%d) from $h.

Installing: unzip this onto either SD card, then on the Next open INSTALL.BAS
in the Browser.  It copies the cores to the boot card (C:), can copy your own
ROM files there too (no ROMs are included), and tidies up old copies on the
other card.  Or copy the machines folder onto the root of the boot card by
hand, then your ROM files into machines/dragon/ and machines/coco/.
GUIDE.md section 2 lists the ROMs, section 3 the installation.
$(ls "$s/machines" | grep -q fb && echo "The folders ending in fb are the fallback HDMI versions (GUIDE.md section 12).")
What is new and what is known: RELEASE-NOTES.md.
Source code: D32Next-$ver-src.zip (core-$h/).
EOF
bad=$(find "$s" -name '*.rom'; grep -l '^resource=' "$s"/machines/*/core.cfg | while read -r c; do
    grep '^resource=' "$c" | grep -qv '^resource=d32next.cfg,15$' && echo "$c" || :; done
    grep -lE '^(rom|dos|ext|d64rom1|d64rom2)=.' "$s"/machines/*/d32next.cfg || true)
[ -z "$bad" ] || { echo "ROMs, ROM resource= lines or ROM names in the package: $bad" >&2; exit 1; }
(cd "$s" && zip -qr "$s.zip" .)
echo "SD package: $s.zip"; (cd "$s" && find . -type f | sort)
