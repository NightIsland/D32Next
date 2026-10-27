# M5c agent progress (media manager, menu, write-back) — branch master

Spec: docs/MEDIA.md (M5c). Main checkout /home/claude/d32next (master); m5b merged from worktree /home/claude/m5b.
Updated 2026-10-27.

## Plan
1. Merge m5b (keep helper/OSD + core media ports); arbiter serves med_* always; pause video path. Gates.
2. Helper -> core mr_* bridge, pause, run-time cart load; drop firmware-userfile media path.
3. Firmware media manager + menu (drives 1-4, tape, cart), write-back, d32next.cfg.
4. End-to-end sim/board (menu mount, DIR/LOAD/RUN/SAVE, write-back, mtools/fsck, tape, cart, remount).
5. Docs, core.cfg, package.sh; resources/depth.

## Status (27 Oct, 22:30)
- 1 DONE: merge 02dc2d8; all merge gates PASS (board list, sim/system 9 incl. media, vdg, hdmi).
- 2+3 DONE (commits 7a45ab7..): helper mr_* bridge, CART/REBOOT, fw media.c + menu, HELPER_KB 48.
- sim/board on M5c tree (CORE_REV=HEAD): helper video scan nocfg keys buttons sound media fb
  fbfast fbslow standalone sados diag tape dac ce-mutant synth depth PASS.  Synth ~12.7k LUT,
  36 RAMB36 + 6 RAMB18; depth: core unchanged (sam.b15 79.75), helper 11.0.
- 4: e2e run 4 (all stages reached before; final clean run in progress): idle/eject/reboot
  write-back, tape, cart, restart; host: NEW/NEW2/NEW3 listed, image == XRoar's, 14920 WD2797
  accesses == XRoar's, d32next.cfg, fsck clean.
- 5: docs mostly done; MEDIA.md M5c status line after the final e2e.

## How to test
- sim/system: cmp m2 cart warm ghost cputest tape dos media; sim/vdg test; sim/hdmi
- sim/board: make CORE_REV=HEAD all dos cas ce-mutant synth depth

## Pitfalls
- CORE_REV=HEAD uses the committed core: commit first (or omit CORE_REV).
- frames.bin is big: delete after gates (scratchpad gate scripts do).
- e2e is slow (~1 h): never pkill by a pattern that matches other runs.
- tb `screen`/`ram` searches must stay throttled (was ~10x slowdown).
