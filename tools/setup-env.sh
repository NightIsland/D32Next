#!/bin/sh
# tools/setup-env.sh - rebuild the D32Next build/test workspace after the cloud
# container is reclaimed (docs/ARCHITECTURE.md, "Rebuilding the workspace").
#   sh tools/setup-env.sh RESOURCES
# RESOURCES: a copy, in the container, of the Mac's
# Projects/D32Next/Resources with ~/mnt/TandyOS9 (= Resources/OS-9/TandyOS9)
# as RESOURCES/TandyOS9.  Items taken from it (never committed):
#   xroar-1.12.1/                pristine XRoar source  -> $D32_REF/xroar-1.12.1
#   XRoar/asm6809-2.17/          asm6809 source         -> $D32_REF/tools/bin/asm6809
#   OS-9/*.DSK *.VDK             Dragon OS-9/NitrOS-9   -> $D32_REF/os9
#   TandyOS9/OS-9 Level 1 *.zip  Tandy OS-9 L1          -> $D32_REF/os9-tandy/l1-vXX.XX.XX
#   tmgtest_v1_3.zip             Stewart Orchard's tmgtest -> $D32_REF/tmgtest
#   roms/ (dragon32 CoCo DOSes, Dragon Professional/alpha-basic.rom = d64_1),
#   CoCo2_MiSTer-master/roms/dragon_*64.v (d64_2, dragon_*64.bin)
#                                the ROM set            -> REPO/roms (worktrees: a symlink to it)
#   ZX_Spectrum_Next_FPGA-master, QL Core, BBC B and Master Core,
#   vccplusoss, DriveWire-main   reading only           -> $D32_REF/next, nextcores, dw
# From the network: apt (Ubuntu 24.04: verilator 5.020, yosys 0.33 + its ghdl
# plugin and ghdl-gcc 4.1 (VHDL libraries), as the gate logs; mtools,
# dosfstools; gcc-riscv64-unknown-elf 13.2 + picolibc for fw/), GitHub
# (lwtools, ToolShed, NitrOS-9 at the commits tools/os9l2/build.sh names), npm (txt2bas 1.22.3).
# Idempotent: what exists is kept (delete a directory to rebuild it).
#   sh tools/setup-env.sh snapshot OUTDIR [public]
# writes OUTDIR/ws.tgz.00, .01, ... (20 MiB each: device_commit_files takes
# at most 25 MB per staged file) + SHA256SUMS: a tar of
# ref/ (with ref/debs, the apt packages verilator/yosys came from),
# gatecache.txt and d32next/roms, relative to /home/claude.  It is private
# (ROMs, disks): it goes to the Mac's D32Next/workspace, never to git.
#   sh tools/setup-env.sh restore PARTS [RESOURCES]
# checks PARTS/SHA256SUMS, unpacks the parts it lists into ${ROOT:-/home/claude} and installs
# ref/debs; then rebuilds anything still missing from RESOURCES (if given).
# A missing or bad snapshot falls back to the full rebuild from RESOURCES.
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
REF=${D32_REF:-/home/claude/ref}
export D32_REF=$REF
case $1 in
snapshot)
	O=$(mkdir -p "$2" && cd "$2" && pwd); rm -f "$O"/ws.tgz.* "$O/SHA256SUMS"
	# "public" (for other developers, 26 Dec): no ROMs, no commercial disk images,
	# no other people's cores; they supply their own ROMs (names and CRCs above)
	if [ "${3:-}" = public ]; then set -- --exclude=ref/os9 --exclude=ref/os9-tandy \
		--exclude=ref/tools/src/toolshed/cocoroms --exclude=ref/nextcores --exclude=ref/zesarux ref gatecache.txt
	else set -- ref gatecache.txt d32next/roms; fi
	tar -C /home/claude -czf - "$@" | split -b 20M -d - "$O/ws.tgz."
	(cd "$O" && sha256sum ws.tgz.* > SHA256SUMS); ls -l "$O"; exit 0 ;;
restore)
	P=$(cd "$2" && pwd); ROOT=${ROOT:-/home/claude}
	if [ -f "$P/SHA256SUMS" ] && (cd "$P" && sha256sum -c --quiet SHA256SUMS); then
		mkdir -p "$ROOT"; (cd "$P" && cat $(awk '{print $2}' SHA256SUMS)) | tar -C "$ROOT" -xzf -   # only the listed parts (a longer old snapshot may have left more)
		[ "$ROOT" = /home/claude ] && { [ -d /usr/lib/ghdl/gcc/vhdl/ieee ] || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$REF"/debs/*.deb; }
		echo "setup-env: snapshot restored into $ROOT"
		[ $# -ge 3 ] || exit 0
	else echo "setup-env: no valid snapshot in $P: full rebuild" >&2; fi
	[ $# -ge 3 ] || exit 1
	shift 2 ;;
esac
RES=$(cd "$1" && pwd)
B=$REF/tools/bin; S=$REF/tools/src
mkdir -p "$B" "$S" "$REF/os9" "$REF/os9-tandy" "$REF/next" "$REF/nextcores" "$REF/dw" "$REPO/roms"

# toolchains (no Vivado here; iverilog is not used; sim/board synth/depth read the VHDL with yosys -m ghdl)
command -v verilator > /dev/null && [ -d /usr/lib/ghdl/gcc/vhdl/ieee ] && command -v mcopy > /dev/null && command -v riscv64-unknown-elf-gcc > /dev/null || {
	apt-get update -qq; mkdir -p "$REF/debs/partial"   # the .debs are kept there for the snapshot
	DEBIAN_FRONTEND=noninteractive apt-get install -y -qq -o Dir::Cache::Archives="$REF/debs/" verilator yosys yosys-plugin-ghdl ghdl-gcc build-essential git unzip zlib1g-dev libpng-dev markdown \
		dosfstools mtools gcc-riscv64-unknown-elf picolibc-riscv64-unknown-elf; }   # mkcards.py; fw/Makefile
python3 -c 'import PIL' 2> /dev/null || pip install -q --break-system-packages pillow   # tools/next/mknxi.py

# reference material from the Mac
[ -d "$REF/xroar-1.12.1" ] || cp -a "$RES/xroar-1.12.1" "$REF/"
for f in "$RES"/OS-9/*.DSK "$RES"/OS-9/*.VDK; do [ -f "$REF/os9/${f##*/}" ] || cp "$f" "$REF/os9/"; done
for z in "$RES"/TandyOS9/OS-9\ Level\ 1\ v*.zip; do
	d=$REF/os9-tandy/l1-$(echo "${z##*/}" | sed 's/.* \(v[0-9.]*\) .*/\1/')
	[ -d "$d" ] || unzip -q "$z" -d "$d"; done
[ -d "$REF/tmgtest/tmgtest_v1_3" ] || unzip -q "$RES/tmgtest_v1_3.zip" -d "$REF/tmgtest"
[ -d "$REF/next/ZX_Spectrum_Next_FPGA-master" ] || cp -a "$RES/ZX_Spectrum_Next_FPGA-master" "$REF/next/"
for d in "QL Core" "BBC B and Master Core"; do [ -d "$REF/nextcores/$d" ] || cp -a "$RES/$d" "$REF/nextcores/"; done
[ -d "$REF/dw/vccplus" ] || cp -a "$RES/vccplusoss" "$REF/dw/vccplus"
[ -d "$REF/dw/drivewire" ] || cp -a "$RES/DriveWire-main" "$REF/dw/drivewire"

# ROMs (untracked REPO/roms; ROMS.txt in the test-roms set has the CRCs)
R=$REPO/roms
for f in dragon32/d32.rom dragon32/ddos10.rom DOSes/ddos12a.rom CoCo/extbas11.rom CoCo/bas13.rom CoCo/RSDOS/disk11.rom; do
	[ -f "$R/${f##*/}" ] || cp "$RES/roms/$f" "$R/"; done
for n in ext64 bas64 alt_ext64 alt_bas64; do
	[ -f "$R/dragon_$n.bin" ] || python3 "$REPO/tools/v2bin.py" "$RES/CoCo2_MiSTer-master/roms/dragon_$n.v" "$R/dragon_$n.bin"; done
# d64_1 = XRoar's preferred IC17 dump 84F68BF9 (ISSUES 31 Oct), not the CoCo2 core's 60A4634C
[ -f "$R/d64_1.rom" ] || cp "$RES/roms/Dragon Professional/alpha-basic.rom" "$R/d64_1.rom"
[ -f "$R/d64_2.rom" ] || cat "$R/dragon_alt_ext64.bin" "$R/dragon_alt_bas64.bin" > "$R/d64_2.rom"

# XRoar: the shared reference (0001-0009) and the 6309 build of tools/m12
[ -x "$REF/xroar-build/src/xroar" ] || sh "$REPO/tools/xroar-ref/build.sh"
[ -x "$REF/xroar-build-m12/src/xroar" ] || { sh "$REPO/tools/xroar-ref/build.sh" "$REF/xroar-1.12.1" "$REF/xroar-build-m12" &&
	patch -s -p1 -d "$REF/xroar-build-m12" < "$REPO/tools/m12/6309-native-reset.patch" && make -s -C "$REF/xroar-build-m12" > /dev/null; }

# 6809 tools: lwtools, ToolShed os9/decb, asm6809, txt2bas
[ -d "$S/lwtools" ] || { git clone -q https://github.com/dougmasten/lwtools "$S/lwtools" && git -C "$S/lwtools" checkout -q 25681f7; }
[ -x "$B/lwasm" ] || { make -s -C "$S/lwtools" > /dev/null && make -s -C "$S/lwtools" install PREFIX="$REF/tools" > /dev/null; }
[ -d "$S/toolshed" ] || { git clone -q https://github.com/nitros9project/toolshed "$S/toolshed" && git -C "$S/toolshed" checkout -q 8b8d608; }
[ -x "$B/os9" ] || { make -s -C "$S/toolshed/build/unix" DIRS="libtoolshed libnative libcecb librbf libcoco libdecb libdiskimage libdragondos libmisc libsys decb os9" > /dev/null &&
	cp "$S/toolshed/build/unix/os9/os9" "$S/toolshed/build/unix/decb/decb" "$B/"; }
[ -x "$B/asm6809" ] || { cp -a "$RES/XRoar/asm6809-2.17" "$S/" && (cd "$S/asm6809-2.17" && ./configure -q > /dev/null && make -s > /dev/null) &&
	cp "$S/asm6809-2.17/src/asm6809" "$B/"; }
[ -x "$REF/tools/txt2bas/node_modules/.bin/txt2bas" ] || npm install -s --prefix "$REF/tools/txt2bas" txt2bas@1.22.3 > /dev/null

# NitrOS-9 source (clean checkout; os9l2/dw/os9dw build in copies of it)
N=$REF/nitros9-src/nitros9
[ -d "$N/.git" ] || { git clone -q https://github.com/nitros9project/nitros9 "$N" && git -C "$N" checkout -q ded6a14; }

verilator --version; yosys -V; "$B/lwasm" --version; "$B/asm6809" --version | head -1
echo "setup-env: $REF ready; ROMs in $R"
