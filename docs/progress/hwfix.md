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

- 2. fw done (main.c home detection, menu labels C:/D:, media.c rom_dir/cfg path,
  other card for start/new files); scripts relabelled; new sim/board romhome
  (+ romhome.script, romhome2.script). fw/d32mon.bin + helper_fw.hex rebuilt.
- 3. build.tcl check_timing + report_power; tools/vivado/power.tcl; BOARD.md
  "Power estimate".
- 4. GUIDE, MEDIA, BOARD, RELEASE-NOTES, ISSUES 2026-11-20 written.
- Rebased onto master de16022 (splash PNGs now tracked; symlink removed).

- romhome PASS (both runs), helper PASS (menu.script line 89 fixed).
- Rebased on master de16022 (unchanged since).

## In progress / next
- Final gates running (setsid chain, pid in sim/gates/hwfix.pid; logs
  sim/gates/hwfix-gates.log, hwfix-smoke.log, ends with ALLDONE).
  If interrupted: restart the same chain (summary files keep PASS lines).

## Re-run
- package: `sh tools/next/release.sh test /home/claude/rc1-bits <scratch>/pkg`
  then cmp machines/X/core*.bit with /home/claude/ref/hf2/X.bit
- gates: GATES='sim/board:all-short sim/board:cocoall sim/board:roms sim/board:os9-short sim/board:rec sim/board:e2e' LANES=1 sh tools/gates.sh
  then: LANES=1 sh tools/gates.sh smoke   (roms includes romhome)

## Gates passed
- (none yet)

## Pitfalls
- .claude/ is untracked here: never add it.
- 2 cores shared with /home/claude/becker: J=1, one heavy sim at a time.
