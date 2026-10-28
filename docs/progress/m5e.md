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

## Status
- RTL done (b18af3e): wd2797 write track, per-track layout shift table (lay),
  image by ID field, zero fill, growth (split side 1 at hdr+368640), GEOM/STAT
  in dragon_core.  tb: grown disk-out as XRoar's vdisk_save.  First 600 frames
  of DSKINIT bus-identical.  `make fmt` added (5 scenarios), first run going.
- fw done (bc74b2d): slot zeroing, grown write-back (full rewrite as XRoar),
  New blank disk form; sim/board `make fmt` + fmt.script; docs (ISSUES M5e).
- sim/system fmt: all 5 PASS (bus + image identical): f10 58.7M cycles, f12v
  58.7M, t12 80.0M (40x2 split, JVC hdr), s12 115.6M (80x1), g10 151.2M (80x2 VDK).
- sim/system cmp m2 cart warm ghost cputest tape, sim/vdg, sim/hdmi: PASS.
- yosys (vs 36958c2): LUT 12692 -> 13867 (+1175) + 48 RAM64M (lay), FF +378,
  CARRY4 +82, BRAM same.  depth: sam.b15 78 (worst, unchanged), fdc ce paths
  23.7 -> 31.
- sim/board all (15) + ce-mutant + e2e: PASS.
- sim/board fmt run 1: DSKINIT1,2 OK on the board, grown write-back seen
  (also once mid-format, idle during verify), but fmt.script lacked `end`
  (fixed: sleep 6000 + end).  Rerun started 07:30 (~3.3 h), media running.
- sim/system media (8): PASS.
- Next: dos (2 cores) after the board run; report.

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
