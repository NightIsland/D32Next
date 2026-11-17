#!/bin/sh
# dbg.sh - sim/system M11 debug monitor gates (make dbgbp dbgstep dbgedit
# dbgbrk dbgmut; the Makefile sets ROOT, B, XDBG, J; scenarios: DBGS).
# Each scenario runs XRoar with patch 0008 (XDBG; run.sh --dbg-*) and the
# RTL with tb --dbg on the same keys/ROM, then compares the bus trace,
# frames and events (tools/tracediff: a stop must not change anything) and
# the debug logs (tools/dbgcheck.py exact | walk).  See the Makefile block.
set -u
G=$1; shift
O=out_dbg
mkdir -p $O
RUN="$ROOT/tools/xroar-ref/run.sh --xroar $XDBG"
D64R="--machine dragon64 --rom $ROOT/roms/d64_1.rom --altbas $ROOT/roms/d64_2.rom"
COR="--machine cocous --rom $B/coco.rom"

# one NAME MODEL FRAMES KEYS MODE "xroar args" "tb args" SCRIPT-LINES...
# (XED: XRoar's --dbg-edit, which may hold spaces)
XED=
one() {
	n=$1 model=$2 fr=$3 k=$4 mode=$5 xa=$6 ra=$7; shift 7
	printf '%s\n' "$@" > $O/$n.dbg
	$RUN $xa ${XED:+--dbg-edit "$XED"} --frames $fr --keys "$k" --out $O/x$n > /dev/null 2>&1 || { echo "$n: xroar failed"; return 1; }
	mkdir -p $O/r$n
	$model $ra --frames $fr --keys "$k" --events --dbg $O/$n.dbg --dbg-seed $(echo $n | cksum | cut -c1-6) \
		--out $O/r$n > $O/r$n/tb.log 2>&1 || { tail -3 $O/r$n/tb.log; return 1; }
	f=; [ -s $O/r$n/frames.bin ] && f="--frames $O/x$n/frames.bin $O/r$n/frames.bin"
	echo "$n: $(grep -h 'stops,\|^tb: --dbg' $O/r$n/tb.log | tr '\n' ' ')"
	python3 $ROOT/tools/tracediff --bus $O/x$n/bus.txt $O/r$n/bus.txt $f --events $O/x$n/events.txt | tail -1 | sed 's/^/    /'
	python3 $ROOT/tools/tracediff --bus $O/x$n/bus.txt $O/r$n/bus.txt $f --events $O/x$n/events.txt > /dev/null || return 1
	python3 $ROOT/tools/dbgcheck.py $mode $O/x$n/dbg.txt $O/r$n/dbg.txt $O/x$n/bus.txt | sed 's/^/    /'
	python3 $ROOT/tools/dbgcheck.py $mode $O/x$n/dbg.txt $O/r$n/dbg.txt $O/x$n/bus.txt > /dev/null || return 1
	rm -f $O/[xr]$n/bus.txt $O/[xr]$n/events.txt $O/[xr]$n/frames.bin
}
# mkmut NAME SED: a mutant model $B/NAME/Vdragon_core (dragon_core.v edited)
mkmut() {
	mkdir -p $B/$1/rtl; cp $ROOT/rtl/*.v $B/$1/rtl/
	sed -i "$2" $B/$1/rtl/dragon_core.v
	! cmp -s $ROOT/rtl/dragon_core.v $B/$1/rtl/dragon_core.v || { echo "$1: the mutation did not apply"; return 1; }
	verilator --cc --exe --build -j 2 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -CFLAGS -O2 \
	  $ROOT/rtl/lint.vlt --top-module dragon_core -GRAM_INIT="\"$(pwd)/$B/ram_init.hex\"" -Mdir $B/$1/obj \
	  $B/$1/rtl/*.v $(pwd)/tb.cpp $ROOT/fw/caswr.c -o ../Vdragon_core > $B/$1/build.log 2>&1 || { tail -5 $B/$1/build.log; return 1; }
}
# random ticks: rt SEED N LO HI -> N sorted ticks in [LO, HI)
rt() { python3 -c "import random, sys; random.seed($1); print('\n'.join(map(str, sorted(random.randrange($3, $4) for i in range($2)))))"; }

sc() { case $1 in
# dbgbp: breakpoints at the reset entry (the first boundary, tick 64), the IRQ
# handler (ROM), BASIC's poll loop for one window (IRQs return there: hits
# just after an RTI), the RAM IRQ jump, an RTS POKEd to RAM and EXECed
bp)	one bp $B/Vdragon_core 330 '66:POKE20000,57:EXEC20000:FORI=1TO50:NEXT\n' exact \
	  "--dbg-pc b3b4,9d3d,10c,4e20,bbca@20000000-20300000" "" \
	  'bp 0 b3b4' 'bp 1 9d3d' 'bp 2 10c' 'bp 3 4e20' '@20000000 bp 4 bbca' '@20300000 bc 4' ;;
bpcoco) one bpcoco $B/cocous/Vdragon_core 330 '140:POKE20000,57:EXEC20000\n' exact \
	  "$COR --dbg-pc a027,4e20,a086@17000000-17300000" "$COR" \
	  'bp 0 a027' 'bp 5 4e20' '@17000000 bp 7 a086' '@17300000 bc 7' ;;
# dbgstep: 2000 single steps in four batches through a cputest ROM with the
# random IRQ/FIRQ/NMI/HALT schedule (undocumented ops, pages 2/3, SYNC, CWAI,
# interrupt entries), then step N; and BASIC: next / finish / until / step N
step)	mkdir -p $O/cpu
	python3 $ROOT/tools/cputest/gen.py $O/cpu/s0.rom --seed 1 --part 0 --parts 8 --stim $O/cpu/s0.stim \
	  --stim-ticks $((22 * 284544 + 300000)) > /dev/null || return 1
	st=$(for l in irq firq nmi halt; do printf ' --%s %s' $l "$(sed -n "s/^$l //p" $O/cpu/s0.stim)"; done)
	one step $B/Vdragon_core 22 '' walk "--rom $O/cpu/s0.rom --dbg-ticks 1000000-1500000,2500000-3000000,4000000-4500000,5500000-6200000 $st" \
	  "--rom $O/cpu/s0.rom $st" 'tk 1000000' '500*s 1' 'tk 2500000' '500*s 1' 'tk 4000000' '500*s 1' 'tk 5500000' '500*s 1' '10*s 37' || return 1
	one stepb $B/Vdragon_core 140 '66:FORI=1TO20:?I:NEXT\n' walk "--dbg-ticks 30000000-41000000" "" \
	  'tk 30000000' '40*n' 'fin' '20*n' 'u 9d3d' '30*s 1' 'fin' '30*n' 'u bbca' 's 100' 's 1000' '3*fin' '200*n' ;;
# distest: dis6809 against XRoar's -trace output of the cputest ROMs
dis)	mkdir -p $O/cpu; cc -O2 -o $O/distest distest.c $ROOT/fw/dis6809.c || return 1
	for p in 0 1 2 3 4 5 6 7; do
	  python3 $ROOT/tools/cputest/gen.py $O/cpu/p$p.rom --seed 1 --part $p --parts 8 > /dev/null || return 1
	  XREF_STOP_TICKS=6000000 $XDBG -ui null -ao null -no-ratelimit -q -default-machine dragon32 -machine dragon32 \
	    -tv-type pal -rompath $O/cpu -no-machine-cart -extbas $(cd $O/cpu && pwd)/p$p.rom -ram 32 -trace 2> /dev/null
	done | $O/distest ;;
# asmtest: the line assembler round trip (asmtest.c), the canonical lines
# also through lwasm (if installed: LWASM, default $D32_REF/tools/bin/lwasm)
asm)	mkdir -p $O/asm; cc -O2 -o $O/asmtest asmtest.c || return 1
	$O/asmtest $O/asm || return 1
	L=${LWASM:-${D32_REF:-$ROOT/../ref}/tools/bin/lwasm}
	if [ ! -x "$L" ]; then echo "asm: no lwasm ($L): skipped"; return 0; fi
	for f in $O/asm/c*.asm; do
	  "$L" --6809 -f raw -o ${f%.asm}.lw $f > ${f%.asm}.log 2>&1 || { head -5 ${f%.asm}.log; return 1; }
	  cmp ${f%.asm}.lw ${f%.asm}.bin || return 1
	done
	echo "asm: lwasm gives the same bytes ($(cat $O/asm/c*.asm | grep -vc '^ \(org\|pragma\)') lines)" ;;
# dbgedit: register and RAM edits at breakpoints, XRoar applying the same at
# the same hook: code POKEd into RAM by the monitor (32K D32, SAM M=2), a PC
# redirect + A + RAM operand edit before it runs, CC.I cleared in the IRQ
# handler with the IRQ still pending (taken at that boundary), X/Y/U, D at
# the RTS; D64 in 64K mode (map type 1): upper-32K RAM poked, PRINTed
edit)	E1='M4e20=86 41 b7 04 00 39' E2='PC=4e22,A=42,M4e24=01' E3='CC&=ef' E4='X=1234,Y=5678,U=0f0f' E5='D=3132'
	XED="10c:20:$E1;10c:60:$E3;9d3d:70:$E4;4e20:1:$E2;4e25:1:$E5"
	one edit $B/Vdragon_core 200 '66:EXEC20000\n' exact "--dbg-pc 10c,4e20,4e25,9d3d" "" \
	  'bp 0 10c' 'bp 1 4e20' 'bp 2 4e25' 'bp 3 9d3d' 'at 10c 20' "e $E1" 'at 10c 60' "e $E3" 'at 4e20 1' "e $E2" \
	  'at 4e25 1' "e $E5" 'at 9d3d 70' "e $E4"; r=$?; XED=; return $r ;;
edit64)	XED=10c:140:M9000=5a
	one edit64 $B/Vdragon_core 230 '66:EXEC\n;170:?PEEK(36864)\n' exact "$D64R --dbg-pc 10c" "$D64R" 'bp 0 10c' 'at 10c 140' 'e M9000=5a' ;;
# dbgbrk: break requests at random ticks (a boundary stop at the first hook
# at or after the request) in BASIC and in a SYNC loop; HCF: no boundary for a
# frame, so the stop is mid-instruction
brk)	one brk $B/Vdragon_core 230 '66:FORI=1TO9999:NEXT\n' walk \
	  "--dbg-ticks $(rt 7 50 1000000 62000000 | awk '{printf "%s%d-%d", (NR > 1 ? "," : ""), $1, $1 + 20000}')" "" \
	  "$(rt 7 50 1000000 62000000 | sed 's/.*/@& brk/')" || return 1
	mkdir -p $O/cpu
	python3 $ROOT/tools/cputest/gen.py $O/cpu/y0.rom --seed 1 --sync 0 --stim $O/cpu/y0.stim --stim-ticks 3000000 > /dev/null || return 1
	st=$(for l in irq firq nmi halt; do printf ' --%s %s' $l "$(sed -n "s/^$l //p" $O/cpu/y0.stim)"; done)
	one brky $B/Vdragon_core 10 '' walk \
	  "--rom $O/cpu/y0.rom $st --dbg-ticks $(rt 9 20 100000 2800000 | awk '{printf "%s%d-%d", (NR > 1 ? "," : ""), $1, $1 + 20000}')" \
	  "--rom $O/cpu/y0.rom $st" "$(rt 9 20 100000 2800000 | sed 's/.*/@& brk/')" || return 1
	python3 $ROOT/tools/cputest/gen.py $O/cpu/h0.rom --seed 1 --part 0 --hcf 14 > /dev/null || return 1
	one brkh $B/Vdragon_core 3 '' walk "--rom $O/cpu/h0.rom --dbg-ticks 0-900000" "--rom $O/cpu/h0.rom" '@300000 brk' ;;
# dbgmut: the stop one tick late (dbg_hold without the combinational hit:
# the SAM has started the opcode fetch); the resume check must fail
mut)	mkmut mutdbg 's/^assign dbg_hold = dbg_hit | dbg_stopped;/assign dbg_hold = dbg_stopped;/' || return 1
	printf 'bp 0 8000\n' > $O/mut.dbg; mkdir -p $O/rmut
	if $B/mutdbg/Vdragon_core --frames 2 --no-frames --dbg $O/mut.dbg --out $O/rmut > $O/rmut/tb.log 2>&1; then
	  echo "mut: the late stop was NOT caught"; return 1; fi
	echo "mut: late stop caught: $(grep -o 'late stop.*' $O/rmut/tb.log | head -1)"; grep -q 'late stop' $O/rmut/tb.log ;;
# dbgwp: watchpoints (each hit stops at the next boundary; the WP lines = the
# hits XRoar's own watchpoint check reports, 0008 XREF_DBG_WP): screen writes
# and PIA0 reads while BASIC prints; the vectors and the dead $FFFF cycles;
# four at once on the stack (several hits per instruction: the first one,
# the lowest watchpoint in its cycle), BASIC's cursor and the keyboard row
wp)	one wp $B/Vdragon_core 230 '66:FORI=1TO9999:?I:NEXT\n' exact \
	  "--dbg-wp 400-5ff:w@30000000-62000000,ff00-ff03:r@30000002-30600002" "--dbg-hold 500" \
	  '@30000000 wp 0 400 5ff w' '@30000002 wp 1 ff00 ff03 r' '@30600002 wc 1' '@62000000 wc 0' ;;
wpv)	one wpv $B/Vdragon_core 80 '' exact "--dbg-wp fff0-ffff:r@20000000-20100000" "--dbg-hold 2000" \
	  '@20000000 wp 0 fff0 ffff r' '@20100000 wc 0' ;;
wps)	one wps $B/Vdragon_core 80 '' exact \
	  "--dbg-wp 7f00-7fff:w@20000000-20400000,7000-7fff:rw@20000002-20400002,88-89:rw@20000004-20400004,ff00-ff00:r@20000006-20400006" \
	  "--dbg-hold 2000" '@20000000 wp 0 7f00 7fff w' '@20000002 wp 1 7000 7fff rw' '@20000004 wp 2 88 89 rw' \
	  '@20000006 wp 3 ff00 ff00 r' '@20400000 wc 0' '@20400002 wc 1' '@20400004 wc 2' '@20400006 wc 3' ;;
# the mutant (in dbgmut): the dead $FFFF cycles not checked; wpv must fail
wpmut)	mkmut mutwp "s/if (cs \&\& |dbg_wpm \&\& !dbg_wh) begin/if (cs \&\& |dbg_wpm \&\& !dbg_wh \&\& cyc_addr != 16'hffff) begin/" || return 1
	if one wpmut $B/mutwp/Vdragon_core 80 '' exact "--dbg-wp fff0-ffff:r@20000000-20100000" "--dbg-hold 2000" \
	  '@20000000 wp 0 fff0 ffff r' '@20100000 wc 0'; then echo "wpmut: the unchecked dead cycles were NOT caught"; return 1; fi
	echo "wpmut: caught (expected)" ;;
# dbghist: the trace ring at IRQ-handler breakpoints (the IRQ vector before
# the newest entry), a tick stop and after 300 steps = XRoar's hooks
hist)	one hist $B/Vdragon_core 90 '66:FORI=1TO9999:?I:NEXT\n' hist "--dbg-ticks 19000000-24500000" "" \
	  '@20000000 bp 0 9d3d' hist go hist go hist go hist go 'bc 0' 'tk 22000000' hist 's 300' hist 'tk 23500000' hist go ;;
*)	echo "dbg: unknown scenario $1"; return 1 ;;
esac; }

fail=0
set -- ${DBGS:-$(case $G in dbgbp) echo bp bpcoco ;; dbgstep) echo dis asm step ;; dbgedit) echo edit edit64 ;; dbgbrk) echo brk ;; dbgmut) echo mut wpmut ;; dbgwp) echo wp wpv wps ;; dbghist) echo hist ;; esac)}
while [ $# -gt 0 ]; do
	sc $1 > $O/$1.log 2>&1 & p1=$!; a=$1; shift
	if [ "$J" -gt 1 ] && [ $# -gt 0 ]; then sc $1 > $O/$1.log 2>&1 & p2=$!; b=$1; shift; else p2=; b=; fi
	wait $p1 || { fail=1; echo "$a: FAIL" >> $O/$a.log; }; cat $O/$a.log
	if [ -n "$p2" ]; then wait $p2 || { fail=1; echo "$b: FAIL" >> $O/$b.log; }; cat $O/$b.log; fi
done
exit $fail
