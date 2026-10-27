# M5c agent progress (media manager, menu, write-back) — branch master

Spec: docs/MEDIA.md (M5c). Main checkout /home/claude/d32next (master); m5b merged from worktree /home/claude/m5b.
Updated 2026-10-27.

## Plan
1. Merge m5b (keep helper/OSD + core media ports); arbiter serves med_* always; pause video path. Gates.
2. Helper -> core mr_* bridge, pause, run-time cart load; drop firmware-userfile media path.
3. Firmware media manager + menu (drives 1-4, tape, cart), write-back, d32next.cfg.
4. End-to-end sim/board (menu mount, DIR/LOAD/RUN/SAVE, write-back, mtools/fsck, tape, cart, remount).
5. Docs, core.cfg, package.sh; resources/depth.

## Status
- 1: merge resolved (ks3_board core instance); arbiter media-first in every state; pause:
  c_pause (ce clks only), write side free-runs 912x312 with last border colour + OSD,
  core resumes at the paused stream position. Gates run on a snapshot copy of the
  merge state (scratchpad gt/); merge NOT committed yet. WIP snapshot: refs/wip/m5c.
- 2+3 written (uncommitted, main tree): helper mr_* bridge (0x3000_0000), CART/CARTBASE/
  REBOOT regs, board run-time cart load + reboot handshake, userfile media dropped;
  fw media.c (region map, mount/eject, write-back, d32next.cfg), menu main screen,
  HELPER_KB 48. make helper PASS (new menu.script).
- 4: e2e.script + make e2e (dos/cas = e2e) running; one genlock loss at ~0.64 s to debug
  (TB_PAUSELOG=1 prints pause transitions).
- 5: core.cfg, package.sh, TESTPLAN, BOARD.md (SRAM map, helper) updated; Verification TODO.

## How to test
- sim/system: cmp m2 cart warm ghost cputest tape dos media; sim/vdg test; sim/hdmi
- sim/board: make CORE_REV=HEAD all dos cas ce-mutant synth depth

## Pitfalls
- CORE_REV=HEAD uses the committed core: commit first (or omit CORE_REV).
- frames.bin is big: delete after gates (scratchpad gate scripts do).
