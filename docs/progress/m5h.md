# M5h agent progress (optimisation pass) — branch m5h

Worktree /home/claude/m5h (from m6 ac37447). Don't touch /home/claude/d32next
(master) or /home/claude/m6. Gates need `D32_REF=/home/claude/ref`. roms/ is a
symlink to /home/claude/d32next/roms (git-ignored). Spec: master
docs/ROADMAP.md "M5h" items 1-7; docs/investigations/ are on master only.

## Baseline (ac37447, yosys, this container)
- synth: LUT 14695, FF 6873, CARRY4 880, RAMB36 40, RAMB18 6, RAM64M 48.
- depth (old tool): sam.b15 77.95, fdc.holes 31.75, mp_rbw 31.75, fdc.hr 31.
- fw: text 32588 data 76 bss 11376, stack 5112 B (HELPER_KB 48).
- gate wall times: m6 sim/gates/summary.txt (run 1, two lanes).

## Status (30 Oct ~22:45)
- All tasks committed (3dfc4ab .. task 7).  Dev checks PASS: sim/board video,
  roms (5), keys, buttons, diag, media, helper, fbrate (R1 + FB: ROM port
  <= 10 clks, 0 late, FIFO 16/32); sim/system cmp, cart, d64, cputest;
  sim/sam, sim/vdg.  Logs: sim/gates/dev/.
- yosys after: LUT 14679 (-16), FF 6971 (+98), CARRY4 872, RAMB36 26 (-14),
  RAMB18 6: 29 tiles (from 43).
- fw: text 29858 data 76 bss 4436, stack 6588 B; high-water video 576,
  helper 1264 (e2e/rec/roms: from the gate run).
- Note: the tasks 4+5 commit message says the remaining scenarios "end a few
  frames after their last command": not measured; only the fmt gates (XRoar
  "done by" frames) and the event-driven board scripts were checked.
- RUNNING: full gate list `setsid nohup sh tools/gates_m5h.sh > sim/gates/run.log`
  (summary: sim/gates/summary.txt).  Restart-safe.

## Pitfalls
- run anything > 2 h with `setsid nohup`; logs in sim/gates/.
- rm -rf sim/*/build after a container restart.
