# hwfix - KS3 first-hardware fixes (branch hwfix, worktree /home/claude/hwfix)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/*.txt (summary files) and `git log --oneline -5`.
3. Restart the runs listed under "Re-run" that are not PASS yet.
4. roms/ and tools/next/splash are untracked symlinks into /home/claude/d32next
   (never commit them; `git add` named files only).

## Done
- 1. Bitstream header: tools/next/package.sh cores() writes core.bit/core3.bit
  with the short header (a = d32_DIR;UserID=0XFFFFFFFF, Vivado b/c/d, payload
  unchanged) and checks every core in OUTDIR. Verified: release.sh on
  /home/claude/rc1-bits -> all 8 files byte-identical to /home/claude/ref/hf2.

## In progress / next
- 2. Home volume: fw mounts both cards, home = first with machines/<dragon|coco>/.
  Board sim case: core folder only on CS1.
- 3. Power: tools/vivado/build.tcl report_power; tools/vivado/power.tcl.
- 4. GUIDE (install: reinstall into the slot; boot card), RELEASE-NOTES,
  ISSUES 2026-11-20 "KS3 first hardware".
- Rebase on master, clear sim/gates/*.txt, final gates + smoke.

## Re-run
- package: `sh tools/next/release.sh test /home/claude/rc1-bits <scratch>/pkg`
  then cmp machines/X/core*.bit with /home/claude/ref/hf2/X.bit
- gates: (filled in when chosen)

## Gates passed
- (none yet)

## Pitfalls
- 2 cores shared with /home/claude/becker: J=1, one heavy sim at a time.
