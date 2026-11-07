# fmtfix - sim/board fmt regression (DSKINIT ?LD ERROR), worktree /home/claude/fmtfix

## Resume after interruption
1. `cd /home/claude/fmtfix && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. Read "In progress" below; restart the runs listed there (setsid nohup, keep a
   run_in_background waiter on each until DONE).

## Findings
- XRoar FDC trace (895329 accesses) vs board (m10 log): equal up to 693740; the
  board's read sector 8a (track 20, side 1, sector 3, DSKINIT verify) has 377
  DR reads instead of 256: the verify loop (SYNC at $C334, released by any
  interrupt line) never gets the end-of-command NMI, then DOS times out.
- gates-short tip 565ceca (dd7a318 + gates-short, no M11) PASSED board fmt;
  master 094ea18 failed (m10 note): suspect M11 (aa213b5) or its merges.

## In progress
- run 1: master build, fmt flow with +fdctrace and --bus, stopped ~3300 frames
  (sim/board/out_r1/).

## Next
- find the cause from run 1; fix; gates.

## Re-run commands
- run 1: see sim/board/r1.sh (worktree-local, not committed)

## Gates passed
(none yet)

## Pitfalls
- 2 cores shared with the m9 gates agent: one heavy sim at a time.
