#!/bin/sh
# tools/mmutest/os9.sh - D32Next M9.2 OS-9 gates with the i-MMU-nity (sim/system:
# make mmuoff / os9l2; ROOT, B, XMMU, OS9D set by the Makefile).
#   sh os9.sh OUT SCENARIO...
# Dragon 64 + DragonDOS 1.0 (BOOT), disks never committed.
#   v12s, v20, nitro   the board fitted with the MMU off (mmuoff): OS-9 Level
#           One V1.2 (OS9-1.DSK: BOOT, date, DIR, 1460 frames), OS-9 Nivel I
#           V2.0 (OS9_V20.VDK, Eurohard 1985, Spanish: BOOT, DIR, MDIR, 1500
#           frames) and NitrOS-9 Level 1 (NITR09.DSK: BOOT, date, DIR, 1800
#           frames) on the RTL (mmu = 2),
#           XRoar -machine-opt immunity and plain XRoar.  RTL = XRoar
#           immunity: bus, frames, events identical.  Plain XRoar = XRoar
#           immunity except reads of the board's registers ($FF90-$FF91,
#           $FFA0-$FFAF: the board answers, plain open bus) and the open-bus
#           read right after one (it repeats that byte): same cycles,
#           addresses and R/W everywhere, frames identical.  (The boots of
#           V1.2 and V2.0 read $FF90-$FFB0.)
#   l2      NitrOS-9 Level 2 for the Dragon 64 + i-MMU-nity (tools/os9l2/
#           build.sh, NitrOS-9 recipes/immunity/dragon): BOOT, MFREE (2 MB),
#           DIR, PROCS, 2600 frames (MDIR fills the screen and pauses for a
#           key); RTL mmu = 2 vs XRoar immunity: bus,
#           frames, events and the disk image identical.
#   v12b    mmuoff-short: v12s's disk, BOOT to the date prompt only (1100 frames)
#   l2s     os9l2-short: l2 to MFREE only (2000 frames)
# Restart-safe: OUT/summary.txt keeps a PASS line per scenario.
set -u
O=$1; shift
mkdir -p $O
S=$O/summary.txt
touch $S
TD="python3 $ROOT/tools/tracediff"
D64="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom --dos $ROOT/roms/ddos10.rom"
strings $XMMU 2> /dev/null | grep -q XREF_EXTMEM_SET || { echo "os9: $XMMU lacks tools/xroar-ref patch 0009 (build.sh)"; exit 1; }
fail=0
ok() { echo "PASS $*" >> $S; echo "PASS $*"; }
# xr NAME DISK FRAMES KEYS [--mmu immunity]: XRoar, traces gzipped live
xr() { n=$1 d=$2 f=$3 k=$4; shift 4
	$ROOT/tools/xroar-ref/run.sh --xroar $XMMU $D64 --frames $f --keys "$k" --gzip-live --disk $d "$@" --out $O/$n > $O/$n.log 2>&1; }
# rtl NAME DISK FRAMES KEYS: the RTL with mmu = 2, traces through FIFOs into gzip
rtl() { n=$1 d=$2 f=$3 k=$4; r=$O/$n; rm -rf $r; mkdir -p $r
	for t in bus.txt frames.bin events.txt; do mkfifo $r/$t; gzip -1n < $r/$t > $r/$t.gz & done
	$B/Vdragon_core $D64 --mmu 2 --frames $f --keys "$k" --events --disk $d --disk-out $r/disk.dsk --out $r > $r/tb.log 2>&1
	e=$?; wait; rm -f $r/bus.txt $r/frames.bin $r/events.txt; [ $e = 0 ] || { tail -2 $r/tb.log; return 1; }; }
sc() { grep -q "^PASS $1 " $S && return 0; case $1 in
	v12s|v12b|v20|nitro)
		case $1 in
		v12s) d=OS9-1.DSK f=1460 k='130:BOOT\n;1089:86/10/31 12:00:00\n;1224:DIR\n' ;;
		v12b) d=OS9-1.DSK f=1100 k='130:BOOT\n' ;;
		v20)  d=OS9_V20.VDK f=1500 k='130:BOOT\n;900:DIR\n;1150:MDIR\n' ;;
		*)    d=NITR09.DSK f=1800 k='130:BOOT\n;1114:2004/11/28 12:00:00\n;1450:DIR\n' ;;
		esac
		[ -f $OS9D/$d ] || { echo "$1: $OS9D/$d missing"; return 1; }
		e=$(echo ${d##*.} | tr A-Z a-z); cp $OS9D/$d $O/$1.$e; chmod 644 $O/$1.$e
		xr x$1 $O/$1.$e $f "$k" --mmu immunity & xr p$1 $O/$1.$e $f "$k" & rtl r$1 $O/$1.$e $f "$k" || return 1
		wait
		$TD --bus $O/x$1/bus.txt.gz $O/r$1/bus.txt.gz --frames $O/x$1/frames.bin.gz $O/r$1/frames.bin.gz \
		  --events $O/x$1/events.txt.gz > $O/$1.diff 2>&1 || { echo "$1: RTL != XRoar immunity"; tail -12 $O/$1.diff; return 1; }
		$TD --frames $O/x$1/frames.bin.gz $O/p$1/frames.bin.gz > $O/$1.pdiff 2>&1 || { echo "$1: frames differ from plain XRoar"; return 1; }
		m=$(python3 -c '
import gzip, sys
a, b = (gzip.open(f, "rt") for f in sys.argv[1:3])
reg = lambda x: x == "ff90" or x == "ff91" or x[:3] == "ffa"
n = d = 0; prev = ""; bad = None
for x, y in zip(a, b):
    n += 1; x = x.split(); y = y.split()
    if x != y:
        d += 1
        if x[:3] != y[:3] or x[2] != "R" or not (reg(x[1]) or reg(prev)): bad = bad or (n, x, y)
    prev = x[1]
if next(a, None) is not None or next(b, None) is not None: bad = bad or "length"
print(d, n, bad or "")
sys.exit(bad is not None)' $O/p$1/bus.txt.gz $O/x$1/bus.txt.gz) || { echo "$1: plain XRoar differs beyond the register reads: $m"; return 1; }
		ok $1 "RTL = XRoar immunity ($(echo $m | cut -d' ' -f2) cycles, frames, events); plain XRoar: $(echo $m | cut -d' ' -f1) register/open-bus read bytes differ"
		rm -rf $O/[xpr]$1 $O/$1.$e ;;
	l2|l2s)
		sh $ROOT/tools/os9l2/build.sh $O/l2.dsk > $O/build.log 2>&1 || { tail -5 $O/build.log; return 1; }
		k='130:BOOT\n;1750:MFREE\n;2000:DIR\n;2300:PROCS\n' f=2600
		[ $1 = l2s ] && k='130:BOOT\n;1750:MFREE\n' f=2000
		xr xl2 $O/l2.dsk $f "$k" --mmu immunity & rtl rl2 $O/l2.dsk $f "$k" || return 1
		wait
		$TD --bus $O/xl2/bus.txt.gz $O/rl2/bus.txt.gz --frames $O/xl2/frames.bin.gz $O/rl2/frames.bin.gz \
		  --events $O/xl2/events.txt.gz > $O/l2.diff 2>&1 || { echo "l2: RTL != XRoar immunity"; tail -12 $O/l2.diff; return 1; }
		cmp -s $O/xl2/disk.dsk $O/rl2/disk.dsk || { echo "l2: disk images differ"; return 1; }
		zcat $O/xl2/frames.bin.gz | tail -c 284544 > $O/last.bin
		python3 $ROOT/tools/xroar-ref/frame2ppm.py $O/last.bin $O/l2 --last --crop --ydouble > /dev/null 2>&1; rm -f $O/last.bin
		ok $1 "NitrOS-9 L2, $f frames: $(zcat $O/xl2/bus.txt.gz | wc -l) cycles, frames, events, disk identical"
		rm -rf $O/[xr]l2/*.gz ;;
	*) echo "os9: unknown scenario $1"; return 1 ;;
	esac; }
for s; do sc $s || { echo "FAIL $s"; fail=1; }; done
exit $fail
