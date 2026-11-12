#!/bin/sh
# gates.sh - the D32Next gate runner (replaces the per-branch gates_*.sh).
#   sh tools/gates.sh smoke     smoke tier: every feature branch and merge (~30 min)
#   sh tools/gates.sh full      every gate (periodic, before packages/Vivado/
#                               release; ~8 h): setsid nohup sh tools/gates.sh
#                               full > sim/gates/full.log 2>&1 &
#   GATES='sim/system:dos sim/board:roms' sh tools/gates.sh
#                               targeted gates (pick them from the table)
# Lane A: the sim/system gates; lane B: the rest (smoke: balanced by hand).
# LANES=2 (default) runs both in parallel, J=1 each; LANES=1 runs A then B.
# Results: one line per gate in sim/gates/<smoke|full|gates>.txt as soon as
# it ends, logs sim/gates/*.log.  board:os9-short (~13 min) is targeted only.
# Restart-safe: gates already PASS there are skipped (after a container
# restart: rm -rf sim/*/build first); delete the file for a new run.
#
# Area (what the change touches)   gates (dir:target; smoke always as well)
# FDC, media arbiter, dsk_*        system:dos fmt media os9 d64, board:roms e2e
#                                  fmt os9; CoCo RS-DOS: system:coco
# tape: cas_player, recorder       system:tape rec cue rate media, board:rec all
# video: vdg6847, HDMI, scaler     vdg:test hdmi:all, board:all cocoall,
#                                  system:cmp coco
# CPU: mc6809i                     system:cputest cmp m2 cart warm ghost d64
# SAM: sam6883, rates              sam:test, system:rate d64 cmp, board:all
# PIA, keyboard                    pia:test, system:ghost m2 cart, board:all
# CoCo (COCO = 1)                  system:coco, board:cocoall
# board glue, helper, firmware     board:all e2e roms rec fmt os9 ce-mutant
# debug unit, monitor (M11)       system:dbgbp dbgstep dbgedit dbgbrk dbgmut,
#                                  board:dbg
# timing, ce, multicycle           board:all ce-mutant synth depth
# CPU turbo (M10.2), ROM cache     system:turbo turbo-d1 cputest cmp m2 dbgbp, board:turbo turbo-d1
#                                  all ce-mutant depth
# MMU (M9.2 i-MMU-nity), xm_* writes system:mmu mmuoff os9l2 cmp m2 d64 turbo
#                                  turbo-d1 cputest, board:mmu all turbo
#                                  ce-mutant synth depth (os9l2: lwtools + ToolShed)
# The CoCo bitstream's synth/depth/lint: board:synth-coco depth-coco lint-coco.
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
T=${1:-gates}
U="sim/vdg:test sim/hdmi:all sim/pia:test sim/sam:test"
case $T in
smoke) A="sim/system:cmp sim/system:m2 sim/system:dbgbp sim/system:fmt-short sim/system:os9-short sim/system:media-short sim/system:turbo-short $U"
       B="sim/board:lint sim/board:lint-coco sim/board:synth sim/board:depth sim/board:fmt-short sim/system:coco-short" ;;
full)  A=$(for t in cmp m2 cart warm ghost cputest dbgbp dbgstep dbgedit dbgbrk dbgmut tape dos media rec cue rate d64 coco fmt os9 turbo turbo-d1 mmu mmuoff os9l2; do printf 'sim/system:%s ' $t; done)
       B="$(for t in lint lint-coco all cocoall roms e2e rec ce-mutant dbg turbo turbo-d1 synth synth-coco depth depth-coco os9 fmt mmu; do printf 'sim/board:%s ' $t; done)$U" ;;
gates) [ -n "$GATES" ] || { sed -n '2,8p' "$0"; exit 2; }
       A=; B=; for g in $GATES; do case $g in sim/system:*) A="$A $g" ;; *) B="$B $g" ;; esac; done ;;
*)     sed -n '2,8p' "$0"; exit 2 ;;
esac
S=$G/$T.txt
mkdir -p "$G"; touch "$S"; sed -i '/^DONE/d' "$S"
unset FMT MEDIA COS OS9S TAPES RECS CUES RATES D64S   # the scenario lists: the Makefiles' own
lane() { for g; do d=${g%%:*}; t=${g#*:}; l=$G/$(basename "$d")_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$S" && continue
    # the unit sims use XROAR as the XRoar source directory: not the binary
    if (cd "$R/$d" && case $d in sim/system|sim/board) ;; *) unset XROAR ;; esac && make J=1 "$t") > "$l" 2>&1
    then r=PASS; else r=FAIL; fi
    echo "$r $d $t $(( $(date +%s) - s ))s" >> "$S"
    # a gate's own outputs only (coco-short runs in lane B in the smoke tier)
    case $d:$t in sim/system:cmp) o=out ;; sim/system:cputest) o=out_cpu ;; sim/system:dbg*) o=out_dbg ;; sim/system:*) o=out_${t%-short} ;; *) o= ;; esac
    [ -n "$o" ] && rm -rf "$R/sim/system/$o"
    [ $d = sim/board ] && find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 2>/dev/null | xargs -0 rm -f
    done; }
s0=$(date +%s)
if [ "${LANES:-2}" = 2 ]; then lane $A & a=$!; lane $B & b=$!; wait $a; wait $b
else lane $A; lane $B; fi
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $T $(( $(date +%s) - s0 ))s wall; $(grep -c '^FAIL' "$S") FAIL; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$S"
