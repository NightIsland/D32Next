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
- 27 Oct: started; reading XRoar sources.

## How to test
- (to be filled)

## Pitfalls
- delete out_*/*/frames.bin after gates; max 2 heavy sims; no broad pkill.
