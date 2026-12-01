#!/bin/sh
# Build the headless, instrumented XRoar used as the D32Next reference.
#
#   tools/xroar-ref/build.sh [SRC_DIR [BUILD_DIR]]
#
# SRC_DIR   pristine XRoar 1.12.1 source   (default $D32_REF/xroar-1.12.1; D32_REF defaults to ../ref beside the repo)
# BUILD_DIR scratch copy, wiped each time  (default $D32_REF/xroar-build)
#
# Applies 0*.patch in order: 0001 headless configure, 0002 trace hooks,
# 0003 scripted CPU IRQ/FIRQ/NMI/HALT lines (cputest stimulus), 0004 scripted
# soft reset and cartridge line trace, 0005 DragonDOS FDC event trace, 0006 tape
# level/motor trace, 0007 HAZARD tags for fetches XRoar makes late with a new GM0,
# 0008 debug monitor reference (XREF_DBG*: register log and edits at the
# instruction hook), 0009 i-MMU-nity reference (upstream fix, trace hook),
# 0010 PIA delayed IRQ follows the flag and its enable (hardware, piafix),
# 0011 tapefast trap log and RAM at exit, 0012 Dragon 64 64K BASIC symbols
# (upstream/0001 ported to 1.12.1: fast tape loading in 64K mode; upstream/
# holds patches for XRoar's author, not applied here).
#
# Result: $BUILD_DIR/src/xroar.  Needs only gcc + make (zlib/libpng optional).
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
REF=${D32_REF:-$(cd "$(dirname "$0")/../../.." && pwd)/ref}   # default: ref/ beside the repo
SRC=${1:-$REF/xroar-1.12.1}
BUILD=${2:-$REF/xroar-build}

[ -f "$SRC/src/dragon/dragon.c" ] || { echo "build.sh: no XRoar source in $SRC" >&2; exit 1; }
grep -qF 'AC_INIT([xroar],[1.12.1])' "$SRC/configure.ac" || echo "build.sh: warning: $SRC is not XRoar 1.12.1" >&2

rm -rf "$BUILD"
cp -a "$SRC" "$BUILD"
chmod -R u+w "$BUILD"
for p in "$HERE"/0*.patch; do
	echo "applying $(basename "$p")"
	patch -d "$BUILD" -p1 --no-backup-if-mismatch < "$p"
done

cd "$BUILD"
# Everything optional off: null UI (incl. null video), null audio.
./configure --disable-dependency-tracking \
	--without-gtk3 --without-gtk2 --without-gtkgl --without-sdl3 --without-sdl2 \
	--without-x --without-alsa --without-oss --without-pulse --without-jack \
	--without-evdev --without-joydev --without-sndfile \
	--disable-gdb-target > configure.out 2>&1 || { tail -20 configure.out; exit 1; }
make -j"$(nproc 2>/dev/null || echo 2)" > make.out 2>&1 || { tail -40 make.out; exit 1; }
./src/xroar -ui help | grep -q null
echo "built $BUILD/src/xroar"
