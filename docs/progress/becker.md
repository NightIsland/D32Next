# P1/P2/P0 Becker port + Pi UART (agent becker)

## Resume after interruption
1. `cd /home/claude/becker && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing; never `git add -A`).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- (nothing yet)

## In progress / next
- P1 RTL: dragon_core becker input + bk_* stream port, FIFOs in one 2048x8 TDP RAM; wd2797 latch gate.
- sim/system tb DW server, NitrOS-9 D64 L1 + CoCo DW Becker build script, `becker` gate.
- P1 menu row + board plumbing; P2 UART; P0 script; docs; yosys; gates.

## Re-run
- (to fill)

## Gates passed
- (none yet)

## Pitfalls
- 2 cores shared: J=1, one heavy sim at a time. Gate runs rewrite fw/d32mon.bin, fw/helper_fw.hex:
  commit them only when the fw code changed.
