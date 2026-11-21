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
- (start) baseline helper stack 3200 B (0xC80) on master 6fcbb43.

## In progress / next
- fw changes, tb --res/--cfgpath, scripts, installer, docs.

## Re-run
- (to fill)

## Gates passed
- (none yet)

## Pitfalls
- 2 cores: J=1/LANES=1, never two gate runs at once.
