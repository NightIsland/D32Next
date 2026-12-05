# snap1: snapshots phase 1 (RTL chain, SNAP stop, chain.py, tb, snaprt gate)

## Resume after interruption
1. `cd /home/claude/snap1 && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt` (gate results) and `git log --oneline -5`.
3. Restart the runs listed under "in progress" (commands below); keep a
   run_in_background waiter on every run > 20 min.

## Brief (5 Dec)
Phase 1 of docs/investigations/snapshots.md.  User decisions 5 Dec: media by
name + size + CRC-32 (never embedded), tape position restored, recorder
appends; XRoar conversion later (phase 4); snapshots in every build.
d64fast (cas_fast.v, dragon_core tapefast, fw/media.c) merges soon: rebase.

## Done
- RTL chain: mc6809i (all flops), sam6883, pia6821 (both sides), vdg6847
  (tail flattened to 136 bits), wd2797 (ce side; quiet/idle outputs),
  cas_player (incl. CUE engine + prefetched unit), dragon_core glue (MMU
  regs, cart timer, fs_seen_low, sound, ACIA, dbus, TICK, pad).  cas_fast:
  all skipped (fast tape not exact; snap_ok needs !tf_hold).
- Controller: SCTL 0x0C4 / SDATA 0x0C5, SNAP stop reason 9, snap_ok.
- tools/snap/chain.py: completeness check + layout (1824 bits, 57 words).

## In progress
- tb --snap-save / --snap-load, snaprt gate + mutants.

## Next
- area table in tools/gates.sh, docs (BOARD.md map, snapshots.md
  decisions), synth gate, rebase on d64fast, final gates.

## Commands
- `python3 tools/snap/chain.py [--check]`

## Gates passed
(none yet)

## Pitfalls
- yosys: a variable part-select write and the chain's concatenation in one
  block fail ("lookahead"): use a constant-index loop (vdg tail).
- The chain shifts only in ce clks and only after the media port is idle.
