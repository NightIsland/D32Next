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
- tools/snap/chain.py: completeness check + layout (1824 bits, 57 words),
  --mutant (a new flop must fail the check).
- tb --snap-save (repeatable) / --snap-load / --snap-drop / --snap-flip /
  --snap-vbmut; tools/snap/snapfile.h (.D32S chunks, CORE named fields);
  tools/snap/snaprt.sh; sim/system snap, snap-short, snapchain.
- Docs: dragon_core header (SCTL/SDATA), BOARD.md M11, snapshots.md
  (decisions + "Phase 1 as built"), gates.sh area row.
- First manual round trip (bas): bus/frames/events/RAM identical; mmu PASS.

## In progress
- Re-running sim/board helper + os9-short (PASSed, not cached: inputs
  changed during the first run: fw/d32mon.bin rebuild, Makefile revert).

## Next
- Report (do not merge).  Open: sim/board depth FAILs (alone too):
  yosys-abc abc9 "Mapping of GIA has failed" (box order; excerpt in
  sim/gates/depth_abc9.txt); main's depth run gives an abc9 assertion
  warning in the same mapping but completes.  depth-coco PASS.

## Commands
- final: `setsid nohup sh -c 'GATES="$G" sh tools/gates.sh; sh tools/gates.sh smoke' > sim/gates/final.log 2>&1 &`
  with G = system: snapchain snap-short dos-short d64-short os9fast fastdisk
  coco-short tape rec cue rate tapefast cmp tmgtest-short cputest m2 cart
  warm ghost dbgbp dbgstep dbgedit dbgbrk dbgmut dbgwp dbghist turbo-short
  turbo-d1-short mmu mmuoff-short os9l2-short; board: os9-short rec
  all-short tapefast cocoall ce-mutant mmu-short dbg dbgfb turbo synth depth
  synth-coco depth-coco lint-coco helper; vdg/pia/sam test.
- `python3 tools/snap/chain.py [--check|--mutant]`
- `cd sim/system && make snap-short` (or SNAPS='bas mut' NT=2 make snap)

## Gates passed (rebased on ddfc423, head 1078cbb + d32mon.bin)
Targeted (sim/gates/gates.txt, 6.9 h wall, 2 lanes): all PASS except
sim/board depth.  Smoke (37 min): all PASS except sim/board depth.
snap-short 2783 s, snapchain 43 s.

## Pitfalls
- yosys: a variable part-select write and the chain's concatenation in one
  block fail ("lookahead"): use a constant-index loop (vdg tail).
- The chain shifts only in ce clks and only after the media port is idle.
