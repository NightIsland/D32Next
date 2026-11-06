#!/bin/sh
# gates_m11.sh - M11 (CPU debug monitor) branch gates: the smoke tier, the
# dbg* gates and the gates dragon_core / mc6809i / ks3_board / the helper can
# affect, all with the debug unit built in (DEBUG = 1) and nothing armed.
#   setsid nohup sh tools/gates_m11.sh > sim/gates/m11_run.log 2>&1 &
# One gate at a time (J=1; a second agent shares the 2 cores).  RESULT lines
# go to sim/gates/m11_summary.txt as soon as each gate ends; gates recorded
# as PASS there are skipped (restart-safe; after a container restart: rm -rf
# sim/*/build first).  GATES_ONLY='dir:target ...' runs just those.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
S=$G/m11_summary.txt
mkdir -p "$G"
touch "$S"; sed -i '/^DONE/d' "$S"
# gate DIR TARGET: returns 1 if skipped (PASS already, or not in GATES_ONLY)
gate() { d=$1; t=$2; l=$G/m11_$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$S" && return 1
    [ -n "$GATES_ONLY" ] && case " $GATES_ONLY " in *" $d:$t "*) ;; *) return 1 ;; esac
    if (cd "$R/$d" && make J=1 $t) > "$l" 2>&1; then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$S"; return 0; }
s0=$(date +%s)
for t in lint lint-coco synth synth-coco depth depth-coco; do gate sim/board $t; done
for t in cmp m2 dbgbp dbgstep dbgedit dbgbrk dbgmut cputest cart warm dos d64 coco; do
    gate sim/system $t && rm -rf "$R"/sim/system/out_[a-ce-z]*/ "$R"/sim/system/out
done
for t in dbg all cocoall roms e2e ce-mutant; do
    gate sim/board $t && find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 2>/dev/null | xargs -0 rm -f
done
unset XROAR
for d in vdg:test hdmi:all pia:test sam:test; do gate sim/${d%:*} ${d#*:}; done
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $(( $(date +%s) - s0 ))s wall" >> "$S"
