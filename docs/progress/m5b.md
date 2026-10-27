# M5b agent progress (core side of the media service, docs/MEDIA.md)

Worktree /home/claude/m5b, branch m5b (from master 3c87175).  The main tree
(/home/claude/d32next, branch m5a) belongs to the M5a agent.

## Plan
1. dragon_core: register port (descriptors, status, dirty bitmap), media
   arbiter (FDC + tape, full 22-bit SRAM byte address), pause.
2. wd2797: drives 0-3 (per-drive cylinder, geometry, write protect), 80T/DS.
3. cas_player: tape base/size (22 bits), insert/eject rewinds.
4. tb (sim/system): unified SRAM media model, --disk1..3, --wp, --pause.
5. xroar-ref run.sh --disk1..3; mkdisk.py 80T/DS.
6. Gates + new tests (two drives, 720K, write protect, disk+tape, pause).

## Status
- c24aff0 + next: RTL done (dragon_core med_*/mr_*/pause, wd2797 4 drives,
  cas_player base/size), tb SRAM model, board tie-off, ce_excl, make media,
  mkdisk --test-ds/--empty/--wp (80T DS layout = XRoar DSKINIT 2,2,80).
- PASS: sim/system cmp, cmp + 40 pauses, dos (ddos10 a/d/v), media wp.
- Running: make media (two*, ds*, wpv, dt, dtp).  Todo: dos ddos12a, m2
  cart warm ghost cputest tape, sim/vdg, sim/board all/synth/depth.

## How to test
- see sim/system Makefile (targets added at the end).

## Pitfalls
- frames.bin is big: delete out_*/*/frames.bin after each gate; df -h /.
