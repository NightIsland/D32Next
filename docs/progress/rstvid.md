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

## In progress / next
- tb strict check (write-side frame period), sim/board target rstvid (rstvid.script: red
  button, F4, reset in the monitor + F9; BASIC answers after each), red on old RTL.
- Fix in ks3_board: rs (write side free-runs from R) + c_pause hold of the core's first
  new-phase frame start until the write side ends its frame.

## Re-run
- `cd sim/board && make rstvid` (Dragon) ; CoCo part inside the same target.

## Gates passed
(none yet)

## Pitfalls
- Never two gate runs in one directory; kill only own PIDs.
