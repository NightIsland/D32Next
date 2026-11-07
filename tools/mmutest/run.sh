#!/bin/sh
# tools/mmutest/run.sh - D32Next M9.2 MMU gates on the sim/system tb
# (sim/system: make mmu; ROOT, B, XMMU set by the Makefile).
#   sh run.sh OUT SCENARIO...
# Machine: Dragon 64 (32K mode) with the gen.py ROM as both BASIC ROMs and its
# 16K cartridge; XRoar = XMMU (tools/xroar-ref with patch 0009), external
# RAM $FF at the hard reset on both.
#   m512   full test, RTL mmu = 1 vs stock XRoar MOOH (-cart-type mooh):
#          bus, frames, events identical; soft reset at tick 4000016 (the end of a BRA in the final loop)
#   m2m    the same, RTL mmu = 2 vs XRoar MOOH with XREF_MOOH8 (8-bit, 2 MB)
#   off    the same ROM (no soft reset), RTL mmu = 0 vs XRoar with a plain ROM cartridge (no
#          MMU: the registers are open bus): the machine without the MMU
#   walk   248-block walk (not $38-$3F): RTL mmu = 2 vs XRoar MOOH8 (bus,
#          frames, events); and vs XRoar's iMMUnity (-machine-opt immunity,
#          upstream fix 8c7d3751; its identity pages $38+s in the ROM): the
#          frames (the read-back results on the screen) and the screen writes
#          (ticks included) identical.
#   turbo  full test without IRQs, RTL mmu = 2: every CPU cycle (address,
#          R/W, data) at 2x and 16x (DEAD1 build too) = 1x's, in order
# Restart-safe: OUT/summary.txt keeps a PASS line per scenario.
set -u
O=$1; shift
mkdir -p $O
S=$O/summary.txt
touch $S
G="python3 $ROOT/tools/mmutest/gen.py"
TD="python3 $ROOT/tools/tracediff"
D64="--machine dragon64 --rom $O/t.rom --altbas $O/t.rom --cart $O/c.rom"
strings $XMMU 2> /dev/null | grep -q XREF_MOOH8 || { echo "mmu: $XMMU lacks tools/xroar-ref patch 0009 (build.sh)"; exit 1; }
fail=0
ok() { echo "PASS $*" >> $S; echo "PASS $*"; }

# cmpx NAME ROM XMMU-MODE TB-MMU FRAMES [RESET-TICK]: XRoar vs RTL, bus + frames + events
cmpx() {
	n=$1 r=$2 xm=$3 tm=$4 fr=$5 rt=${6:-}; set -- --frames $fr ${rt:+--soft-reset $rt}
	$ROOT/tools/xroar-ref/run.sh --xroar $XMMU $(echo "$D64" | sed "s#$O/t.rom#$r#g") ${xm:+--mmu $xm} "$@" --out $O/x$n > $O/x$n.log 2>&1 || { echo "$n: xroar failed"; return 1; }
	set -- --frames $fr ${rt:+--warm-reset $rt}
	mkdir -p $O/r$n; $B/Vdragon_core $(echo "$D64" | sed "s#$O/t.rom#$r#g") --mmu $tm "$@" --events --out $O/r$n > $O/r$n.log 2>&1 || { echo "$n: tb failed: $(tail -1 $O/r$n.log)"; return 1; }
	$TD --bus $O/x$n/bus.txt $O/r$n/bus.txt --frames $O/x$n/frames.bin $O/r$n/frames.bin --events $O/x$n/events.txt > $O/$n.diff 2>&1
}
sc() { grep -q "^PASS $1 " $S && return 0; case $1 in
	m512|m2m|off)
		$G $O/t.rom $O/c.rom || return 1
		case $1 in m512) xm=mooh tm=1 rt=4000016 ;; m2m) xm=mooh8 tm=2 rt=4000016 ;; off) xm= tm=0 rt= ;; esac
		cmpx $1 $O/t.rom "$xm" $tm 16 $rt || { tail -15 $O/$1.diff; return 1; }
		ok $1 "$(wc -l < $O/x$1/bus.txt) cycles, 16 frames identical ($(grep -c ' fff8 R' $O/x$1/bus.txt) \$FFF8 reads)"
		rm -f $O/[xr]$1/bus.txt $O/[xr]$1/frames.bin $O/[xr]$1/events.txt ;;
	walk)
		$G $O/w3.rom $O/c.rom --walk 3f && $G $O/w8.rom $O/c.rom --walk 38 || return 1
		cmpx walk $O/w3.rom mooh8 2 8 || { tail -15 $O/walk.diff; return 1; }
		$ROOT/tools/xroar-ref/run.sh --xroar $XMMU $(echo "$D64" | sed "s#$O/t.rom#$O/w8.rom#g") --mmu immunity --frames 8 --no-events --out $O/xi > $O/xi.log 2>&1 || { echo "walk: xroar immunity failed"; return 1; }
		grep ' 0[45].. W' $O/xi/bus.txt > $O/xi/w.txt; grep ' 0[45].. W' $O/rwalk/bus.txt > $O/rwalk/w.txt
		[ $(wc -l < $O/xi/w.txt) = 1008 ] && cmp -s $O/xi/w.txt $O/rwalk/w.txt || { echo "walk: iMMUnity results differ"; return 1; }
		$TD --frames $O/xi/frames.bin $O/rwalk/frames.bin > $O/walki.diff 2>&1 || { tail -5 $O/walki.diff; return 1; }
		ok walk "bus/frames = MOOH8; 496 result writes and frames = iMMUnity's"
		rm -f $O/[xr]walk/*.txt $O/[xr]walk/frames.bin $O/xi/*.txt $O/xi/frames.bin ;;
	turbo)
		$G $O/t.rom $O/c.rom --noirq || return 1
		mkdir -p $O/t1; $B/Vdragon_core $D64 --mmu 2 --frames 8 --no-frames --out $O/t1 > $O/t1.log 2>&1 || { echo "turbo: tb failed"; return 1; }
		cut -d' ' -f2- $O/t1/bus.txt > $O/t1/c.txt; nc=$(wc -l < $O/t1/c.txt)
		for tb in $B/Vdragon_core $B/d1/Vdragon_core; do for t in 1 4; do
			mkdir -p $O/tt; $tb $D64 --mmu 2 --frames 8 --no-frames --turbo $t --iocheck --out $O/tt > $O/tt.log 2>&1 || { echo "turbo: $tb x$t failed: $(tail -1 $O/tt.log)"; return 1; }
			cut -d' ' -f2- $O/tt/bus.txt | head -n $nc | cmp -s - $O/t1/c.txt || { echo "turbo: $tb x$t: cycles differ"; return 1; }
		done; done
		ok turbo "$nc cycles (8 frames at 1x) = at 2x and 16x, DEAD1 too"
		rm -rf $O/t1 $O/tt ;;
	*) echo "mmu: unknown scenario $1"; return 1 ;;
	esac; }
for s; do sc $s || { echo "FAIL $s"; fail=1; }; done
exit $fail
