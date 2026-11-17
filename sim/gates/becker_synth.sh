#!/bin/sh
# becker branch: yosys resource deltas (Dragon ks3_top, CoCo D32_COCO=1),
# master 6b2e97d vs this tree.  Restart-safe: a finished stat is kept.
# setsid nohup sh sim/gates/becker_synth.sh > sim/gates/becker_synth.log 2>&1 &
W=$(cd "$(dirname "$0")/../.." && pwd)
S=$W/sim/gates/synth
mkdir -p $S/base
[ -f $S/base/sim/board/synth.ys ] || git -C $W archive 6b2e97d rtl sim/board fw tools | tar -x -C $S/base
for t in base:synth base:synth-coco tree:synth tree:synth-coco; do
	w=${t%%:*}; g=${t#*:}; o=$S/$w.$g.txt
	[ -s $o ] && continue
	d=$W; [ $w = base ] && d=$S/base
	(cd $d/sim/board && make B=$S/b.$w.$g ROOT=$d $g) > $S/$w.$g.log 2>&1 && \
		sed -n '/=== design hierarchy ===/,$p' $S/b.$w.$g/synth_stat.txt $S/b.$w.$g/coco/synth_stat.txt 2>/dev/null > $o
	echo "$t done: $(grep -E 'Number of cells' $o | tail -1)"
done
for g in synth synth-coco; do
	echo "== $g: base -> tree"
	for c in LUT1 LUT2 LUT3 LUT4 LUT5 LUT6 MUXF7 MUXF8 CARRY4 FDRE FDSE FDCE FDPE RAMB18E1 RAMB36E1; do
		a=$(awk -v c=$c '$1 == c { n = $2 } END { print n + 0 }' $S/base.$g.txt); b=$(awk -v c=$c '$1 == c { n = $2 } END { print n + 0 }' $S/tree.$g.txt)
		[ "$a" = "$b" ] || echo "  $c $a -> $b ($((b - a)))"
	done
	la=$(awk '$1 ~ /^LUT[1-6]$/ { n += $2 } END { print n }' $S/base.$g.txt); lb=$(awk '$1 ~ /^LUT[1-6]$/ { n += $2 } END { print n }' $S/tree.$g.txt)
	echo "  LUT total $la -> $lb ($((lb - la)))"
done
echo SYNTH-DONE
