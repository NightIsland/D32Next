# pkg2 agent progress (helper RAM packing, per-machine crystal tick) — branch pkg2

Worktree /home/claude/pkg2 (from master ca3ffdc). Don't touch /home/claude/d32next
(master). Gates need `D32_REF=/home/claude/ref`; roms/ is a symlink to
/home/claude/d32next/roms (git-ignored). Spec: the Architect's pkg2 brief (two
small items for the tester's second package). Decisions: docs/ISSUES.md "pkg2".

## 1. Helper RAM packing
- `rtl/board/helper/helper.v`: MEM_KB / 4 explicit banks of 1K x 32 (generate
  `bank[b].m`), registered bank outputs + registered bank number -> 10:1 mux;
  same 1-clk latency.  `FW_HEX` is now a prefix: bank b reads `FW_HEX_bb.hex`.
- Split at build time: `tools/vivado/build.tcl` (Tcl, into the build dir; checks
  image size and fw/Makefile MEM_KB == ks3_board HELPER_KB), `sim/board/Makefile`
  (awk into build/fw/).  tb.cpp stack high-water reads the ten banks.
- yosys: 10 RAMB36 before and after (yosys never had Vivado's problem); helper
  LUT 1778 -> 1890.  Vivado expected 16 -> 10 RAMB36 (BRAM 35.5 -> 29.5 tiles).

## 2. Per-machine crystal tick
- `ks3_top.v`: chain A (MMCM1/2, Dragon 64, unchanged) + chain B (MMCM3/4, Dragon
  32: 50/2 x 54.125 = 1353.125, /47.25 = 28.637566 MHz, +42.0 ppm; /19 -> MMCM4
  /3 x 40 = 949.56, /7 135.652, /35 27.130326 MHz = 18/19 exactly, +0.483 % vs
  27 MHz).  BUFGMUX_CTRL on clk_sys, clk_pix5, clk_pix, clk_pix_ph (VIDEO_FB:
  clk_sys only).  ser_rst also while `vid_hold`.
- `ks3_board.v`: outputs `clk_d64` (select, follows m64 63 clks after a change)
  and `vid_hold` (512 clks around it); core_reset also during it.
- `ks3_timing.xdc`: both chains, A/B logically exclusive, S pins false paths.
- build.tcl: timing_d32.rpt / timing_d64.rpt.
- tb.cpp: mux model (k = 970 / 977 ps units), checks the switch is inside a core
  reset and (genlock) under vid_hold; rom64 now requires 2 switches and the
  lock acquired twice.

## Status (31 Oct): both items implemented; full gate run pending
- dev runs: helper PASS (stack 1264 B as before), video PASS, rom64 PASS (2
  switches, bus = XRoar d64 then d32, lock 2x, lost 0), lint clean, synth OK
  (4 MMCME2_BASE, 4 BUFGMUX_CTRL, RAMB36 26, RAMB18 6).
- gates: `setsid nohup sh tools/gates.sh full > sim/gates/full.log 2>&1 &`
  (tools/gates.sh since 1 Nov; restart-safe; summary in sim/gates/full.txt).

## Gate results
(filled in at the end)

## Vivado run (user's Mac)
`vivado -mode batch -source tools/vivado/build.tcl` (D32_FB unset) -> build/ks3/;
then `D32_FB=1 ...` -> build/ks3-fb/ (only to check the 3-MMCM fallback builds
and meets timing).  Send back:
- timing.rpt (WNS/WHS; expect WNS ~+1.6..1.9 ns, chain B is the tighter),
  timing_d32.rpt, timing_d64.rpt, timing_ce.rpt;
- util_hier.rpt: BRAM per module (expect `hlp` 10 RAMB36 + 0.5, was 16 + 0.5;
  core 16 + 0.5; total ~29.5 of 50 tiles);
- clocks.rpt: mmcm3/CLKOUT0 28.638 MHz (34.920 ns), mmcm4 CLKOUT0/1/2 135.652 /
  27.130 / 27.130 MHz, mmcm1/2 as before; clock_interaction.rpt (no timed
  A <-> B pairs);
- drc.rpt: no MMCM errors (MMCM3 uses fractional M 54.125 and fractional
  CLKOUT0 47.25 together), no BUFGCTRL warnings;
- the end of the batch log (WNS/WHS line), any critical warning about
  ks3_timing.xdc (get_pins filters for the generate-block mmcm4).

## Pitfalls
- run anything > 2 h with `setsid nohup`; logs in sim/gates/.
- rm -rf sim/*/build after a container restart.
- Tcl `expr` reads "00010113" as octal: build.tcl's split uses `if`, not `?:`.
