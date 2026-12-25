#!/bin/sh
# release.sh - the public D32Next release zips (GPLv3): no ROMs, no ROM-derived data.
#
#   tools/next/release.sh VERSION BUILDDIR OUTDIR
#
#   VERSION   e.g. 1.2 (VERSION.TXT in each core folder; INSTALL.NEX takes its version from the zip names)
#   BUILDDIR  the Vivado outputs of tools/vivado/build.tcl (README.md, "Building the bitstreams"):
#             ks3/ks3_top.bit (Dragon) and coco/ks3_top.bit (CoCo, D32_MACHINE=coco);
#             the frame buffer builds (D32_FB=1) are not shipped (user, 1 Dec:
#             known faults, docs/ISSUES.md)
#             "none" = the source zip only
#   OUTDIR    gets (installer spec, docs/investigations/installer-c.md)
#             D32Next-VERSION-Dragon.zip and D32Next-VERSION-CoCo.zip, each:
#             machines/<core>/ with MANIFEST.TXT and VERSION.TXT (tools/next/package.sh
#             with ROMDIR "none": no ROMs, d32next.cfg with none chosen),
#             FIXCAS.DOT, README.txt, GUIDE.md, RELEASE-NOTES.md, COPYING;
#             INSTALL.NEX beside the two zips, never inside them (built from
#             tools/installer: it carries the zips' size and CRC-32, so
#             tools/installer/pkgsums.h is regenerated here: commit it; needs
#             z88dk, see tools/installer/Makefile);
#             D32Next-VERSION-src.zip (git archive of HEAD as core-<hash>/; the
#             repo holds no ROM-derived data: the sim Makefiles make XRoar's golden
#             traces from roms/ on first use)
#
# A private tester package with ROMs is still tools/next/package.sh with a ROMDIR.
set -e
[ $# = 3 ] || { sed -n "2,25p" "$0"; exit 2; }
ver=$1; bld=$2; out=$(mkdir -p "$3" && cd "$3" && pwd)
root=$(cd "$(dirname "$0")/../.." && pwd)
# every tracked name must check out on Windows and macOS too (25 Dec: fw/con.c broke
# Git for Windows clones: CON, PRN, AUX, NUL, COM1-9, LPT1-9 are reserved names there)
bad=$(git -C "$root" ls-files | grep -i -E '(^|/)(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.[^/]*)?$|[:*?"<>|\\]|[. ]$' || true)
[ -z "$bad" ] || { echo "release: names that Windows can't check out: $bad" >&2; exit 1; }
dup=$(git -C "$root" ls-files | tr 'A-Z' 'a-z' | sort | uniq -d)
[ -z "$dup" ] || { echo "release: names that differ only in case: $dup" >&2; exit 1; }
h=$(git -C "$root" rev-parse --short HEAD)
git -C "$root" diff --quiet HEAD || echo "warning: uncommitted changes are not in the source zip (HEAD $h)" >&2

rm -f "$out/D32Next-$ver-src.zip"
git -C "$root" archive --format=zip --prefix="core-$h/" -o "$out/D32Next-$ver-src.zip" HEAD
echo "source: $out/D32Next-$ver-src.zip (core-$h/)"
[ "$bld" = none ] && exit 0

export VERSION=$ver
for m in dragon:Dragon:ks3 coco:CoCo:coco; do
    c=${m%%:*}; n=${m#*:}; n=${n%:*}; s=$out/D32Next-$ver-$n; rm -rf "$s" "$s.zip"; mkdir -p "$s"
    MACHINE=$c sh "$root/tools/next/package.sh" "$bld/${m##*:}/ks3_top.bit" none "$s" > /dev/null
    cp "$root/docs/GUIDE.md" "$root/docs/RELEASE-NOTES.md" "$root/COPYING" "$s/"
    cat > "$s/README.txt" <<EOF
D32Next $ver - the $n core for the ZX Spectrum Next KS3 (two zips: Dragon 32/64,
Tandy CoCo 1/2).  By Claude Opus and Ian Wellock.  GPLv3 (COPYING).
Built $(date -u +%Y-%m-%d) from $h.

Installing: put INSTALL.NEX and the D32Next zips in one folder on either SD
card, open INSTALL.NEX in the Browser and follow the screens.  It checks the
zips and your card, asks what to install, installs to C:/machines (BREAK
stops it and puts the old core back), then finds your ROM files (in its
folder, or choose them with its file chooser; no ROMs are included) and sets
them.  Your settings, disks, tapes and ROMs are kept.  Running it again
updates safely.
By hand: copy the machines folder onto the root of the boot card, then your
ROM files into machines/$c/ (GUIDE.md sections 2 and 3).
A tape image that gives ?IO ERROR or never finishes loading: FIXCAS.DOT
makes a copy that loads (INSTALL.NEX puts it in C:/dot as FIXCAS; GUIDE.md section 8).
What is new and what is known: RELEASE-NOTES.md.
Source code: D32Next-$ver-src.zip (core-$h/).
EOF
    bad=$(find "$s" -name '*.rom'; grep '^resource=' "$s/machines/$c/core.cfg" | grep -v '^resource=d32next.cfg,15$' || :
        grep -lE '^(rom|dos|ext|d64rom1|d64rom2)=.' "$s/machines/$c/d32next.cfg" || :)
    [ -z "$bad" ] || { echo "ROMs, ROM resource= lines or ROM names in the package: $bad" >&2; exit 1; }
    (cd "$s" && zip -qr "$s.zip" .)
    echo "SD package: $s.zip"; (cd "$s" && find . -type f | sort)
done
# INSTALL.NEX carries the size and CRC-32 of these two zips, so it goes beside them, never inside
sh "$root/tools/installer/mkpkgsums.sh" "$out/D32Next-$ver-Dragon.zip" "$out/D32Next-$ver-CoCo.zip" > "$root/tools/installer/pkgsums.h"
make -s -C "$root/tools/installer" clean nex > /dev/null
cp "$root/tools/installer/build/INSTALL.NEX" "$out/INSTALL.NEX"
echo "installer: $out/INSTALL.NEX (pkgsums.h regenerated: commit it)"
