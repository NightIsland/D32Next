#!/bin/sh
# gates_m6.sh - M6: every gate once, two lanes in parallel (logs in sim/gates/).
#   setsid nohup sh tools/gates_m6.sh > sim/gates/run.log 2>&1 &
# Lane A: sim/system; lane B: sim/board + unit sims.  Each gate's outputs are
# deleted after it ran (disk).  RESULT lines: sim/gates/summary.txt, one per
# gate as soon as it finishes.  Restart-safe: gates already recorded as PASS
# there are skipped, so after a container restart (rm -rf sim/*/build first)
# running it again resumes; delete summary.txt for a full new run.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
mkdir -p "$G"
touch "$G/summary.txt"; sed -i '/^DONE$/d' "$G/summary.txt"
gate() { d=$1; t=$2; l=$G/$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$G/summary.txt" && return 0
    if (cd "$R/$d" && make $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$G/summary.txt"; }
laneA() {
    for t in cmp m2 cart warm ghost cputest tape dos media rec cue d64; do
        gate sim/system $t
        rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
    done; }
laneB() {
    for t in all e2e rec roms ce-mutant depth; do
        gate sim/board $t
        find "$R/sim/board/out" -name 'bus*.txt' -o -name 'frames.bin' | xargs rm -f
    done
    gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test; }
laneA & a=$!
laneB & b=$!
wait $a; wait $b
echo DONE >> "$G/summary.txt"
