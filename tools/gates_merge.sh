#!/bin/sh
# gates_merge.sh - the full gate suite on the m7 + os9 merge: union of
# gates_m7.sh and gates_os9.sh (GFMT=1), logs in sim/gates/.
#   setsid nohup sh tools/gates_merge.sh > sim/gates/run.log 2>&1 &
# Lane A: sim/system; lane B: sim/board, then the unit sims.  LANES=2 (the
# default) runs both lanes in parallel, J=1 each; LANES=1 runs A then B.
# RESULT lines go to sim/gates/summary.txt as soon as each gate ends.
# Restart-safe: gates recorded as PASS there are skipped (after a container
# restart: rm -rf sim/*/build first); delete summary.txt for a new full run.
# GATES_ONLY='dir:target ...' runs just those.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
mkdir -p "$G"
touch "$G/summary.txt"; sed -i '/^DONE/d' "$G/summary.txt"
unset FMT
gate() { d=$1; t=$2; l=$G/$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$G/summary.txt" && return 0
    [ -n "$GATES_ONLY" ] && case " $GATES_ONLY " in *" $d:$t "*) ;; *) return 0 ;; esac
    if (cd "$R/$d" && make J=1 $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$G/summary.txt"; }
laneA() {
    for t in cmp m2 cart warm ghost cputest tape dos media rec cue rate d64 coco fmt os9; do
        gate sim/system $t
        rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
    done; }
laneB() {
    for t in lint lint-coco all cocoall roms e2e rec ce-mutant synth synth-coco depth depth-coco os9 fmt; do
        gate sim/board $t
        find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 2>/dev/null | xargs -0 rm -f
    done
    # the unit sims use XROAR as the XRoar source directory: not the binary
    unset XROAR
    gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test; }
s0=$(date +%s)
if [ "${LANES:-2}" = 2 ]; then laneA & a=$!; laneB & b=$!; wait $a; wait $b
else laneA; laneB; fi
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$G/summary.txt"
