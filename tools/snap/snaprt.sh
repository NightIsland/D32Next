#!/bin/sh
# snaprt.sh - snapshot round-trip gate (D32Next snap1, GPLv3;
# docs/investigations/snapshots.md section 6).
#   ROOT=.. B=build NT=2 sh tools/snap/snaprt.sh OUT [SCENARIO...]
# Per scenario: run A (no snapshot), run S = A with NT saves (--snap-save) at
# random ticks (seeded by the scenario name and SEED), then per save a run C
# that loads it into a fresh machine (--snap-load) and continues.  Checks: S
# equals A (bus trace, frames, events, the RAM at the end: a save leaves the
# run unchanged); every C's bus trace, frames and events are A's from the
# stop on (a suffix of A's, byte for byte) and its RAM at the end is A's.
# tapem / tapef: the tape motor is on (POKE &HFF21,60; the tape plays) at every
# save, while CLOAD"SECOND" skips FIRST and reads SECOND (tapef: fast loading,
# whose traps hold the player; --lat-tick: the SD latency does not depend on the
# rand() stream a loaded run starts anew, as the CPU sees it in a trap's spin loop);
# each load must continue the tape exactly (the
# PIA reads of the tape level are in the bus trace).
# Mutants (scenario "mut", after bas and dos): a field dropped from the load
# (PIA1 CRB, a SAM counter, the FDC head cylinders), a field's bit flipped (the
# VDG scanline), and the vertical-blank rule of snap_ok switched off: each
# must make its C differ from A, which shows the gate sees a missing or
# wrong field and that the rule is needed.
# Restart-safe: a scenario already PASS in OUT/summary.txt is skipped; each
# result is written as soon as it is known.  Traces are deleted once compared.
set -u
O=$1; shift
mkdir -p $O/m
S=$O/summary.txt
touch $S
NT=${NT:-2}
SEED=${SEED:-1}
TB=$B/Vdragon_core
R="--rom $ROOT/roms/d32.rom"
D64R="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom"
FR=284544
python3 $ROOT/tools/tape/mkcas.py gap $O/m/gap.cas > /dev/null &&
python3 $ROOT/tools/tape/mkcas.py two $O/m/two.cas > /dev/null &&
python3 $ROOT/tools/dos/mkdisk.py $O/m/test.dsk --test > /dev/null &&
python3 $ROOT/tools/cart/mkcart.py auto $O/m/auto.rom > /dev/null &&
python3 $ROOT/tools/cart/mkcart.py midrow $O/m/midrow.rom > /dev/null &&
python3 $ROOT/tools/mmutest/gen.py $O/m/w.rom $O/m/c.rom --walk 38 > /dev/null || { echo "snaprt: test media"; exit 1; }
fail=0

# ticks: NT random ticks in frames [lo, hi) of scenario n (seeded)
ticks() { python3 -c "import random; r = random.Random('$1:$SEED'); print(' '.join(str(r.randrange($2 * $FR, $3 * $FR)) for _ in range($NT)))"; }
# suffix A C: C's file is the end of A's (and not empty)
suffix() { sz=$(stat -c %s $2) && [ $sz -gt 0 ] && tail -c $sz $1 | cmp -s - $2; }
# same A C: all outputs of two runs from the stop on (whole files with full=1)
same() { for f in bus.txt frames.bin events.txt; do
	if [ "${3:-}" = full ]; then cmp -s $1/$f $2/$f || { echo "$f differs"; return 1; }
	else suffix $1/$f $2/$f || { echo "$f is not a suffix of A's"; return 1; }; fi; done
	cmp -s $1/ram.bin $2/ram.bin || { echo "RAM at the end differs"; return 1; }; }
tbrun() { o_=$1; shift; mkdir -p $o_; $TB "$@" --events --dump $o_/ram.bin --out $o_ > $o_/tb.log 2>&1 || { echo "tb failed: $(tail -1 $o_/tb.log)"; return 1; }; }
clean() { rm -f $1/bus.txt $1/frames.bin $1/events.txt; }

# one scenario: name, frames, first/last frame of the save ticks, tb args
one() { n=$1 fr=$2 lo=$3 hi=$4; shift 4
	grep -q "^PASS $n " $S && { echo "$n: PASS (already)"; return 0; }
	d=$O/$n; rm -rf $d; mkdir -p $d
	tbrun $d/a "$@" --frames $fr || return 1
	set -- "$@" --frames $fr; sv=; k=0
	for t in $(ticks $n $lo $hi); do sv="$sv --snap-save $t $d/s$k.d32s"; k=$((k + 1)); done
	tbrun $d/s "$@" $sv || return 1
	same $d/a $d/s full || { echo "$n: the run with $NT saves differs from the run without"; return 1; }
	clean $d/s; k=0; at=
	for t in $(ticks $n $lo $hi); do
		tbrun $d/c$k "$@" --snap-load $d/s$k.d32s || return 1
		same $d/a $d/c$k || { echo "$n: load of save $k (armed at $t): $(grep 'snapshot at' $d/s/tb.log | sed -n "$((k + 1))p")"; return 1; }
		at="$at $(grep 'snapshot at' $d/s/tb.log | sed -n "$((k + 1))s/.*at tick \([0-9]*\).*/\1/p")"
		clean $d/c$k; k=$((k + 1))
	done
	[ $n = bas ] || [ $n = dos ] || clean $d/a
	echo "PASS $n $NT saves (stops at ticks$at): S = A; every load continues as A (bus, frames, events, RAM; A: $(grep -o '[0-9]* cycles' $d/a/tb.log))" | tee -a $S
}
# a mutant: scenario, save, what, tb args; its C must differ from A
mut() { n=$1 k=$2 w=$3; shift 3; d=$O/$n
	tbrun $d/m "$@" --snap-load $d/s$k.d32s > /dev/null
	if r=$(same $d/a $d/m); then echo "mutant $w: NOT caught (C = A)"; clean $d/m; return 1; fi
	echo "    mutant $w: caught ($r)"; clean $d/m; }

sc() { case $1 in
	bas)    one bas 150 60 140 $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' ;;
	raster) one raster 160 70 150 $R --cart $O/m/midrow.rom --keys '66:EXEC 49152\n' ;;
	cart)   one cart 200 5 190 $R --cart $O/m/auto.rom --cart-autorun --keys '140:A;165:\e' ;;
	d64)    one d64 260 120 250 $D64R --keys '66:EXEC\n;140:POKE65286,11:POKE65287,30:?PEEK(65286)\;PEEK(65287)\;MEM\n' ;;
	dos)    one dos 420 190 290 $R --dos $ROOT/roms/ddos10.rom --disk $O/m/test.dsk --keys '130:DIR\n;300:LOAD"HELLO"\n;380:RUN\n' ;;
	tape)   one tape 380 70 330 $R --tape $O/m/gap.cas --tape-seed 4 --keys '66:CLOAD\n;345:RUN\n' ;;
	tapem)  one tapem 360 140 300 $R --tape $O/m/two.cas --tape-seed 3 --keys '66:POKE65313,60\n;150:CLOAD"SECOND"\n;330:RUN\n' ;;
	tapef)  one tapef 360 140 300 $R --tape $O/m/two.cas --tape-seed 3 --tape-fast --lat-tick --keys '66:POKE65313,60\n;150:CLOAD"SECOND"\n;330:RUN\n' ;;
	coco)   [ -x $B/cocous/Vdragon_core ] || { echo "coco: $B/cocous/Vdragon_core missing"; return 1; }
	        TB=$B/cocous/Vdragon_core; one coco 200 60 190 --machine cocous --rom $B/coco.rom --keys '140:PRINT 1+1\n;170:CLS 3\n'; r=$?
	        TB=$B/Vdragon_core; return $r ;;
	mmu)    one mmu 8 1 7 --machine dragon64 --rom $O/m/w.rom --altbas $O/m/w.rom --cart $O/m/c.rom --mmu 2 ;;
	mut)    grep -q "^PASS mut " $S && { echo "mut: PASS (already)"; return 0; }
	        grep -q "^PASS bas " $S && grep -q "^PASS dos " $S && [ -f $O/bas/a/bus.txt ] && [ -f $O/dos/a/bus.txt ] \
	          || { echo "mut: needs bas and dos (with their A traces) first"; return 1; }
	        m=0
	        mut bas 0 "drop pia1.side_b.cr (PIA1 CRB)" $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' --frames 150 --snap-drop pia1.side_b.cr || m=1
	        mut bas 0 "drop sam.b15 (SAM V counter)" $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' --frames 150 --snap-drop sam.b15 || m=1
	        mut bas 0 "flip vdg.scan bit 0" $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' --frames 150 --snap-flip vdg.scan || m=1
	        mut dos 0 "drop fdc.cyls (FDC head cylinders)" $R --dos $ROOT/roms/ddos10.rom --disk $O/m/test.dsk --keys '130:DIR\n;300:LOAD"HELLO"\n;380:RUN\n' --frames 420 --snap-drop fdc.cyls || m=1
	        # vertical-blank rule off: a save armed in the active area of a line
	        d=$O/bas; tbrun $d/v $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' --frames 150 \
	          --snap-save $((100 * FR + 100 * 912)) $d/sv.d32s --snap-vbmut || m=1
	        same $d/a $d/v full > /dev/null || { echo "    vbmut save run differs from A"; m=1; }
	        clean $d/v; mut bas v "vertical-blank rule off (--snap-vbmut)" $R --keys '66:PRINT 1+1\n;90:SOUND 200,4\n;120:CLS 5:PRINT"SNAP"\n' --frames 150 || m=1
	        [ $m = 0 ] && { echo "PASS mut 5 mutants caught" | tee -a $S; clean $O/bas/a; clean $O/dos/a; } ;;
	*) echo "snaprt: unknown scenario $1"; false ;;
	esac; }
for s_ in "$@"; do sc $s_ || { echo "FAIL $s_" | tee -a $S; fail=1; }; done
exit $fail
