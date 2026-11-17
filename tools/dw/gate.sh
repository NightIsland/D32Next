#!/bin/sh
# tools/dw/gate.sh - the P1 Becker port gate (sim/system make becker).
#   sh tools/dw/gate.sh OUT B SCENARIO...     (from sim/system; B = build dir)
# Every scenario runs XRoar 1.12.1 (-cart-becker, tools/xroar-ref/run.sh)
# against tools/dw/dwsrv on a free TCP port, then the RTL (sim/system tb
# --becker, the same server code, tools/dw/dwserver.h):
#   dec    Dragon 32, DragonDOS + Becker, from BASIC: a NOP out ($FF4A),
#          writes to $FF49 and $FF59 (Becker status: must not reach the
#          latch), then every P2 address $FF40-$FF5F read and printed
#          (FDC, latch, the port and its mirrors): nothing comes back, so
#          the bus trace, frames and events must equal XRoar's
#          (tracediff), and both servers' logs (the NOP) must be equal
#   cdec   the same on the CoCo (cocous, RS-DOS: NOP to $FF42, writes to
#          $FF41 and $FF51)
#   d64    NitrOS-9 Level 1 for the Dragon 64 over DriveWire (tools/dw/
#          build.sh d64: DragonDOS BOOT loads the kernel track from the
#          floppy, boot_dw loads OS9Boot from x0, /DD = /X0), then COPY
#          /DD/STARTUP /DD/X, CMP, DIR
#   coco   the same on the CoCo (cocous, RS-DOS DOS command)
#   For d64/coco XRoar's Becker data arrive in wall-clock time (becker.c
#   reads the socket on each status read), so the bus traces differ; the
#   gate compares the DriveWire transactions instead: both server logs
#   without the time-driven ones (dwio's virtual-serial polls 'C' -> 00 00
#   and clock2_dw's '#' TIME, both from the clock VIRQ) must be equal, the x0
#   images after the runs must be equal and differ from the original, and
#   the RTL's x0 must hold X = STARTUP (ToolShed os9 copy).
# Restart-safe: a scenario whose OUT/<name>.log ends "<name>: PASS" is kept.
set -u
OUT=$1; B=$2; shift 2
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
REF=${D32_REF:-$ROOT/../ref}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
c++ -O2 -o "$OUT/dwsrv" "$ROOT/tools/dw/dwsrv.cpp" || exit 1
D64="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom --dos $ROOT/roms/ddos10.rom"
COCO="--machine cocous --rom $B/coco.rom --dos $ROOT/roms/disk11.rom"
D32="--machine dragon32 --rom $ROOT/roms/d32.rom --dos $ROOT/roms/ddos10.rom"
KDEC='130:POKE65354,0:POKE65353,9:POKE65369,1:FORI=65344TO65375:?PEEK(I),:NEXT\n'
KCDEC='140:POKE65346,0:POKE65345,9:POKE65361,1:FORI=65344TO65375:?PEEK(I),:NEXT\n'
KOS9='800:COPY /DD/STARTUP /DD/X\n;1100:CMP /DD/STARTUP /DD/X\n;1350:DIR\n'
# xroar NAME MODEL-ARGS FRAMES KEYS X0 XROAR-ARGS: XRoar against dwsrv
xroar() {
	p=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
	timeout 3600 "$OUT/dwsrv" -p $p -l "$OUT/x$1.dw" -o "$OUT/x$1.x0" $5 & sp=$!
	sleep 0.5
	"$ROOT/tools/xroar-ref/run.sh" $2 --frames $3 --keys "$4" $6 --out "$OUT/x$1" -- -cart-becker -becker-port $p > /dev/null 2>&1
	r=$?; wait $sp; return $r
}
one() {
	n=$1
	case $n in
	dec|cdec)
		if [ $n = dec ]; then m=$D32; k=$KDEC; mb=$B; else m=$COCO; k=$KCDEC; mb=$B/cocous; fi
		xroar $n "$m" 600 "$k" /dev/null "" || { echo "$n: xroar failed"; return 1; }
		mkdir -p "$OUT/r$n"
		"$mb/Vdragon_core" $m --frames 600 --keys "$k" --events --becker /dev/null --becker-log "$OUT/r$n.dw" \
			--out "$OUT/r$n" > "$OUT/r$n/tb.log" 2>&1 || { tail -2 "$OUT/r$n/tb.log"; return 1; }
		python3 "$ROOT/tools/tracediff" --bus "$OUT/x$n/bus.txt" "$OUT/r$n/bus.txt" --frames "$OUT/x$n/frames.bin" \
			"$OUT/r$n/frames.bin" --events "$OUT/x$n/events.txt"; r=$?
		echo "$n: $(grep -c ' ff[45][0-9a-f] [RW]' "$OUT/x$n/bus.txt") P2 accesses in XRoar's trace"
		if cmp -s "$OUT/x$n.dw" "$OUT/r$n.dw"; then echo "$n: server logs IDENTICAL ($(grep -c '^>' "$OUT/r$n.dw") lines in)"
		else echo "$n: server logs DIFFERENT"; r=1; fi
		rm -f "$OUT"/[xr]$n/bus.txt "$OUT"/[xr]$n/frames.bin "$OUT"/[xr]$n/events.txt
		return $r ;;
	d64|coco)
		if [ $n = d64 ]; then m=$D64; k="130:BOOT\\n;$KOS9"; mb=$B; else m=$COCO; k="170:DOS\\n;$KOS9"; mb=$B/cocous; fi
		sh "$ROOT/tools/dw/build.sh" $n "$OUT/n9$n" > "$OUT/n9$n.log" 2>&1 || { tail -5 "$OUT/n9$n.log"; return 1; }
		xroar $n "$m --disk $OUT/n9$n/boot.dsk" 1600 "$k" "$OUT/n9$n/x0.dsk" "--no-bus --no-events --no-frames" \
			|| { echo "$n: xroar failed"; return 1; }
		mkdir -p "$OUT/r$n"; s=$(date +%s)
		"$mb/Vdragon_core" $m --disk "$OUT/n9$n/boot.dsk" --frames 1600 --keys "$k" --no-bus --no-frames \
			--becker "$OUT/n9$n/x0.dsk" --becker-out "$OUT/r$n.x0" --becker-log "$OUT/r$n.dw" \
			--out "$OUT/r$n" > "$OUT/r$n/tb.log" 2>&1 || { tail -2 "$OUT/r$n/tb.log"; return 1; }
		r=0
		f() { awk '/^> (43|23)$/ { getline; next } /^#/ { next } { print }' "$1"; }
		f "$OUT/x$n.dw" > "$OUT/x$n.dwf"; f "$OUT/r$n.dw" > "$OUT/r$n.dwf"
		echo "$n (RTL $(( $(date +%s) - s )) s): XRoar $(tail -1 "$OUT/x$n.dw" | tr -d '#'), RTL $(tail -1 "$OUT/r$n.dw" | tr -d '#')"
		if cmp -s "$OUT/x$n.dwf" "$OUT/r$n.dwf"; then echo "$n: DriveWire transactions (polls and TIME aside) IDENTICAL"
		else echo "$n: DriveWire transactions DIFFERENT: $(diff "$OUT/x$n.dwf" "$OUT/r$n.dwf" | head -3 | tr '\n' ' ')"; r=1; fi
		if cmp -s "$OUT/x$n.x0" "$OUT/r$n.x0" && ! cmp -s "$OUT/n9$n/x0.dsk" "$OUT/r$n.x0"; then echo "$n: x0 after the run IDENTICAL (written)"
		else echo "$n: x0 after the run DIFFERENT or unwritten"; r=1; fi
		PATH=$REF/tools/bin:$PATH
		os9 copy "$OUT/r$n.x0,STARTUP" "$OUT/r$n.s" > /dev/null 2>&1 && os9 copy "$OUT/r$n.x0,X" "$OUT/r$n.xf" > /dev/null 2>&1 &&
			cmp -s "$OUT/r$n.s" "$OUT/r$n.xf" && echo "$n: X = STARTUP on the RTL's x0" || { echo "$n: X missing or different"; r=1; }
		return $r ;;
	*) echo "becker: unknown scenario $n"; return 1 ;;
	esac
}
fail=0
for n in "$@"; do
	if grep -qx "$n: PASS" "$OUT/$n.log" 2> /dev/null; then echo "$n: PASS kept from an interrupted run"; cat "$OUT/$n.log"; continue; fi
	if one $n > "$OUT/$n.log" 2>&1; then echo "$n: PASS" >> "$OUT/$n.log"; else echo "$n: FAIL" >> "$OUT/$n.log"; fail=1; fi
	cat "$OUT/$n.log"
done
exit $fail
