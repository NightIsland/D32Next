# tapefast - fast tape loading (XRoar -tape-fast) (agent tapefast)

## Resume after interruption
1. `cd /home/claude/tapefast && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines kept) and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- Design note docs/investigations/tape-fast.md (XRoar mechanism, design, tests).

## In progress / next
- RTL: cas_player hold + fast-forward port; rtl/cas_fast.v (trap, substituted
  code, engine); dragon_core regs 0x020-0x023.
- XRoar patch 0011 (XREF_TAPEFAST log, XREF_RAMEND), run.sh --tape-fast.
- tb --tape-fast, sim/system make tapefast, gates.sh table.
- fw: fasttape= setting, menu row, CRC/short-leader -> registers.
- Docs: GUIDE 8, RELEASE-NOTES, ROADMAP.

## Re-run
- (none yet)

## Gates passed
- (none yet)

## Pitfalls
- D64 64K BASIC has the tape routines $FB lower: traps only in map type 0, ROM 0.
- Each debug stop costs a video frame on the board: never stop the machine per trap.
