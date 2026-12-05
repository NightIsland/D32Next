#!/bin/sh
# safepc.sh - D32Next M10.4: prove safe_pc and measure the 1x windows, in the
# reference XRoar, for the M12 BASIC workloads (tools/m12/run.sh's mark
# programs), each ROM original and patched (mkpat.py apply; the patched ROMs
# stay in out/safepc, never committed).
#   sh tools/fastfp/safepc.sh [WORKLOAD ...]    (default: all; ~10 min)
# Pass 1 finds the window (POKE1535,1 .. POKE1535,2: watchpoint on $05FF),
# pass 2 logs every instruction in it.  Proof: the multiply is active from
# the fetch at its entry FP_ORG (S = s0; the caller's return address is at
# s0) until an instruction runs with S > s0; any fetch in FP_ORG..FP_END
# outside that, or at safe_pc inside it, is a violation.  Restart-safe:
# out/safepc/RESULTS keeps one line per run:
#   MACHINE VARIANT WORKLOAD CYCLES MUL_ENTRIES SAFE_HITS VIOLATIONS
set -eu
cd "$(dirname "$0")/../.."
O=tools/fastfp/out/safepc
mkdir -p $O
touch $O/RESULTS
[ -s $O/fastfp.pat ] || python3 tools/fastfp/mkpat.py $O/fastfp.pat
[ $# -gt 0 ] || set -- for arith fp print str gfx sort
prog() { case $1 in
for)   echo '10 POKE1535,1:FORI=1TO1000:NEXT:POKE1535,2' ;;
arith) echo '10 POKE1535,1:FORI=1TO200:A=A+I*2-I/3:NEXT:POKE1535,2' ;;
fp)    echo '10 POKE1535,1:FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT:POKE1535,2' ;;
print) echo '10 POKE1535,1:FORI=1TO40:PRINT"HELLO WORLD"\;I:NEXT:POKE1535,2' ;;
str)   echo '10 CLEAR1000:POKE1535,1:FORI=1TO100:A$=A$+"X":B$=MID$(A$,I,1)+LEFT$(A$,5):NEXT:POKE1535,2' ;;
gfx)   echo '10 POKE1535,1:PMODE4,1:PCLS:FORI=0TO255STEP8:LINE(0,0)-(I,191),PSET:NEXT:CIRCLE(128,96),80:POKE1535,2' ;;
sort)  echo '10 POKE1535,1:DIMA(30):FORI=1TO30:A(I)=RND(100):NEXT:FORI=1TO29:FORJ=I+1TO30:IFA(I)>A(J)THENT=A(I):A(I)=A(J):A(J)=T|20 NEXTJ,I:POKE1535,2' ;;
*) echo "safepc.sh: unknown workload $1" >&2; exit 2 ;;
esac; }
for m in d32 d64 coco; do
	case $m in
	d32)  f=roms/d32.rom;   lo=9279 hi=92d8 sp=84dc ;;
	d64)  f=roms/d64_1.rom; lo=9279 hi=92d8 sp=84dc ;;
	coco) f=roms/bas13.rom; lo=bad0 hi=bb2d sp=adc6 ;;
	esac
	[ -f $f ] || { echo "$m: SKIP ($f missing)"; continue; }
	[ -s $O/p_$m.rom ] || python3 tools/fastfp/mkpat.py apply $O/fastfp.pat $f $O/p_$m.rom > /dev/null
	for v in rom pat; do
		r=$f; [ $v = pat ] && r=$O/p_$m.rom
		case $m in
		d32)  M="--machine dragon32 --rom $r" ;;
		d64)  M="--machine dragon64 --rom $r --altbas roms/d64_2.rom" ;;
		coco) c=$O/coco_$v.rom; cat roms/extbas11.rom $r > $c; M="--machine coco --rom $c" ;;
		esac
		for w; do
			grep -q "^$m $v $w " $O/RESULTS && continue
			keys=$(python3 -c '
import sys; f, out = 66, []
for l in [x for x in sys.argv[1].split("|") if x] + ["RUN"]:
    out.append("%d:%s\\n" % (f, l)); f += 4 * (len(l.replace("\\;", ";")) + 1) + 40
print(";".join(out))' "$(prog $w)")
			d=$O/run_$m
			rm -rf $d
			sh tools/xroar-ref/run.sh $M --key-hold 2 --key-gap 2 --frames 6000 --keys "$keys" --no-bus --no-events --no-frames \
				--dbg-wp 5ff-5ff:w --out $d > /dev/null 2>&1
			A=$(awk '$2 == "WP" && $5 == "01" {print $1; exit}' $d/dbg.txt)
			B=$(awk '$2 == "WP" && $5 == "02" {print $1; exit}' $d/dbg.txt)
			[ -n "$A" ] && [ -n "$B" ] || { echo "$m $v $w: markers missing"; exit 1; }
			sh tools/xroar-ref/run.sh $M --key-hold 2 --key-gap 2 --ticks $B --keys "$keys" --no-bus --no-events --no-frames \
				--dbg-ticks "$A-$B" --out $d > /dev/null 2>&1
			python3 - $d/dbg.txt $lo $hi $sp "$m $v $w $(( (B - A) / 16 ))" >> $O/RESULTS <<'PY'
import sys
lo, hi, sp = (int(x, 16) for x in sys.argv[2:5])
act, ent, hits, bad = None, 0, 0, 0
for l in open(sys.argv[1]):
    f = l.split()
    if f[1] != 'DBG': continue
    pc, s = int(f[2], 16), int(f[8], 16)
    if act is not None and s > act: act = None
    if pc == lo and act is None: act, ent = s, ent + 1
    elif lo <= pc <= hi and act is None: bad += 1
    if pc == sp:
        hits += 1
        if act is not None: bad += 1
print(sys.argv[5], ent, hits, bad)
PY
			rm -rf $d
			tail -1 $O/RESULTS
		done
	done
done
awk '$7 != 0 {b = 1} END {exit b}' $O/RESULTS
