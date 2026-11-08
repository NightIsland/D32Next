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
- CAUSE (harness, not RTL): private XRoar (sim/board/out/xk: XREF_KEYTICK tick
  keys, XREF_ROT_SHIFT rotation phase) replaying the board's key ticks and its
  disk insertion phase (shift 1384792) gives the board's bus trace exactly and
  the same failing 693862-access FDC trace: DragonDOS 1.0 DSKINIT1,2 itself
  fails at that phase (shift 1384784 passes, 1384776 fails differently).  The
  phase = machine tick of the menu pause (insert) and of the typing, which
  moved with M11's firmware timing (mon_load card access before "ready").
- gates-short tip 565ceca (dd7a318 + gates-short, no M11) PASSED board fmt;
  master 094ea18 failed (m10 note): suspect M11 (aa213b5) or its merges.

## Done
- tb script `tick <n>` (machine ticks since cold reset; FAIL if already past).
- fmt.script: F11 at tick 8611572 (pause/insert at 8617728 = 3 rev, IDX seen
  at 11490304), keys pinned to XRoar's --keys windows.  Probe (out/pc, 420
  frames): board bus trace == XRoar default bus trace over all 62.6M ticks
  XRoar dumped (220 frames, into DSKINIT).

## In progress (started 8 Nov ~23:48 / 23:50, both setsid nohup)
- `GATES='sim/board:fmt'` -> sim/gates/gates.txt (log sim/gates/fmt.log,
  sim/gates/board_fmt.log); ~3-4 h under load.
- smoke -> sim/gates/smoke.txt (log sim/gates/smoke.log); remaining at 02:00:
  system os9-short media-short turbo-short, units (vdg hdmi pia sam).
- Both are DONE when the summary file has a `DONE` line (not the .log).
- If a run died: re-run its command below (restart-safe: PASS lines skip).

## Re-run commands
- `cd /home/claude/fmtfix && GATES='sim/board:fmt' setsid nohup sh tools/gates.sh > sim/gates/fmt.log 2>&1 &`
- `cd /home/claude/fmtfix && setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &`
  (start smoke once sim/board/build/dos/Vks3_board exists, so the two don't build it at once)
- waiter: `until grep -q '^DONE' sim/gates/gates.txt && grep -q '^DONE' sim/gates/smoke.txt; do sleep 60; done`

## Next
- both DONE with 0 FAIL: final report (cause, M11 aa213b5 timing, fix a1cbaf4, gate table); don't merge.

## Gates passed
- smoke so far: board lint lint-coco synth depth fmt-short, system cmp m2 dbgbp
  fmt-short coco-short PASS (running)

## Pitfalls
- 2 cores shared with the m9 gates agent: one heavy sim at a time.
- private XRoar for phase replays: sim/board/out/xk (XREF_KEYTICK, XREF_ROT_SHIFT); not committed.
