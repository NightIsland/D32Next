#!/bin/sh
# package.sh - assemble the Next SD-card tree for D32Next (GPLv3).
#
#   tools/next/package.sh BITSTREAM ROMDIR OUTDIR
#
#   BITSTREAM  build/ks3*/ks3_top.bit from tools/vivado/build.tcl
#   ROMDIR     local directory holding d32.rom (16 KiB) and ddos10.rom (8 KiB),
#              optionally ddos12a.rom (DragonDOS 1.2a, 8 KiB: copied too) and
#              the Dragon 64 pair d64_1.rom + d64_2.rom (16 KiB each, M6:
#              copied if both are there)
#              (ROMs are never in git; a standalone bitstream already holds
#              them, the files are copied anyway); ROMDIR "none" = the public
#              package: no ROMs are checked or copied, d32next.cfg names none
#   OUTDIR     created: OUTDIR/machines/DIR/{core3.bit, core.cfg,
#              d32next.cfg, README.txt, d32mon.bin, fastfp.pat (M10.4: needs
#              lwasm, $LWASM or $D32_REF/tools/bin), d32.rom, ddos10.rom,
#              carts/, disks/, tapes/}
#   DIR, NAME  optional: core directory (default dragon) and menu name
#              (default "Dragon 32/64"), e.g. a second build on the same card
#              (the frame buffer builds are not shipped: release.sh).  romsimp: d32next.cfg
#              (the settings, core.cfg resource=d32next.cfg,15) only in the
#              family folder (dragon, coco); another DIR (e.g. an fb build) uses
#              the family folder's ROMs and settings: no d32next.cfg and no
#              resource= line there
#   NXI_IMAGE=pic.png  (environment) splash for the 26.11 core browser
#              (core.nxi via tools/next/mknxi.py); default: the user's own machine,
#              tools/next/splash/dragon.png or coco.png
#   MACHINE=coco (environment, M7) a CoCo bitstream (D32_MACHINE=coco):
#              DIR default coco, NAME "Tandy CoCo 1/2", ROMDIR must hold
#              extbas11.rom, bas13.rom and disk11.rom (8 KiB each), core.cfg
#              from tools/next/core_coco.cfg, media:
#              carts/TESTAUTO.ROM, TESTEXEC.ROM, tapes/TESTMC.CAS
#
# The media directories get our own test files (docs/TESTPLAN.md):
# carts/TESTAUTO.ROM, TESTEXEC.ROM (tools/cart/mkcart.py), disks/TEST.DSK
# (tools/dos/mkdisk.py --test), tapes/TEST.CAS (tools/next/mkcas.py).
# The core's media menu (F11) reads media from either card; these are on the
# card with machines/DIR/ (the core's boot card C:; the menu starts on the other, D:).
#
# OUTDIR/machines/DIR/VERSION.TXT (one line: VERSION, environment, default
# "dev") and MANIFEST.TXT ("file size CRC-32" per file of the folder, itself
# excepted): INSTALL.NEX checks the files against it and reads the installed
# version from VERSION.TXT (docs/investigations/installer-c.md).
# OUTDIR/FIXCAS.DOT: the tape fixer, a dot command (tools/next/fixcas/, built by its
# build.sh with z88dk and committed): a copy of a .CAS with short leaders lengthened
# and an end byte added (GUIDE.md section 8); the user copies it to C:/dot/FIXCAS.
#
# Copy OUTDIR/machines onto the root of the Next SD card, or run INSTALL.NEX
# (built by release.sh, not here) on the Next (GUIDE.md section 3).
set -e
[ $# -ge 3 ] && [ $# -le 5 ] || { sed -n '2,49p' "$0"; exit 2; }
bit=$1; roms=$2; out=$3
pub=; [ "$roms" = none ] && pub=1
here=$(cd "$(dirname "$0")" && pwd)
root=$here/../..
size() { wc -c < "$1" | tr -d ' '; }
crc() { python3 -c 'import sys, zlib; print("%08X" % zlib.crc32(open(sys.argv[1], "rb").read()))' "$1"; }
# Vivado 2026.1 writes a ~200-byte .bit header (field a "ks3_top;...;SW_HDR_SHA256=..."),
# the sync word lands past byte 500, and the Next firmware (tbblue cores.c) needs
# a short header and files a core under the design name in field a.  cores()
# writes $d/core3.bit (26.11 firmware, KS3; no core.bit or core2.bit: an older
# board, issue 2/3/4, must never be offered a KS3 bitstream) with the short header:
# a = "d32_DIR;UserID=<version, see below>", Vivado's b/c/d, the payload unchanged; then
# checks every core in OUTDIR: sync word in the first 512 bytes, a unique
# d32_ name per folder, the new payload identical to Vivado's.
cores() {
    python3 - "$bit" "$d" <<'PY'
import sys, glob, os
pre, sync = bytes.fromhex('00090ff00ff00ff00ff0000001'), bytes.fromhex('aa995566')
def parse(b):
    p, f = 13, {}
    while b[p] != ord('e'):
        n = int.from_bytes(b[p+1:p+3], 'big'); f[chr(b[p])] = b[p+3:p+3+n]; p += 3 + n
    assert b[:13] == pre and int.from_bytes(b[p+1:p+5], 'big') == len(b) - p - 5, 'not a Xilinx .bit'
    return f, b[p+5:]
src, d = sys.argv[1:]
f, data = parse(open(src, 'rb').read())
# TBBLUE.FW 1.48+ reads the core's version from the UserID (Phoebus, corever
# 1.1): two decimal digits per group, so 1.2 = 01020000 (shown 1.02.00) and
# 1.10 = 01100000; anything but a plain release version (dev, 1.2-test) stays
# 0XFFFFFFFF, "no version".  Keep the d32_ design names: the firmware matches
# a core file to a flashed core by its design name.
v = os.environ.get('VERSION', '').split('.')
uid = ''.join('%02d' % int(g) for g in v + ['0'] * (4 - len(v))) if 1 <= len(v) <= 4 and all(g.isdigit() and len(g) <= 2 for g in v) else '0XFFFFFFFF'
f['a'] = b'd32_%s;UserID=%s\0' % (os.path.basename(d).encode(), uid.encode())
hdr = pre + b''.join(k.encode() + len(v).to_bytes(2, 'big') + v for k, v in sorted(f.items()))
open(os.path.join(d, 'core3.bit'), 'wb').write(hdr + b'e' + len(data).to_bytes(4, 'big') + data)
seen = {}
assert not glob.glob(os.path.join(d, 'core.bit')) and not glob.glob(os.path.join(d, 'core2.bit')), d + ': core.bit / core2.bit must not be shipped'
for c in sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(d)), '*', 'core*.bit'))):
    b = open(c, 'rb').read(); g, p = parse(b); n = g['a'].split(b';')[0].decode(); here = os.path.dirname(c)
    assert 0 <= b.find(sync) < 512, '%s: sync word at %d' % (c, b.find(sync))
    assert n.startswith('d32_') and seen.setdefault(n, here) == here, '%s: core name %s missing or not unique' % (c, n)
    assert os.path.realpath(here) != os.path.realpath(d) or p == data, c + ': payload differs from ' + src
PY
}
# core.cfg (template $1) and, in the family folder, d32next.cfg with the
# lines $2...: ROM names when the package has the ROMs, else blank
cfgs() {
    t=$1; shift
    if [ "$dir" = "${MACHINE:-dragon}" ]; then
        sed "s|^name=.*|name=$name|" "$t" > "$d/core.cfg"
        printf '%s\n' "$@" > "$d/d32next.cfg"
    else sed "s|^name=.*|name=$name|; /^resource=d32next.cfg/d" "$t" > "$d/core.cfg"; fi
    grep -q "^name=$name\$" "$d/core.cfg" || { echo "core.cfg: name line missing" >&2; exit 1; }
}
installer() {
    v=${VERSION:-dev}; echo "$v" > "$d/VERSION.TXT"
    (cd "$d" && find . -type f ! -name MANIFEST.TXT | sed 's|^\./||' | LC_ALL=C sort | while read -r f; do
        echo "$f $(size "$f") $(crc "$f")"; done) > "$d/MANIFEST.TXT"
    install -m 644 "$here/fixcas/FIXCAS.DOT" "$out/"
}
if [ "${MACHINE:-dragon}" = coco ]; then           # M7: the CoCo bitstream
    dir=${4:-coco}; name=${5:-Tandy CoCo 1/2}; d=$out/machines/$dir
    [ -f "$bit" ] || { echo "no bitstream: $bit" >&2; exit 1; }
    [ -n "$pub" ] || for r in extbas11.rom:A82A6254 bas13.rom:D8F4D15E disk11.rom:0B9C5415; do
        f=$roms/${r%%:*}
        [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }
        [ "$(size "$f")" = 8192 ] && [ "$(crc "$f")" = "${r##*:}" ] || { echo "$f: want 8192 bytes, CRC-32 ${r##*:}" >&2; exit 1; }
    done
    mkdir -p "$d/carts" "$d/disks" "$d/tapes"
    cores
    cp "$root/fw/d32mon.bin" "$d/"              # M11: the CPU debug monitor (F9)
    python3 "$root/tools/fastfp/mkpat.py" "$d/fastfp.pat"   # M10.4: fast FP multiply in turbo (only our bytes; patcher in d32mon.bin)
    if [ -n "$pub" ]; then cfgs "$here/core_coco.cfg" machine=coco ext= rom= dos=
    else cfgs "$here/core_coco.cfg" machine=coco ext=extbas11.rom rom=bas13.rom dos=disk11.rom; fi
    python3 "$here/mknxi.py" "${NXI_IMAGE:-$here/splash/coco.png}" "$d/core.nxi"
    python3 "$root/tools/cart/mkcart.py" auto "$d/carts/TESTAUTO.ROM"
    python3 "$root/tools/cart/mkcart.py" exec "$d/carts/TESTEXEC.ROM"
    python3 "$root/tools/tape/mkcas.py" mc "$d/tapes/TESTMC.CAS"
    [ -n "$pub" ] || install -m 644 "$roms/extbas11.rom" "$roms/bas13.rom" "$roms/disk11.rom" "$d/"
    cat > "$d/README.txt" <<EOF
D32Next - Tandy CoCo 1/2 core for the ZX Spectrum Next (KS3), GPLv3
Built $(date -u +%Y-%m-%d) from $(cd "$here/../.." && git describe --always --dirty 2>/dev/null || echo unknown)
Bitstream: $(basename "$bit"), $(size "$bit") bytes

A 64K CoCo 2 (XRoar's "cocous": NTSC, 720x480p60 on HDMI; or a PAL build).
ROMs: the core loads the files named in machines/coco/d32next.cfg (ext=,
rom=, dos=), usually extbas11.rom (Extended Colour BASIC 1.1),
bas13.rom (Colour BASIC 1.3) and disk11.rom (RS-DOS 1.1) in machines/coco/.
Choose them on the media menu's ROM page, which opens by itself while no
BASIC ROM is chosen, or let INSTALL.NEX find them and fill them in.$([ -n "$pub" ] && printf '\nNo ROMs are included: copy your own into machines/coco/ (GUIDE.md section 2).')
Keep this folder on the Next's boot card (C:): the core reads its ROMs and
settings from there only; a ROM on the other card is used only if you choose
it on the ROM page.
Media menu: F11 or NMI+M, as on the Dragon core.  "New disk" makes a blank
.DSK (35/40/80 tracks); DSKINI0 formats it.  "Artefacts" switches the PMODE 4
artefact colours (off, blue/red, red/blue).
carts/  TESTAUTO.ROM starts by itself; TESTEXEC.ROM: EXEC 49152
tapes/  TESTMC.CAS: CLOADM then EXEC (prints MC LOADED OK)
Keys: as the Dragon core (F1 back to the Next, F4/F12 reset, F2 VGA 15/31
kHz, F7 scanlines, F10 diagnostics).  BREAK = Esc, CLEAR = Home.
EOF
    installer
    echo "SD tree in $d:"; ls -lR "$d"; exit 0
fi
dir=${4:-dragon}; name=${5:-Dragon 32/64}
d=$out/machines/$dir

[ -f "$bit" ] || { echo "no bitstream: $bit" >&2; exit 1; }
opt=
[ -f "$roms/ddos12a.rom" ] && opt=ddos12a.rom:8192:D4041F0A
# Dragon 64 (M6): XRoar's crclist d64_1 / d64_2 (60A4634C is the one tested)
[ -f "$roms/d64_1.rom" ] && [ -f "$roms/d64_2.rom" ] && opt="$opt d64_1.rom:16384:84F68BF9/60A4634C/EE33AE92 d64_2.rom:16384:17893A42/1660AE35"
[ -n "$pub" ] || for r in d32.rom:16384:E3879310 ddos10.rom:8192:B44536F6 $opt; do
    n=${r%%:*}; c=${r##*:}; l=${r#*:}; l=${l%:*}; f=$roms/$n
    [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }
    [ "$(size "$f")" = "$l" ] || { echo "$f: $(size "$f") bytes, want $l" >&2; exit 1; }
    case "/$c/" in *"/$(crc "$f")/"*) ;; *) echo "$f: CRC-32 $(crc "$f"), want $c (the build is tested with that ROM)" >&2; exit 1 ;; esac
done

mkdir -p "$d/carts" "$d/disks" "$d/tapes"
cores                               # core3.bit (26.11 firmware: issue 5 loads core3.bit)
cp "$root/fw/d32mon.bin" "$d/"       # M11: the CPU debug monitor overlay (F9; fw/Makefile)
python3 "$root/tools/fastfp/mkpat.py" "$d/fastfp.pat"   # M10.4: fast FP multiply in turbo (only our bytes; patcher in d32mon.bin)
if [ -n "$pub" ]; then cfgs "$here/core.cfg" machine=d32 rom= dos= d64rom1= d64rom2=
else case "$opt" in
    *d64_1*) cfgs "$here/core.cfg" machine=d32 rom=d32.rom dos=ddos10.rom d64rom1=d64_1.rom d64rom2=d64_2.rom ;;
    *) cfgs "$here/core.cfg" machine=d32 rom=d32.rom dos=ddos10.rom d64rom1= d64rom2= ;;
esac; fi
python3 "$here/mknxi.py" "${NXI_IMAGE:-$here/splash/dragon.png}" "$d/core.nxi"
python3 "$root/tools/cart/mkcart.py" auto "$d/carts/TESTAUTO.ROM"
python3 "$root/tools/cart/mkcart.py" exec "$d/carts/TESTEXEC.ROM"
python3 "$root/tools/dos/mkdisk.py" "$d/disks/TEST.DSK" --test
python3 "$root/tools/next/mkcas.py" "$d/tapes/TEST.CAS"
[ -n "$pub" ] || install -m 644 "$roms/d32.rom" "$roms/ddos10.rom" $(for r in $opt; do echo "$roms/${r%%:*}"; done) "$d/"
cat > "$d/README.txt" <<EOF
D32Next - Dragon 32 core for the ZX Spectrum Next (KS3), GPLv3
Built $(date -u +%Y-%m-%d) from $(cd "$here/../.." && git describe --always --dirty 2>/dev/null || echo unknown)
Bitstream: $(basename "$bit"), $(size "$bit") bytes

Files: core3.bit (System/Next 26.11 firmware on KS3),
core.cfg, d32next.cfg (settings), $([ -n "$pub" ] && echo "core.nxi, d32mon.bin.  No ROMs are included: copy your own into
machines/dragon/ (GUIDE.md section 2): ")d32.rom (Dragon 32 BASIC, CRC-32 E3879310), ddos10.rom
(DragonDOS 1.0, CRC-32 B44536F6)$(case "$opt" in *ddos12a*) echo ", ddos12a.rom (DragonDOS 1.2a, D4041F0A)";; esac)$(case "$opt" in *d64_1*) echo ", d64_1.rom + d64_2.rom (Dragon 64 BASIC)";; esac).

ROMs: the core loads the files named in machines/dragon/d32next.cfg: rom= (Dragon 32 BASIC), dos= (none: no DOS), d64rom1=/d64rom2=
(Dragon 64).  A name alone is a file in machines/dragon/.  Choose them on the
media menu's ROM page (F11, "ROMs"), which opens by itself while no BASIC ROM
is chosen, or let INSTALL.NEX find your ROMs and fill the names in.
Changing a ROM restarts the Dragon (cold reset, memory cleared).  Known ROMs
are checked by CRC-32; another file is used with a warning on the menu.
Keep this folder on the Next's boot card (C:): the core reads its ROMs and
settings from there only; a ROM on the other card (D:) is used only if you
choose it on the ROM page (shown there as "D:...").
Dragon 64: the menu's "Machine" row switches between Dragon 32 and Dragon 64
(saved as machine=d32 / machine=d64; cold reset).  The Dragon 64 needs its
two ROMs (IC17, 32K-mode BASIC and IC18, 64K-mode BASIC; chosen on the ROM
page's Dragon 64 line, e.g. d64_1.rom, which takes d64_2.rom with it);
without them it stays a Dragon 32 and the menu says so.  EXEC (no address)
starts the Dragon 64's 64K mode.
$([ "$dir" = dragon ] && printf '%s\n' 'core.cfg loads d32next.cfg for the core (resource=d32next.cfg,15): the Next' 'firmware stops with "ERROR" if that file is missing, so keep it.')
carts/  8 or 16 KiB cartridge ROMs
        TESTAUTO.ROM starts by itself; TESTEXEC.ROM: EXEC 49152
disks/  DragonDOS images: VDK, or raw 180/360/720 KiB
        TEST.DSK: DIR, LOAD"HELLO", RUN -> LOADED OK 42
tapes/  .CAS cassette images up to 400 KiB
        TEST.CAS: CLOAD"HELLO", RUN -> TAPE OK 42; CLOADM"BYTES"
Media menu: F11 or NMI+M (the Dragon pauses while it is open).  Drives 1-4,
tape and cartridge: Enter = choose a file (both SD cards), Backspace =
eject, "Rewind tape".  Disk writes are saved to the image file about 2 s
after the last write, on eject, and before F1 / RESET-held returns to the
Next (read-only files and write-protected VDKs are never written).  The
last media are remounted at start-up (d32next.cfg).  Loading or removing a
cartridge resets the Dragon; without one, DragonDOS 1.0 is in the slot.
"New disk" creates a blank VDK (40/80 tracks, 1/2 sides) on the other
SD card (D:; the boot card C: if there is only one) and mounts it (then DSKINIT it).  "New tape" / "Record" saves CSAVE /
CSAVEM output to a .CAS file on the card (written ~2 s after the motor stops,
on eject and before F1).

Keys: F1 / NMI+1 / RESET held 1 s = back to the Next.  F4, F12, NMI+4,
RESET short = Dragon reset.  F2 / NMI+2 = VGA 15/31 kHz.  F7 / NMI+7 =
scanlines.  Hold NMI while the core starts, or press NMI+D or F10, for the
diagnostics screen.  Test checklist: docs/TESTPLAN.md in the source.
EOF
installer
echo "SD tree in $d:"
ls -lR "$d"
