#!/bin/sh
# gates_m7.sh - M7: every Dragon gate (unchanged bitstream) and the CoCo
# gates, two lanes (logs in sim/gates/).
#   setsid nohup sh tools/gates_m7.sh > sim/gates/run.log 2>&1 &
# Lane A: sim/system (J=1: one scenario at a time); lane B: sim/board + unit
# sims + synth/depth of both families.  LANES=2 runs them in parallel; the
# default runs A then B (at most one heavy sim, another agent shares the cores).
# RESULT lines go to sim/gates/summary.txt as soon as each gate ends.
# Restart-safe: gates recorded as PASS there are skipped (after a container
# restart: rm -rf sim/*/build first, then run it again); delete summary.txt
# for a new full run.  GATES_ONLY='dir:target ...' runs just those.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
mkdir -p "$G"
touch "$G/summary.txt"; sed -i '/^DONE/d' "$G/summary.txt"
gate() { d=$1; t=$2; l=$G/$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$G/summary.txt" && return 0
    [ -n "$GATES_ONLY" ] && case " $GATES_ONLY " in *" $d:$t "*) ;; *) return 0 ;; esac
    if (cd "$R/$d" && make J=1 $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$G/summary.txt"; }
clean_board() { find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 2>/dev/null | xargs -0 rm -f; }
laneA() {
    for t in cmp m2 cart warm ghost cputest tape dos media rec cue rate d64 coco fmt; do
        gate sim/system $t
        rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
    done; }
laneB() {
    for t in lint lint-coco all cocoall roms e2e rec ce-mutant synth synth-coco depth depth-coco fmt; do
        gate sim/board $t; clean_board
    done
    gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test; }
s0=$(date +%s)
if [ "${LANES:-1}" = 2 ]; then laneA & a=$!; laneB & b=$!; wait $a; wait $b
else laneA; laneB; fi                       # default: one lane (the OS-9 agent shares the cores)
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$G/summary.txt"
