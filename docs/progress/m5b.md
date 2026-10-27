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

## Status (DONE, 27 Oct)
- RTL: dragon_core med_*/mr_*/pause + arbiter + dirty bitmap, wd2797 drives
  0-3/80T DS/write protect, cas_player base/size.  Board: tie-off in
  ks3_board (present after loading), ce_excl (mp_*, med_*, mr_*, fdc/h_*).
- PASS on final RTL: sim/system cmp (+40 pauses), m2, cart, warm, ghost,
  cputest, tape x6, dos (ddos10 a/d/v, ddos12a a/d), media x8 (two x2,
  ds x2, wp, wpv, dt, dtp); sim/vdg test; sim/board CORE_REV=HEAD all (15),
  dos, cas, ce-mutant, synth (~11.1k LUT, +1 RAMB18), depth (sam.b15 79.75,
  new paths <= ~19).
- Open: see docs/ISSUES.md M5b section.

## How to test
- sim/system: make media [MEDIA='two ds... wp wpv dt dtp'] (~35 min, 2 cores);
  tb options --disk0..3, --diskN-out, --wp N, --pause N[,SEED], --base0.

## Pitfalls
- frames.bin is big: delete out_*/*/frames.bin after each gate; df -h /.
