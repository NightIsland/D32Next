#!/bin/sh
# gates_m5h.sh - M5h: every gate once, two lanes in parallel (logs in sim/gates/).
#   setsid nohup sh tools/gates_m5h.sh > sim/gates/run.log 2>&1 &
# Lane A: sim/system (J=1: one scenario at a time, so at most two heavy sims
# run; J=2 once lane B is done); lane B: sim/board + unit sims.  Every gate deletes its large traces
# itself (Makefiles); the lanes also remove what a gate left in its output
# directories.  RESULT lines: sim/gates/summary.txt, one per gate as soon as
# it finishes, with its wall time.  Restart-safe: gates already recorded as
# PASS there are skipped, so after a container restart (rm -rf sim/*/build
# first) running it again resumes; delete summary.txt for a full new run.
# At the end the Verilator object directories are removed (the binaries stay)
# and the disk use of sim/ is recorded.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
mkdir -p "$G"
touch "$G/summary.txt"; sed -i '/^DONE/d' "$G/summary.txt"; rm -f "$G/.laneB_done"
gate() { d=$1; t=$2; l=$G/$(basename "$d")_$t.log; s=$(date +%s); j=1
    grep -q "^PASS $d $t " "$G/summary.txt" && return 0
    [ -e "$G/.laneB_done" ] && j=2
    if (cd "$R/$d" && make J=$j $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$G/summary.txt"; }
laneA() {
    for t in cmp m2 cart warm ghost cputest tape dos media fmt rec cue d64; do
        gate sim/system $t
        rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
    done; }
laneB() {
    for t in all e2e fmt rec roms ce-mutant synth depth; do
        gate sim/board $t
        find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 | xargs -0 rm -f
    done
    gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test
    touch "$G/.laneB_done"; }
s0=$(date +%s)
laneA & a=$!
laneB & b=$!
wait $a; wait $b
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$G/summary.txt"
