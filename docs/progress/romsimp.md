# romsimp - fixed home card, preloaded settings, no ROM defaults (21 Nov)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/*.txt (summary files) and `git log --oneline -5`.
3. Restart the runs under "Re-run" that are not PASS yet (gates.sh skips PASS).
4. `.claude/` and `roms` stay untracked: `git add` named files only.

## Findings (boot loader)
- Boot ROM (zxnext bootrom, 2 builds: MiSTer port rtl/rom/bootrom.vhd,
  ZEsarUX tbblue_loader.rom; source fbelavenuto/TBBlue diskio.c) writes only
  0xFE/0xFF to port 0xE7 = logical SD0, no fallback.  TBBLUE.FW (2020 source
  in the 2.06H distro image) the same.  zxnext 3.02.03: NR 0x0A bit 5 swaps
  sd0/sd1 (issue 5); its source (GitLab) refused (robots / proxy 403).
  KS3 hardware: boot card on CS1.  => home = CS1, fixed (fw/board_cfg.h).
- core.cfg resource=: loaded from /machines/<dir>/ only (no "..": _FS_RPATH 0);
  a missing resource file hangs the firmware ("ERROR", for(;;)).
- Config block +32: "/MACHINES/<dir>/" (trailing slash).  Pages 16-31 are
  not kept over a core reboot (HSWAPEN): page 15 is the right choice.

## Design
- FatFs vol 0 = CS1 = C: (boot card), vol 1 = CS0 = D:.  D: is mounted only
  when the menu opens (or a saved D: path is opened).
- Settings text: page 15 (resource) when the config path is the family
  folder machines/<dragon|coco>/; else (fb builds) read from that folder on C:.
  Copied to SLOT_ENTS at boot, page 15 zeroed as copied.
- ROM names blank by default; bare = family folder, "/X/Y" = C:, "1:/X" = D:.

## Done
- baseline helper stack 3200 B (0xC80) on master 6fcbb43; now 3524 (0xDC4).
- fw (board_cfg, main, media, menu, blockdev), tb --res/--cfgpath, mkcards
  writes d32next.cfg, Makefile (sd swap, --res, rom targets), scripts.
- core.cfg x2, package.sh (cfgs()), release.sh check, install.txt
  (read+rewrite cfg: no "a>" in 2.06H), test_install.sh PASS.
- ZEsarUX: install kept an existing d32next.cfg (Enter = keep), ROMs set
  appended (dragon + coco), fb folder without cfg/resource. Harness: my
  scratchpad mkpkg.sh / prep.sh (package in scratchpad/pkg).
- docs: GUIDE, BOARD, MEDIA, RELEASE-NOTES, ISSUES 2026-11-21.
- direct sims PASS: romnone, romfw, romsd (sd0 0 reads), rom12a, romhome (both runs).
- romsel/romcoco expected the default names: first file is now its 8.3 name
  (D32.ROM, BAS13.ROM) - scripts/Makefile fixed; rom64 cfg lacked d64 names.
- coordinator: ship only core3.bit (done: package/docs/test_install).

## In progress / next
- gates running: `setsid nohup sh sim/gates/run_romsimp.sh` (pid in
  sim/gates/run.pgid (kill -- -PGID); gates.log then smoke.log; sim/gates/romsimp.done at the end).
  Restart: rm -rf sim/*/build, rerun the script (PASS lines are skipped).

## Re-run
- `cd sim/board && make romfw romsd rom12a romnone rom64 romsel romcoco romhome`
- gates: GATES='sim/board:all-short sim/board:cocoall sim/board:roms sim/board:os9-short sim/board:becker sim/board:ce-mutant sim/board:mmu-short sim/board:dbg' LANES=1 sh tools/gates.sh
  + `TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas sh tools/next/test_install.sh`
  + `LANES=1 sh tools/gates.sh smoke`

## Gates passed
- (none yet)

## Pitfalls
- 2 cores: J=1/LANES=1, never two gate runs at once.
- Two gate runs once raced in this dir (kill used $! = subshell, not the
  pgid): kill with `kill -- -$(cat sim/gates/run.pgid)`; check `ps` first.
- 22 Nov: rebased on master f36e4cf (xadcfix: tb.cpp conflict resolved,
  xadc target moved to the new card layout); ROM page header "C:/...";
  only core3.bit shipped. Final gates (+ board:xadc) and smoke restarted.
- 22 Nov: e2e failed at the power cycle (page 15 not reloaded): tb --res ->
  --fwcfg (reads the card's d32next.cfg at power-on and each restart).
  All board gates restarted from scratch (e2e, rec first), then smoke.
