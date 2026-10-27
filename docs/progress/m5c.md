# M5c agent progress (media manager, menu, write-back) — branch master

Spec: docs/MEDIA.md (M5c). Main checkout /home/claude/d32next (master); m5b merged from worktree /home/claude/m5b.
Updated 2026-10-27.

## Plan
1. Merge m5b (keep helper/OSD + core media ports); arbiter serves med_* always; pause video path. Gates.
2. Helper -> core mr_* bridge, pause, run-time cart load; drop firmware-userfile media path.
3. Firmware media manager + menu (drives 1-4, tape, cart), write-back, d32next.cfg.
4. End-to-end sim/board (menu mount, DIR/LOAD/RUN/SAVE, write-back, mtools/fsck, tape, cart, remount).
5. Docs, core.cfg, package.sh; resources/depth.

## Status (after container restart, 27 Oct evening)
- 1 DONE: merge 02dc2d8.  Board gates on the merge state all PASS (helper video scan nocfg keys
  buttons sound media fb fbfast fbslow standalone sados diag tape dac dos cas ce-mutant synth depth);
  sim/system cmp m2 cart warm ghost cputest tape dos PASS, vdg, hdmi PASS; system media to rerun
  (needs D32_REF=/home/claude/ref when run outside the main checkout).
- 2+3 committed WIP (7a45ab7, 6b57396): helper mr_* bridge, CART/REBOOT, fw media.c + menu.
- Pause genlock loss FIXED (pause only after a core frame start since the last cold reset).
- 4: e2e: mount + DIR ok; LOAD lost keys while DIR still printing -> script waits for
  "FREE BYTES".  Rerunning e2e (~1 h, 2 cores).  Then: all/helper on M5c tree, synth, depth.

## How to test
- sim/system: cmp m2 cart warm ghost cputest tape dos media; sim/vdg test; sim/hdmi
- sim/board: make CORE_REV=HEAD all dos cas ce-mutant synth depth

## Pitfalls
- CORE_REV=HEAD uses the committed core: commit first (or omit CORE_REV).
- frames.bin is big: delete after gates (scratchpad gate scripts do).
- e2e is slow (~1 h): never pkill by a pattern that matches other runs.
- tb `screen`/`ram` searches must stay throttled (was ~10x slowdown).
