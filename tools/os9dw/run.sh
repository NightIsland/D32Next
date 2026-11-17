#!/bin/sh
# run.sh - one headless XRoar 1.12.1 run with the DOS cartridge's Becker
# port connected to tools/os9dw/dwserver.py (D32Next plan P3/P4).
#   sh tools/os9dw/run.sh --out DIR --disk IMG [--x0 IMG] [--machine M]
#        [--mmu immunity] [--server dw|mute|none] [--frames N] [--keys SPEC]
#        [--ppm]
#   --machine   dragon64 (default; DragonDOS 1.0, Becker $FF49) | cocous
#               (NTSC CoCo 1/2, 64K, Disk BASIC 1.1, Becker $FF41)
#   --disk      floppy for drive 0, copied to DIR/disk.<ext> (XRoar writes it
#               back there on exit); --x0 likewise to DIR/x0.dsk, served as
#               DriveWire drive 0
#   --server    dw: our server; mute: accepts and never answers (an enabled
#               Becker port with nothing behind it); none: no server, so
#               XRoar's port stays unconnected (reads return the bus)
#   --keys      XREF_KEYS (tools/xroar-ref/README.md), typed at emulated frames
#   --ppm       DIR/screen.ppm: the last frame
#   --fast      no rate limit (only for runs without DriveWire traffic)
# XRoar runs rate-limited (real time): its Becker port is wall-clock, and
# at full speed one server round trip costs ~0.1-0.3 emulated seconds, close
# to dwread's 0.4 s timeout.  Real time keeps DriveWire latency at a few
# emulated microseconds.  Logs: DIR/xroar.log, DIR/server.log (one line per
# sector op), DIR/n<port>.txt (virtual serial output).
# Copyright (C) 2026 D32Next contributors.  GPLv3 or later (COPYING).
set -eu
REPO=$(cd "$(dirname "$0")/../.." && pwd)
REF=${D32_REF:-$REPO/../ref}
XROAR=${XROAR:-$REF/xroar-build/src/xroar}
FAST= MACHINE=dragon64 MMU= SERVER=dw FRAMES=1000 KEYS= PPM= OUT= DISK= X0=
while [ $# -gt 0 ]; do
	case $1 in
	--out) OUT=$2; shift ;;
	--disk) DISK=$2; shift ;;
	--x0) X0=$2; shift ;;
	--machine) MACHINE=$2; shift ;;
	--mmu) MMU=$2; shift ;;
	--server) SERVER=$2; shift ;;
	--frames) FRAMES=$2; shift ;;
	--keys) KEYS=$2; shift ;;
	--ppm) PPM=1 ;;
	--fast) FAST=-no-ratelimit ;;
	*) sed -n '2,23p' "$0"; exit 2 ;;
	esac
	shift
done
[ -n "$OUT" ] && [ -f "$DISK" ] || { sed -n '2,23p' "$0"; exit 2; }
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
rm -f "$OUT"/screen.ppm "$OUT"/n*.txt "$OUT"/*.log "$OUT"/port "$OUT"/frames.bin "$OUT"/disk.*
FD=$OUT/disk.$(echo "${DISK##*.}" | tr A-Z a-z); cp "$DISK" "$FD"; chmod 644 "$FD"
[ -z "$X0" ] || { [ "$X0" -ef "$OUT/x0.dsk" ] || cp "$X0" "$OUT/x0.dsk"; chmod 644 "$OUT/x0.dsk"; }
T=$(mktemp -d); SP=
trap '[ -z "$SP" ] || kill $SP 2> /dev/null; rm -rf "$T"' EXIT
case $MACHINE in
dragon64)
	cat "$REPO/roms/dragon_ext64.bin" "$REPO/roms/dragon_bas64.bin" > "$T/ext.rom"
	cat "$REPO/roms/dragon_alt_ext64.bin" "$REPO/roms/dragon_alt_bas64.bin" > "$T/alt.rom"
	set -- -tv-type pal -extbas "$T/ext.rom" -altbas "$T/alt.rom" \
		-cart dw -cart-type dragondos -cart-rom "$REPO/roms/ddos10.rom"
	L=312 ;;
cocous)
	set -- -tv-type ntsc -ram 64 -extbas "$REPO/roms/extbas11.rom" -bas "$REPO/roms/bas13.rom" \
		-cart dw -cart-type rsdos -cart-rom "$REPO/roms/disk11.rom"
	L=262 ;;
*) echo "run.sh: unsupported machine $MACHINE" >&2; exit 2 ;;
esac
[ -n "$MMU" ] && { set -- "$@" -machine-opt "$MMU"; export XREF_EXTMEM_SET=1; }
if [ "$SERVER" != none ]; then
	python3 -I "$REPO/tools/os9dw/dwserver.py" --portfile "$OUT/port" --log "$OUT/server.log" \
		--serial "$OUT" ${X0:+--x0 "$OUT/x0.dsk"} $([ "$SERVER" = mute ] && echo --mute) \
		2> "$OUT/server.err" & SP=$!
	i=0; while [ ! -s "$OUT/port" ]; do i=$((i + 1)); [ $i -lt 100 ] || { echo "run.sh: no server" >&2; exit 1; }; sleep 0.1; done
	P=$(cat "$OUT/port")
else
	# a port nobody listens on: bind one, close it, use it
	P=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
fi
if [ -n "$PPM" ]; then
	mkfifo "$T/frames.bin"; tail -c $((912 * L)) < "$T/frames.bin" > "$OUT/frames.bin" & FP=$!
	export XREF_FRAMES="$T/frames.bin"
fi
XREF_STOP_FRAMES=$FRAMES XREF_KEYS=$KEYS "$XROAR" -ui null -ao null $FAST -q -machine "$MACHINE" \
	-rompath "$T" -no-machine-cart "$@" -cart-becker -no-cart-autorun -becker-port "$P" \
	-load-fd0 "$FD" > "$OUT/xroar.log" 2>&1
if [ -n "$PPM" ]; then
	wait $FP
	python3 -I "$REPO/tools/xroar-ref/frame2ppm.py" "$OUT/frames.bin" "$OUT/screen" --last --crop --ydouble --lines $L > /dev/null
	mv "$OUT"/screen_f*.ppm "$OUT/screen.ppm"; rm -f "$OUT/frames.bin"
fi
# the server ends when XRoar disconnects (or never connected: killed)
if [ -n "$SP" ]; then sleep 0.5; kill $SP 2> /dev/null || :; wait $SP || :; SP=; cat "$OUT/server.err"; fi
