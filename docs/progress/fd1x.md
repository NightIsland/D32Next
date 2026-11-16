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
- frsdos: LOADM is CPU-bound (window only 1.17x), so the window is now a
  DSKI$ loop over tracks 0-1 after LOADM+DIR; re-running make fastdisk.

## Next
- ROADMAP "Fast disk at 1x" entry: mark done (date, commit).
- Rebase on master, then targeted gates + smoke.

## Re-run commands
- `GATES='sim/system:fastdisk sim/system:dos-short sim/system:d64-short
  sim/system:coco-short sim/system:turbo-short sim/system:os9fast
  sim/board:os9-short' sh tools/gates.sh` (sim/gates/gates.txt)
- `sh tools/gates.sh smoke` (sim/gates/smoke.txt)
- long: `setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &`

## Gates passed
- make fastdisk: fdos PASS (1x fast 2.64, 16x fast 3.14)

## Pitfalls
- Never two gates.sh runs in one worktree. Kill only own PIDs.
