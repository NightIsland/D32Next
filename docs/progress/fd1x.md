# fd1x: Fast disk at 1x (ROADMAP "Fast disk at 1x", user 16 Nov)

## Resume after interruption
1. `cd /home/claude/fd1x && rm -rf sim/*/build`
2. Check sim/gates/*.txt (summaries), sim/system/out_fastdisk/summary.txt and
   `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.  Never work in /home/claude/d32next.

## Done
- (none yet)

## In progress
- RTL: dragon_core.v `.fast(fast_media && turbo != 0)` -> `.fast(fast_media)`.

## Next
- tools/turbo/run.sh fdos: 1x --fastdisk = plain 1x's screen and disk, faster
  (FMIN); new scenario frsdos (CoCo RS-DOS DIR + LOADM 33 sectors, 1x plain vs
  fast); Makefile fastdisk = fdos frsdos; gates.sh area table.
- Docs: GUIDE 11, RELEASE-NOTES, ROADMAP, comments (helper.v, wd2797.v).
- Rebase on master, then targeted gates + smoke.

## Re-run commands
- `GATES='sim/system:fastdisk sim/system:dos-short sim/system:d64-short
  sim/system:coco-short sim/system:turbo-short sim/system:os9fast
  sim/board:os9-short' sh tools/gates.sh` (sim/gates/gates.txt)
- `sh tools/gates.sh smoke` (sim/gates/smoke.txt)
- long: `setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &`

## Gates passed
- (none yet)

## Pitfalls
- Never two gates.sh runs in one worktree. Kill only own PIDs.
