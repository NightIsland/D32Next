# fd1x: Fast disk at 1x (ROADMAP "Fast disk at 1x", user 16 Nov)

## Resume after interruption
1. `cd /home/claude/fd1x && rm -rf sim/*/build`
2. Check sim/gates/*.txt (summaries), sim/system/out_fastdisk/summary.txt and
   `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.  Never work in /home/claude/d32next.

## Done
- RTL: dragon_core.v `.fast(fast_media)` (was `&& turbo != 0`); comments in
  dragon_core/helper/wd2797/menu.c/tb.cpp.
- tools/turbo/run.sh: fdos also checks 1x --fastdisk (screen+disk = plain 1x,
  window >= FMIN shorter: 2.64x); new frsdos (CoCo RS-DOS, 1x plain vs fast).
  Makefile fastdisk = fdos frsdos (+cocous deps); TURBOS += frsdos.
- Docs: GUIDE 11, RELEASE-NOTES, ROADMAP M10.3 line; gates.sh area table.

## In progress
- (none) DONE 17 Nov: rebased on 04ebc17, all gates green; not merged.

## Re-run commands
- `GATES='sim/system:fastdisk sim/system:dos-short sim/system:d64-short
  sim/system:coco-short sim/system:turbo-short sim/system:os9fast
  sim/board:os9-short' sh tools/gates.sh` (sim/gates/gates.txt)
- `sh tools/gates.sh smoke` (sim/gates/smoke.txt)
- long: `setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &`

## Gates passed
- 17 Nov (3449590, rebased on 04ebc17): fastdisk dos-short d64-short
  coco-short turbo-short os9fast, board os9-short: all PASS. Smoke: 17 PASS
  (6 cached), 0 FAIL. Clean NOCACHE fastdisk re-run: PASS (fdos 2.64x/3.14x, frsdos 1.73x).
- make fastdisk: fdos PASS (1x fast 2.64, 16x fast 3.14); frsdos 1.73x
  (FAIL at FMIN 2 -> own RMIN 1.5; LOADM alone 1.17x, CPU-bound)

## Pitfalls
- gates.sh does not clear sim/system/out_<t> before a run: stale summary PASS
  lines are skipped. Remove manual-run out dirs first.
- Gate runs rewrite fw/d32mon.bin + fw/helper_fw.hex (BUILD_ID): git checkout them.
- RS-DOS DSKI$ needs CLEAR1000 (?OS with CLEAR300).
- Never two gates.sh runs in one worktree. Kill only own PIDs.
