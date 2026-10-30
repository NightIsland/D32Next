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

## Status
- Task 1 (ROMs from SRAM): RTL + fw + tb done; video, cmp PASS (latency 5/6 clks).
  Running: sim/board roms; sim/system cart d64 cputest (sim/gates/t1_*.log).

## Pitfalls
- run anything > 2 h with `setsid nohup`; logs in sim/gates/.
- rm -rf sim/*/build after a container restart.
