# M5e agent progress (disk formatting) — branch m5e

Worktree /home/claude/m5e (from master 36958c2). Don't touch /home/claude/d32next.
Gates from here need `D32_REF=/home/claude/ref`.

## Plan
1. Study XRoar wd279x.c Write Track (+ Read Track), vdrive.c (IDAM tracking,
   write by ID field), vdisk.c (track -> image sectors, growth, VDK write-back).
2. rtl/wd2797.v: port Write Track bus-exact (DRQ/INTRQ, status, index); map the
   formatted track into the linear 18x256 image as XRoar's vdisk does.
   Deviations (odd sector sizes/interleave) -> docs/ISSUES.md.
3. Geometry growth: core grows ncyl/heads within the 736 KiB slot; helper sees
   new SIZE/geometry via mr_* (+ STAT bit); VDK header updated as XRoar writes it.
4. fw: "New blank disk" (name, 40/80 tracks, 1/2 sides, external card, mount);
   write-back of grown images.
5. Tests: sim/system `fmt` (DSKINIT ddos10/ddos12a, 40/80, SS/DS vs XRoar: bus
   trace + final image); sim/board new-disk -> DSKINIT -> write-back check.
6. Re-run all gates (see brief), LUT/depth delta, report.

## Status (DONE, 28 Oct)
- RTL: wd2797 write track, per-track layout shift table (lay, LUTRAM), image
  by ID field, zero fill, growth (split side 1 at hdr+368640), dragon_core
  STAT[15:12] + GEOM regs.  fw: slot zeroing, grown write-back (whole file as
  XRoar), New blank disk form.  Docs: ISSUES M5e, BOARD, MEDIA, ROADMAP.
- PASS: sim/system fmt (f10 f12v t12 s12 g10: bus + image identical), cmp m2
  cart warm ghost cputest tape dos media; sim/vdg; sim/hdmi; sim/board all
  (15) ce-mutant e2e(=dos=cas) fmt; synth; depth.
- yosys vs 36958c2: LUT 12692 -> 13867 (+1175) + 48 RAM64M, FF +378, CARRY4
  +82, BRAM same.  depth: worst sam.b15 78 (same), fdc ce paths 23.7 -> 31.

## How to test
- sim/system: `D32_REF=/home/claude/ref make fmt [FMT='f10 ...']` (~2.5 h).
- sim/board: `make fmt` (~3.3 h; run detached with setsid), plus the usual
  all / e2e / ce-mutant / synth / depth.
- XRoar DSKINIT done by: SS40 3300 fr, DS40 4500, SS80 6500, DS80 8500.

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- roms/ is a symlink to /home/claude/d32next/roms (ignored).
- RTL sim ~2.3 frames/s; bus.txt ~350 KB/frame (gate deletes them).
- delete out_*/*/frames.bin after gates; max 2 heavy sims; no broad pkill.
