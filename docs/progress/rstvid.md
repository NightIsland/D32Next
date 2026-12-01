# rstvid - HDMI/VGA keeps its lock across a Dragon warm reset (ROADMAP item 7)

## Resume after interruption
1. `cd /home/claude/rstmon && rm -rf sim/*/build` (branch rstmon, worktree /home/claude/rstmon).
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. `roms` must resolve (symlink to /home/claude/d32next/roms; never commit ROMs).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- Root cause (measured): a warm reset re-phases the VDG (scanline 0, line restarts at R),
  the board's write side follows the core's stream, frame start lands off the output's
  grid -> ks3_board relocks (one frame of ~1470 lines).

- tb strict check (write-side frame period), `resets` script command, sim/board rstvid
  (rstvid.script Dragon + monitor; rstbas.script CoCo NTSC + Dragon FB).
- RED on 94afb4c RTL (out/rstred): write-side frames 405312/261744 ticks, genlock lost,
  1463/1328-line output frames, all 3 routes. Note: the 1st new-phase frame is 287 lines.
- Fix: ks3_board rs[1:0]/rs_t + hold of the core's 2nd new-phase frame start (dragon_core
  `warm` output). GREEN: Dragon 382/384 frames checked, 0 relocks; CoCo 314/316, 0 relocks.
- Docs: ROADMAP 7, GUIDE (entry removed), RELEASE-NOTES "Changes since 1.0", gates.sh row.

## In progress / next
- Gates: sim/gates/rstvid_run.sh (targeted, then smoke), log sim/gates/rstvid_run.log.
- Then: report (no merge).

## Re-run
- `cd sim/board && make rstvid` (Dragon + monitor, CoCo, FB; ~30 min)
- `setsid nohup sh sim/gates/rstvid_run.sh > sim/gates/rstvid_run.log 2>&1 &` (restart-safe;
  sim/gates/ is git-ignored: recreate the script from this note if lost)

## Gates passed
- board:rstvid PASS (3505 s, 1 Dec). 1st try: FB part "unexpected repeat/drop" -> --want any (776b27a).
- Targeted 1 Dec, 0 FAIL: board rstvid all-short ce-mutant fb dbg dbgfb cocoall turbo. Smoke running.

## Pitfalls
- Never two gate runs in one directory; kill only own PIDs.
