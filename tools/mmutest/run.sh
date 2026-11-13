#!/bin/sh
# tools/mmutest/run.sh - D32Next M9.2 MMU gates on the sim/system tb
# (sim/system: make mmu; ROOT, B, XMMU set by the Makefile).
#   sh run.sh OUT SCENARIO...
# Machine: Dragon 64 (32K mode) with the gen.py ROM as both BASIC ROMs and its
# 16K cartridge; XRoar = XMMU (tools/xroar-ref with patch 0009): the board's
# RAM is $FF at the hard reset on both.
#   imm      full test, RTL mmu = 2 vs XRoar -machine-opt immunity: bus,
#            frames, events identical; soft reset at the end of the first BRA
#            of the final loop at tick >= 4000000 (taken from XRoar's trace)
#   off      the same ROM (no soft reset), RTL mmu = 0 vs plain XRoar (no
#            board: its registers are open bus)
#   walk     248-block walk (not $38-$3F): RTL mmu = 2 vs XRoar immunity (bus,
#            frames, events)
#   walk512  the walk on RTL mmu = 1 (512K): every read-back = the last write
#            to a block with the same (b ^ $38) & $3F (XRoar has 2 MB only)
#   turbo    full test without IRQs, RTL mmu = 2: every CPU cycle (address,
#            R/W, data) at 2x and 16x (DEAD1 build too) = 1x's, in order
# The MMU-off comparisons with OS-9 are make mmuoff; NitrOS-9 L2: make os9l2.
# Restart-safe: OUT/summary.txt keeps a PASS line per scenario.
set -u
O=$1; shift
mkdir -p $O
S=$O/summary.txt
touch $S
G="python3 $ROOT/tools/mmutest/gen.py"
TD="python3 $ROOT/tools/tracediff"
D64="--machine dragon64 --rom $O/t.rom --altbas $O/t.rom --cart $O/c.rom"
strings $XMMU 2> /dev/null | grep -q XREF_EXTMEM_SET || { echo "mmu: $XMMU lacks tools/xroar-ref patch 0009 (build.sh)"; exit 1; }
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
	imm|off)
		$G $O/t.rom $O/c.rom || return 1
		rt=
		if [ $1 = imm ]; then
			$ROOT/tools/xroar-ref/run.sh --xroar $XMMU $D64 --mmu immunity --frames 15 --no-frames --no-events --out $O/xt > $O/xt.log 2>&1 || { echo "imm: xroar failed"; return 1; }
			rt=$(awk '$1 >= 4000000 && $2 == "ffff" { print $1; exit }' $O/xt/bus.txt); rm -rf $O/xt
			[ -n "$rt" ] || { echo "imm: no final loop"; return 1; }
		fi
		cmpx $1 $O/t.rom "$( [ $1 = imm ] && echo immunity )" $( [ $1 = imm ] && echo 2 || echo 0 ) 16 $rt || { tail -15 $O/$1.diff; return 1; }
		ok $1 "$(wc -l < $O/x$1/bus.txt) cycles, 16 frames identical ($(grep -c ' fff8 R' $O/x$1/bus.txt) \$FFF8 reads${rt:+, soft reset $rt})"
		rm -f $O/[xr]$1/bus.txt $O/[xr]$1/frames.bin $O/[xr]$1/events.txt ;;
	walk)
		$G $O/w.rom $O/c.rom --walk 38 || return 1
		cmpx walk $O/w.rom immunity 2 8 || { tail -15 $O/walk.diff; return 1; }
		ok walk "$(grep -c ' 0[45].. W' $O/xwalk/bus.txt) screen writes; bus, frames, events identical"
		rm -f $O/[xr]walk/*.txt $O/[xr]walk/frames.bin ;;
	walk512)
		$G $O/w.rom $O/c.rom --walk 38 || return 1
		mkdir -p $O/r512; $B/Vdragon_core $(echo "$D64" | sed "s#$O/t.rom#$O/w.rom#g") --mmu 1 --frames 8 --no-frames --out $O/r512 > $O/r512.log 2>&1 || { echo "walk512: tb failed"; return 1; }
		python3 -c '
import sys
w = [int(l.split()[3], 16) for l in open(sys.argv[1]) if l.split()[1][:2] in ("04", "05") and l.split()[2] == "W"][512:]
bl = [b for b in range(256) if not 0x38 <= b < 0x40]
last = {}
for b in bl: last[(b ^ 0x38) & 0x3f] = b
exp = [x for b in bl for x in ((~last[(b ^ 0x38) & 0x3f]) & 0xff, last[(b ^ 0x38) & 0x3f])]
sys.exit(w != exp)' $O/r512/bus.txt || { echo "walk512: read-backs are not the 512K aliasing"; return 1; }
		ok walk512 "496 read-backs = 512K aliasing"
		rm -rf $O/r512 ;;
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
