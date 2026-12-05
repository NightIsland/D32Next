#!/bin/sh
# harness.sh - D32Next M10.4: run the fastfp equivalence harness (harness.s)
# in the reference XRoar (tools/xroar-ref/run.sh) for each ROM.
#   sh tools/fastfp/harness.sh PAIRS [ROM ...]     ROM: d32 d64 coco (default all)
# PAIRS operand pairs per ROM, in chunks of up to 200000 (one XRoar run each,
# its own seed; ~1 min).  Restart-safe: tools/fastfp/out/PAIRS/ROM.txt keeps one
# line per finished chunk ("chunk SEED PAIRS DIFFS"); a ROM is done when its
# chunks add up to PAIRS.  Exit 1 on any differing pair or a missing result.
# A ROM whose file is missing in roms/ is skipped, with the reason.
set -eu
cd "$(dirname "$0")/../.."
N=$1; shift
[ $# -gt 0 ] || set -- d32 d64 coco
L=${LWASM:-${D32_REF:-/home/claude/ref}/tools/bin/lwasm}
O=tools/fastfp/out/$N
mkdir -p $O
bad=0
for r; do
	case $r in
	d32)  sym="-DENTRY=0x9279 -DSHIFT=0x91e0 -DCOPY=0x93b6 -DNORM=0x9165"; m="--machine dragon32 --rom roms/d32.rom"; f=roms/d32.rom ;;
	d64)  sym="-DENTRY=0x9279 -DSHIFT=0x91e0 -DCOPY=0x93b6 -DNORM=0x9165"; m="--machine dragon64 --rom roms/d64_1.rom --altbas roms/d64_2.rom"; f=roms/d64_1.rom ;;
	coco) sym="-DENTRY=0xbad0 -DSHIFT=0xba97 -DCOPY=0xbc0b -DNORM=0xba1c"; m="--machine coco"; f=roms/bas13.rom ;;
	*) echo "harness.sh: unknown ROM $r" >&2; exit 2 ;;
	esac
	[ -f $f ] || { echo "$r: SKIP ($f missing)"; continue; }
	$L --raw $sym -o $O/h_$r.bin --list=$O/h_$r.lst tools/fastfp/harness.s
	python3 -c "import sys; d = open(sys.argv[1], 'rb').read(); open(sys.argv[1], 'wb').write(d + b'\xff' * (16384 - len(d)))" $O/h_$r.bin
	pc() { grep -m1 -E "\):[0-9]+ +$1 " $O/h_$r.lst | cut -c1-4 | tr A-F a-f; }
	P=$(pc params) D=$(pc donepc) F=$(pc diffpc)
	touch $O/$r.txt
	k=0
	while :; do
		done_=$(awk '{s += $3} END {print s + 0}' $O/$r.txt)
		[ "$done_" -lt "$N" ] || break
		k=$(( $(wc -l < $O/$r.txt) + 1 ))
		n=$(( N - done_ )); [ $n -le 200000 ] || n=200000
		seed=$(printf '%04x%04x' $(( (k * 40503 + 1) & 65535 )) $(( k * 2 + 1 )))
		hx=$(printf '%08x' $n)
		e="$P:1:M7600=$(echo $seed$hx | sed 's/../& /g; s/ $//')"
		rm -rf $O/run_$r
		sh tools/xroar-ref/run.sh $m --cart $O/h_$r.bin --cart-autorun --frames $(( n * 6 / 10 + 400 )) \
			--no-bus --no-events --no-frames --dbg-pc $D,$F --dbg-edit "$e" --out $O/run_$r > /dev/null 2>&1
		res=$(awk -v d=$D '$2 == "DBG" && $3 == d {print $6; exit}' $O/run_$r/dbg.txt)
		[ -n "$res" ] || { echo "$r: chunk $k: no result (harness did not finish)"; bad=1; break; }
		[ $res = 0000 ] || { echo "$r: chunk $k: first differing pairs:"; awk -v f=$F '$3 == f' $O/run_$r/dbg.txt | head -3; }
		echo "chunk $seed $n $((0x$res))" >> $O/$r.txt
		rm -rf $O/run_$r
	done
	awk -v r=$r '{p += $3; d += $4} END {printf "%s: %d pairs, %d differ\n", r, p, d}' $O/$r.txt
	awk '{d += $4} END {exit d > 0}' $O/$r.txt || bad=1
done
exit $bad
