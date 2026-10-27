# M5c agent progress (media manager, menu, write-back) — branch master

Spec: docs/MEDIA.md (M5c). Main checkout /home/claude/d32next (master); m5b merged from worktree /home/claude/m5b.
Updated 2026-10-27.

## Plan
1. Merge m5b (keep helper/OSD + core media ports); arbiter serves med_* always; pause video path. Gates.
2. Helper -> core mr_* bridge, pause, run-time cart load; drop firmware-userfile media path.
3. Firmware media manager + menu (drives 1-4, tape, cart), write-back, d32next.cfg.
4. End-to-end sim/board (menu mount, DIR/LOAD/RUN/SAVE, write-back, mtools/fsck, tape, cart, remount).
5. Docs, core.cfg, package.sh; resources/depth.

## Status (27 Oct, 23:30): M5c DONE
- Merge 02dc2d8; merge gates all PASS (board list, sim/system 9, vdg, hdmi).
- M5c tree: sim/board helper video scan nocfg keys buttons sound media fb fbfast fbslow
  standalone sados diag tape dac ce-mutant synth depth PASS; e2e PASS (write-back idle/eject/
  reboot, tape, cart, restart remount; card image == XRoar's; 14920 WD2797 accesses == XRoar's;
  d32next.cfg; fsck clean).  Synth ~12.7k LUT, 36 RAMB36 + 6 RAMB18; depth core unchanged
  (sam.b15 79.75), helper 11.0 levels.  HELPER_KB 48 (fw 21.0K text + 17.1K bss).

## How to test
- sim/system: cmp m2 cart warm ghost cputest tape dos media; sim/vdg test; sim/hdmi
- sim/board: make CORE_REV=HEAD all dos cas ce-mutant synth depth

## Pitfalls
- CORE_REV=HEAD uses the committed core: commit first (or omit CORE_REV).
- frames.bin is big: delete after gates (scratchpad gate scripts do).
- e2e is slow (~1 h): never pkill by a pattern that matches other runs.
- tb `screen`/`ram` searches must stay throttled (was ~10x slowdown).
