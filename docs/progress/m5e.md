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
- RTL done (99e3696): wd2797 write track, per-track layout shift table (lay),
  image by ID field, zero fill, growth (split side 1 at hdr+368640), GEOM/STAT
  in dragon_core.  tb: grown disk-out as XRoar's vdisk_save.  First 600 frames
  of DSKINIT bus-identical.  `make fmt` added (5 scenarios), first run going.
- fw done (bdf5474): slot zeroing, grown write-back (full rewrite as XRoar),
  New blank disk form; sim/board `make fmt` + fmt.script; docs (ISSUES M5e).
- fmt gate run 1: s12 PASS, g10 PASS (bus + image identical); t12/f10/f12v running.
- Next: sim/board fmt (~3 h), then all regression gates, synth/depth, report.

## How to test
- sim/system: `D32_REF=/home/claude/ref make fmt [FMT='f10 ...']` (~1.5-2 h).
- XRoar DSKINIT done by: SS40 3300 fr, DS40 4500, SS80 6500, DS80 8500.

## Pitfalls
- roms/ is a symlink to /home/claude/d32next/roms (ignored).
- RTL sim ~2.3 frames/s; bus.txt ~350 KB/frame (gate deletes them).
- delete out_*/*/frames.bin after gates; max 2 heavy sims; no broad pkill.
