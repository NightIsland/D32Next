#!/bin/sh
# gates_pkg2.sh - pkg2 gate list (helper banks, per-machine clocks), two lanes
# in parallel (logs in sim/gates/); from gates_m5h.sh.  No fmt gates: wd2797
# and the arbiter are untouched.  sim/system: quick sanity only (tick-based,
# no core change).
#   setsid nohup sh tools/gates_pkg2.sh > sim/gates/run.log 2>&1 &
# Lane A: sim/system cmp m2 d64, then sim/board e2e rec and the unit sims
# (J=1: at most two heavy sims run; J=2 once lane B is done); lane B: sim/board
# lint all roms ce-mutant synth depth.  Every gate deletes its large traces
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
    for t in cmp m2 d64; do
        gate sim/system $t
        rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
    done
    for t in e2e rec; do gate sim/board $t; clean_board "$R/sim/board/out/$t"; done
    gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test; }
# large traces of finished gates in $1 (lane B: all of out/ but lane A's $2 $3)
clean_board() {
    [ -d "$1" ] && find "$1" \( -path "$1/${2:-.none}" -o -path "$1/${3:-.none}" \) -prune -o \
      \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 | xargs -0 rm -f; }
laneB() {
    for t in lint all roms ce-mutant synth depth; do gate sim/board $t; clean_board "$R/sim/board/out" e2e rec; done
    touch "$G/.laneB_done"; }
s0=$(date +%s)
laneA & a=$!
laneB & b=$!
wait $a; wait $b
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$G/summary.txt"
