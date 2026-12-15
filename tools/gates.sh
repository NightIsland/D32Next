#!/bin/sh
# gates.sh - the D32Next gate runner (replaces the per-branch gates_*.sh).
#   sh tools/gates.sh smoke     smoke tier: every feature branch and merge (~1 h)
#   sh tools/gates.sh full      every gate in its long form (periodic, before
#                               packages/Vivado/release; ~18 h uncached):
#                               setsid nohup sh tools/gates.sh full > sim/gates/full.log 2>&1 &
#   sh tools/gates.sh full force   the same, ignoring the cache (= NOCACHE=1)
#   GATES='sim/system:dos-short sim/board:mmu-short' sh tools/gates.sh
#                               targeted gates (pick them from the table)
#   sh tools/gates.sh fw        firmware tier: the firmware build (stack check)
#                               and the helper menu test (~5 min); with GATES,
#                               those gates too
#   FWSCOPE='helper roms' ...   firmware-only change: the sim/board gates not
#                               named are looked up by their fingerprint
#                               without the firmware (below)
# Lane A: the sim/system gates; lane B: the rest (smoke: balanced by hand).
# LANES=2 (default) runs both in parallel, J=1 each; LANES=1 runs A then B.
# Results: one line per gate in sim/gates/<smoke|full|gates>.txt as soon as
# it ends, logs sim/gates/*.log.  Restart-safe: gates already PASS there are
# skipped (after a container restart: rm -rf sim/*/build first); delete the
# file for a new run.
#
# Cache: a gate whose inputs are byte-identical to a PASS run is not re-run
# ("PASS <dir> <target> 0s (cached <commit>)").  Its fingerprint is a sha256
# over: "<dir> <target> J=1"; verilator/yosys/python3/cc versions; the
# environment variables the inputs read (every NAME ?= / ${NAME:-} in them,
# plus D32_REF XROAR XMMU XDBG OS9D NITROS9DIR) as set; and "sha256 path" of
# every input file.  The input files are a closure: start with the gate dir's
# files (git ls-files -co --exclude-standard: tracked + new, no out*/build/
# obj*); scan each text file for repo paths (rtl/ fw/ tools/ sim/golden/
# roms/, e.g. $(ROOT)/rtl/x.v, ../../fw/caswr.h) and for bare file names that
# exist beside it (#include "x.h", `include "x.vh"); add what they name and
# scan that too, until nothing is new.  rtl/ and fw/ files are scanned for
# bare names only (their paths are comments), and tools/gates.sh is left out
# (what it passes to make is in the fingerprint).  A path names a file; a directory, or
# a path with make/shell variables (cut at the last existing directory), adds
# that directory's files (rtl/ = rtl/*, roms/ = every ROM); any tools/<x>/
# path adds all of tools/<x>/ (scripts call their siblings).  Outside the
# repo: the XRoar binary run.sh uses (${XROAR:-$D32_REF/xroar-build/src/xroar},
# XMMU, XDBG; it carries tools/xroar-ref/*.patch, also hashed) for sim/system
# sim/board and tools/os9dw; XRoar's source tree ($D32_REF/xroar-1.12.1) for the unit sims
# that compile it; every disk in ${OS9D:-$D32_REF/os9} if OS9D is read (and
# ${OS9T:-$D32_REF/os9-tandy} if OS9T is); for
# tools/os9l2, tools/dw: $D32_REF/tools/bin/* and the NitrOS-9 checkout's HEAD + diff;
# for sim/system tmgtest*: the tmgtest .bin (or its absence: the gate skips).
# Over-inclusion only costs a re-run.  The cache lines
# "<dir> <target> <fingerprint> PASS <secs> <date> <commit>" go to
# sim/gates/cache.txt and to the shared $GATECACHE (default
# /home/claude/gatecache.txt, appended under flock), both read on lookup, so
# a gate passed in any worktree (master in /home/claude/d32next, a branch in
# its own) is not re-run elsewhere on the same inputs.  A FAIL is never
# cached; neither is a PASS whose inputs changed during the run.
# NOCACHE=1 (or "full force") runs every gate (PASSes are still recorded).
# Narrow keys (28 Nov): a sim/board PASS also records "<target>@nofw" with
# the fingerprint taken without fw/ (the firmware: image, sources, headers)
# and with only the target's own test scripts (the *.script names in
# "make -n <target>"), not every script in sim/board.  With FWSCOPE set, a
# sim/board gate whose target is not in it is looked up by that key, so a
# firmware change re-runs only the board gates that show what it changed.
# A hit by the full key adds the narrow key if it is missing.
# The firmware build's own checks (stack >= 3 KiB) are in the fw tier.
#
# Rebase-then-gate: a branch rebases onto current master before its final
# targeted gates + smoke, so the merge is a fast-forward of the tested tree
# and needs no re-run.  If the merged tree differs from the gated one only in
# docs, the branch's gates stand; the cache enforces both automatically
# (unchanged inputs = cached), so a re-run on master costs minutes.
#
# Per branch / merge: the short targeted gates of the area + smoke (~1-1.5 h).
# The long forms (no -short) run in the full tier, before a hardware build,
# package or release, or about weekly.
# Area (what the change touches)   per-branch gates (dir:target; + smoke)
# FDC, media arbiter, dsk_*        system:dos-short d64-short os9fast fastdisk,
#                                  board:os9-short
#                                  (smoke: system fmt/os9/media-short, board
#                                  fmt-short); CoCo RS-DOS: system:coco-short
# tape: cas_player, recorder       system:tape rec cue rate, board:rec all-short
# fast tape loading (cas_fast,     system:tapefast tape cue rec (needs xroar-ref
#   tapefast, fasttape=)           0011), board:rec all-short tapefast; fw: FWSCOPE=
#                                  'helper roms tapefast'
# video: vdg6847, HDMI, scaler     vdg:test hdmi:all, board:all-short cocoall,
#                                  system:cmp coco-short tmgtest-short
# board video write side (pause,   board:rstvid all-short cocoall dbg dbgfb
#   genlock, warm-reset hold)      fb (+ the video row's if the VDG changed)
# CPU: mc6809i                     system:cputest cmp m2 cart warm ghost d64-short
#                                  tmgtest-short
# SAM: sam6883, rates              sam:test, system:rate d64-short cmp
#                                  tmgtest-short, board:all-short
# PIA, keyboard                    pia:test, system:ghost m2 cart tmgtest-short,
#                                  board:all-short
# CoCo (COCO = 1)                  system:coco-short, board:cocoall
# board glue, helper RTL           board:all-short os9-short ce-mutant mmu-short
# firmware only (fw/, no rtl/)     the fw tier + the board gates whose scripts show
#                                  the change, named in FWSCOPE; no smoke
#   start-up from the cards, boot  FWSCOPE='helper roms bootcard' GATES='sim/board:roms
#   card, ROM page, settings save  sim/board:bootcard' (bootcard: cards swapped, ~25 min)
# XADC reader (helper XADC0/1)     board:xadc all-short ce-mutant synth
# debug unit, monitor (M11)        system:dbgbp dbgstep dbgedit dbgbrk dbgmut
#                                  dbgwp dbghist, board:dbg (OSD / frame
#                                  buffer: + board:dbgfb)
# timing, ce, multicycle           board:all-short ce-mutant synth depth
# CPU turbo (M10.2), ROM cache     system:turbo-short turbo-d1-short cputest cmp
#                                  m2 dbgbp (fast disk M10.3: os9fast fastdisk), board:turbo all-short ce-mutant depth
#                                  (turbo-d1 too if DEAD1 timing changed)
# M10.4 fast FP (tools/fastfp,    system:fastfp-short turbo-short snapchain snap-short,
#   FASTFP, page mux, fastfp.pat,  board:fastfp turbo all-short ce-mutant synth,
#   the overlay's patcher)         tools/fastfp:harness-short (XRoar + lwasm);
#                                  full tier: system:fastfp, tools/fastfp:harness
# MMU (M9.2 i-MMU-nity), xm_* writes system:mmu mmuoff-short os9l2-short cmp m2
#                                  d64-short turbo-short turbo-d1-short cputest,
#                                  board:mmu-short all-short ce-mutant synth depth
#                                  (os9l2: lwtools + ToolShed)
# OS-9/NitrOS-9 DriveWire (tools/os9dw: tools/os9dw:short; the long form
#   scripts, dwio patch, recipes)  tools/os9dw:all runs in the full tier
#                                  (XRoar only: no RTL)
# Becker port, Pi UART (P1/P2)    system:becker dos-short d64-short coco-short
#                                  cart, board:becker all-short cocoall os9-short
#                                  (becker: lwtools + ToolShed, NitrOS-9 checkout)
# snapshots (snap1): the state     system:snapchain snap-short, board:synth;
#   chain, SNAP, SCTL/SDATA,       every chained module (mc6809i, sam6883,
#   tools/snap/                    pia6821, vdg6847, wd2797, cas_player,
#                                  dragon_core glue) adds system:snapchain
#                                  snap-short to its own row's gates
# The CoCo bitstream's synth/depth/lint: board:synth-coco depth-coco lint-coco.
# Next packages                  tools/next:test_install (host); plus smoke, as for
#   (tools/next: package.sh,       every branch.  The installer (tools/installer,
#   release.sh)                    INSTALL.NEX): make -C tools/installer test
export D32_REF=${D32_REF:-/home/claude/ref}
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/sim/gates
T=${1:-gates}
[ "${2:-}" = force ] && NOCACHE=1
C=$G/cache.txt
SC=${GATECACHE:-/home/claude/gatecache.txt}
U="sim/vdg:test sim/hdmi:all sim/pia:test sim/sam:test"
case $T in
smoke) A="sim/system:cmp sim/system:m2 sim/system:dbgbp sim/system:fmt-short sim/system:os9-short sim/system:media-short sim/system:turbo-short $U"
       B="sim/board:lint sim/board:lint-coco sim/board:synth sim/board:depth sim/board:fmt-short sim/system:coco-short" ;;
full)  A=$(for t in cmp m2 cart warm ghost cputest dbgbp dbgstep dbgedit dbgbrk dbgmut dbgwp dbghist tape tapefast dos media rec cue rate d64 coco fmt os9 turbo turbo-d1 os9fast mmu mmuoff os9l2 tmgtest fastfp; do printf 'sim/system:%s ' $t; done)
       B="$(for t in lint lint-coco all cocoall roms e2e rec tapefast ce-mutant xadc dbg dbgfb rstvid turbo turbo-d1 synth synth-coco depth depth-coco os9 fmt mmu fastfp; do printf 'sim/board:%s ' $t; done)$U tools/os9dw:all tools/fastfp:harness" ;;
gates|fw) [ -n "$GATES" ] || [ $T = fw ] || { sed -n '2,10p' "$0"; exit 2; }
       A=; B=; [ $T = fw ] && B=sim/board:helper
       for g in $GATES; do case $g in sim/system:*) A="$A $g" ;; *) B="$B $g" ;; esac; done ;;
*)     sed -n '2,10p' "$0"; exit 2 ;;
esac
S=$G/$T.txt
mkdir -p "$G"; touch "$S" "$C"; sed -i '/^DONE/d' "$S"
unset FMT MEDIA COS OS9S TAPES RECS CUES RATES D64S   # the scenario lists: the Makefiles' own
# fp: gate $d:$t's fingerprint (header; the environment as make sees it)
fp() { (cd "$R" || exit 1; L=$G/fp_$(basename "$d")_$t; : > $L.all
    git ls-files -co --exclude-standard -- "$d" | grep -Ev "^$d/(out|build|obj)" > $L.new
    while sort -u $L.new | comm -23 - $L.all > $L.todo; [ -s $L.todo ]; do
        sort -u $L.all $L.todo -o $L.all; : > $L.new
        while read -r f; do
            case $f in rtl/*|fw/*|tools/gates.sh) ;; *) grep -IohE '(rtl|fw|tools|sim/golden|roms)/[A-Za-z0-9_.+/-]*' "$f" ;; esac | sort -u | while read -r p; do
                while [ -n "$p" ] && [ ! -e "$p" ]; do case $p in */*) p=${p%/*} ;; *) p= ;; esac; done
                case ${p%/} in
                ''|tools|sim/golden) ;;
                tools/*) x=${p#tools/}; git ls-files -co --exclude-standard -- "tools/${x%%/*}" ;;
                roms*) if [ -d "$p" ]; then find -L roms -maxdepth 1 -type f; else echo "$p"; fi ;;
                *) if [ -d "$p" ]; then git ls-files -co --exclude-standard -- "${p%/}" | grep -v "^${p%/}/.*/"; else echo "$p"; fi ;;
                esac
            done
            grep -IohE '[A-Za-z0-9_][A-Za-z0-9_.-]*\.(v|sv|vh|vlt|h|c|cpp|S|py|sh|script|ys|xdc|ld|tcl)' "$f" | sort -u | while read -r n; do
                [ -f "${f%/*}/$n" ] && echo "${f%/*}/$n"; done
        done < $L.todo | grep -Ev "^sim/[^/]+/(out|build|obj)|^tools/gates.sh\$${NOFW:+|^fw/}" > $L.new
    done
    if [ -n "$NOFW" ]; then                  # the narrow key: no firmware, only the target's own scripts
        make -s -n -C "$d" "$t" 2> /dev/null | grep -oE '[A-Za-z0-9_.-]+\.script' | sort -u | while read -r x; do
            [ -f "$d/$x" ] && echo "$d/$x"; done > $L.new
        grep -Ev '^fw/|\.script$' $L.all | sort -u - $L.new -o $L.all; fi
    echo "$d $t J=1"; verilator --version; yosys -V 2> /dev/null; python3 --version; cc --version | head -1
    for n in $(grep -IohE '^[A-Z_][A-Z0-9_]* *\?=|\$\{[A-Z_][A-Z0-9_]*:?[-=]' $(cat $L.all) | tr -dc 'A-Z0-9_\n' | sort -u) D32_REF XROAR XMMU XDBG OS9D NITROS9DIR; do
        printenv $n > /dev/null && echo "env $n=$(printenv $n)"; done | sort -u
    xargs -d '\n' sha256sum < $L.all
    case $d in
    sim/system|sim/board|tools/os9dw) for x in "${XROAR:-$D32_REF/xroar-build/src/xroar}" "${XMMU:-}" "${XDBG:-}"; do [ -n "$x" ] && sha256sum "$x"; done ;;
    *) grep -q XROAR "$d/Makefile" && find "$D32_REF/xroar-1.12.1" -name '*.[ch]' -type f | sort | xargs -d '\n' sha256sum ;;
    esac
    case $t in tmgtest*) sha256sum "${TMGBIN:-$D32_REF/tmgtest/tmgtest_v1_3/tmgtest_v1_3.bin}" 2>&1 ;; esac
    grep -ql OS9D $(cat $L.all) && sha256sum "${OS9D:-$D32_REF/os9}"/*
    grep -ql OS9T $(cat $L.all) && find "${OS9T:-$D32_REF/os9-tandy}" -type f | sort | xargs -d '\n' sha256sum
    if grep -q '^tools/\(os9l2\|dw\)/' $L.all; then N=${NITROS9DIR:-$D32_REF/nitros9-src/nitros9}
        sha256sum "$D32_REF"/tools/bin/*; git -C "$N" rev-parse HEAD; git -C "$N" diff | sha256sum; fi
    rm -f $L.new $L.todo $L.all) 2>&1 | sha256sum | cut -c1-64; }
lane() { for g; do d=${g%%:*}; t=${g#*:}; l=$G/$(basename $d)_$t.log; s=$(date +%s)
    grep -q "^PASS $d $t " "$S" && continue
    f=$(case $d in sim/system|sim/board) ;; *) unset XROAR ;; esac; fp)
    n=; [ $d = sim/board ] && n=$(NOFW=1 fp)   # the narrow key (header)
    k="$t $f"; [ -n "$FWSCOPE" ] && [ -n "$n" ] && ! echo " $FWSCOPE " | grep -q " $t " && k="$t@nofw $n"
    if [ -z "$NOCACHE" ] && h=$(cat "$C" "$SC" 2> /dev/null | grep -m1 "^$d $k PASS "); then
        echo "PASS $d $t 0s (cached $(echo $h | cut -d" " -f7))" >> "$S"
        # a hit by the full key records the narrow key too (so older PASSes gain one)
        if [ -n "$n" ] && ! cat "$C" "$SC" | grep -q "^$d $t@nofw $n PASS "; then
            c="$d $t@nofw $n $(echo $h | cut -d" " -f4-)"; echo "$c" >> "$C"; (flock 9; echo "$c" >&9) 9>> "$SC"; fi
        continue; fi
    # a gate's own outputs only (coco-short runs in lane B in the smoke tier);
    # cleared before the run too, so a stale summary line is never read
    case $d:$t in sim/system:cmp) o=out ;; sim/system:cputest) o=out_cpu ;; sim/system:dbg*) o=out_dbg ;; sim/system:*) o=out_${t%-short} ;; *) o= ;; esac
    [ -n "$o" ] && rm -rf "$R/sim/system/$o"
    # the unit sims use XROAR as the XRoar source directory: not the binary
    if (cd "$R/$d" && case $d in sim/system|sim/board) ;; *) unset XROAR ;; esac && make J=1 "$t") > "$l" 2>&1
    then r=PASS; else r=FAIL; fi
    e=$(( $(date +%s) - s ))
    if [ $r = PASS ] && [ "$f" = "$(case $d in sim/system|sim/board) ;; *) unset XROAR ;; esac; fp)" ]; then
        c="PASS $e $(date +%F) $(git -C "$R" rev-parse --short HEAD)$(git -C "$R" diff --quiet HEAD || echo +)"
        c="$d $t $f $c${n:+
$d $t@nofw $n $c}"
        echo "$c" >> "$C"; (flock 9; echo "$c" >&9) 9>> "$SC"
    elif [ $r = PASS ]; then r="PASS (inputs changed during the run: not cached)"; fi
    echo "$r $d $t ${e}s" | sed 's/^\(PASS\) (\(.*\)) \(.*\)/\1 \3 (\2)/' >> "$S"
    [ -n "$o" ] && rm -rf "$R/sim/system/$o"
    [ $d = sim/board ] && find "$R/sim/board/out" \( -name 'bus*.txt' -o -name 'frames.bin' -o -name 'events.txt' -o -name '*.img' \) -print0 2>/dev/null | xargs -0 rm -f
    done; }
s0=$(date +%s)
if [ "${LANES:-2}" = 2 ]; then lane $A & a=$!; lane $B & b=$!; wait $a; wait $b
else lane $A; lane $B; fi
rm -rf "$R"/sim/*/build/obj "$R"/sim/*/build/*/obj
echo "DONE $T $(( $(date +%s) - s0 ))s wall; $(grep -c '^FAIL' "$S") FAIL; $(grep -c '(cached' "$S") cached; sim/ $(du -sh "$R/sim" | cut -f1)" >> "$S"
