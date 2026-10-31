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

## Status (31 Oct 03:05): M5h DONE, every gate PASS (sim/gates/summary.txt)

Full gate list, tools/gates_m5h.sh, 30 Oct 22:18 - 31 Oct 03:01, 16 859 s
wall (4.7 h) incl. both fmt gates and synth; sim/ left 427 MB.  cue, d64 and
an aborted rec were run beside lane A once lane B had finished (the script
now does that itself: J=2 after lane B).

| gate | before (m6 run 1; fmt: m5e) | after |
|---|---|---|
| sim/system cmp / m2 / cart / warm / ghost | 97 / 116 / 387 / 179 / 131 s | 31 / 62 / 220 / 103 / 73 s |
| sim/system cputest / tape / dos | 387 / 1697 / 1825 s | 216 / 932 / 1179 s |
| sim/system media / rec / cue / d64 | 3162 / 1968 / 1945 / 2413 s (J=2) | 2499 / 1376 / 1407 / 1601 s (J=1) |
| sim/system fmt | ~9000 s (J=2) | 10 166 s (J=1) |
| sim/board all (+ fbrate now) | 2430 s | 1504 s |
| sim/board e2e / rec / roms | 5316 / 3959 / 3210 s | 1758 / 1087 / 972 s |
| sim/board fmt | ~11 900 s | 5090 s |
| sim/board ce-mutant / synth / depth | 35 / 423 / 276 s | 27 / 254 / 217 s |
| sim/vdg / hdmi / pia / sam | 89 / 5 / 73 / 79 s | 42 / 5 / 49 / 21 s |
| lane B, m6 list (no fmt, synth) | 15 472 s | 5 682 s |
| wall, m6 list | ~4.3 h | (not run alone) |
| wall, full list incl. both fmt + synth | ~7.7 h (lane B) | 4.7 h |

Numbers (yosys `make synth`, before = ac37447 in this container):
- LUT 14 695 -> 14 679, FF 6 873 -> 6 971, CARRY4 880 -> 872,
  RAMB36 40 -> 26, RAMB18 6 -> 6 (tiles 43 -> 29).
- depth, all paths: sam.b15 77.95 -> 78.25 (multicycle); everything else
  <= 26.5 (was fdc.holes 31.75, mp_rbw 31.75, fdc.hr 31).  Single-cycle
  only (`--xdc`): CPU -> recorder mp_r* 30.75 -> gone (<= 23); max 26.5
  fdc.ev_* <- fdc.lay_done; fdc.hr 22; open: ce -> sam.b15 45 (44.5 before).
- fw: text 32 588 -> 29 858, data 76, bss 11 376 -> 4 436, stack 5 112 ->
  6 588 B in HELPER_KB 48 -> 40.  Stack high-water: video 576, helper 1264,
  e2e 736, rec 752, roms 736-784 B (e2e: after its power cycle, which
  repaints the stack).
- ROM port latency from cycle_start: <= 10 clks (fbrate, e2e, rec, rom12a),
  0 late; sim/system with random 1..5-clk acks: 0 late.

## Vivado confirmation build (task 6, for the user's Mac)
- `vivado -mode batch -source tools/vivado/build.tcl` (D32_FB unset) ->
  build/ks3/: send timing.rpt (WNS/WHS), utilization.rpt, util_hier.rpt
  (BRAM per module: expect core 16 + 0.5, helper 10 + 0.5, board 1, VDG 0.5,
  diag 0.5), timing_cpu_to_sam.rpt, timing_ce.rpt (the ce -> sam paths).
- Checked here: every source build.tcl reads exists, no new files; yosys
  synth of the same set (with GHDL for the VHDL) passes; helper_fw.hex is
  the 40 KiB image (7484 words) matching HELPER_KB 40.

## Pitfalls
- run anything > 2 h with `setsid nohup`; logs in sim/gates/.
- rm -rf sim/*/build after a container restart.
