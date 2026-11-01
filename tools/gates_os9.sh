#!/bin/sh
# gates_os9.sh - M9.1: every existing gate once plus the OS-9 scenarios, one
# lane (logs in sim/gates/): at most one heavy sim of ours at a time, since the
# 2-sim limit is shared with another agent.  From gates_pkg2.sh/gates_m5h.sh.
#   setsid nohup sh tools/gates_os9.sh > sim/gates/run.log 2>&1 &
# GFMT=1 adds both fmt gates (needed when wd2797 or the media arbiter changes).
# Every gate deletes its large traces itself (Makefiles); the lane also removes
# what a gate left in its output directories.  RESULT lines:
# sim/gates/summary.txt, one per gate as soon as it finishes, with its wall
# time.  Restart-safe: gates already recorded as PASS there are skipped, so
# after a container restart (rm -rf sim/*/build first) running it again
# resumes; delete summary.txt for a full new run.  At the end the Verilator
# object directories are removed (the binaries stay) and the disk use of sim/
# is recorded.
export D32_REF=${D32_REF:-/home/claude/ref}
# XRoar with patch 0007 (M9.1 GM0 late-fetch HAZARD tags): build it with
#   tools/xroar-ref/build.sh $D32_REF/xroar-1.12.1 $D32_REF/xroar-build-os9
# (the shared $D32_REF/xroar-build is left alone while other agents use it)
[ -x "$D32_REF/xroar-build-os9/src/xroar" ] && export XROAR=${XROAR:-$D32_REF/xroar-build-os9/src/xroar}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
mkdir -p "$G"
touch "$G/summary.txt"; sed -i '/^DONE/d' "$G/summary.txt"
gate() { d=$1; t=$2; l=$G/$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$G/summary.txt" && return 0
    if (cd "$R/$d" && make J=1 $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$G/summary.txt"; }
F=; [ "${GFMT:-0}" = 1 ] && F=fmt; unset FMT
s0=$(date +%s)
for t in cmp m2 cart warm ghost cputest tape dos media $F rec cue rate d64 os9; do
    gate sim/system $t
    rm -rf "$R"/sim/system/out_*/ "$R"/sim/system/out
done
for t in lint all e2e $F rec roms os9 ce-mutant synth depth; do
    gate sim/board $t
    find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 | xargs -0 rm -f
done
# the unit sims use XROAR as the XRoar source directory: not the binary
unset XROAR
gate sim/vdg test; gate sim/hdmi all; gate sim/pia test; gate sim/sam test
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$G/summary.txt"
