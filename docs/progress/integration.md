# Integration agent progress (tape merge, Friday 30 Oct build)

Updated 2026-10-27. Spec: docs/ARCHITECTURE.md ("Friday 30 Oct test build").

## Tasks
1. Merge tape branch worktree-agent-a7461640f31763c4f (f023d25) into master;
   mux wd2797 + cas_player onto dsk_*.
2. Gates: sim/system cmp m2 cart warm ghost cputest tape dos; sim/vdg test;
   sim/hdmi; sim/board CORE_REV=HEAD all + dos cas + synth depth.
3. Replace rtl/board/next/dac.vhd with own GPLv3 Verilog sigma-delta DAC.
4. Sim speed regression (cmp 1.1 -> 0.67 Mticks/s after wd2797).
5. tools/next/package.sh check (core.cfg, SD tree, TESTPLAN).
6. docs/BOARD.md + README parts.

## Status
- f29d911 merge committed (conflicts: board files = master; dragon_core mux;
  tb.cpp keeps both media models; xroar-ref run.sh/README/build.sh combined).
- XRoar reference rebuilt with 0001-0006: /home/claude/ref/xroar-build
  (old DOS-only build kept as xroar-build-dos-only).
- Gate results on merged RTL (f29d911 core RTL, unchanged since):
  sim/system cmp PASS (0.63 Mticks/s); dos PASS (5/5 runs, 3 disk images
  IDENTICAL, 20 min); sim/vdg test ALL PASS; sim/hdmi PASS; sim/board dac PASS.
  m2 PASS, cart PASS (2), warm PASS, ghost PASS, cputest PASS (82).
  tape PASS: basic mc two gap warm dos (dos = DragonDOS cart + tape),
  run one scenario per call (make tape TAPES=x).
  sim/board (CORE_REV=HEAD): lint clean; video scan nocfg keys buttons sound
  tape diag PASS; media PASS after tb fix (2nd run had tb traffic racing
  the core's tape prefetch on the one-requester port; Makefile only).
  fb fbfast fbslow standalone sados PASS; ce-mutant caught; cas PASS (318
  core reads = image, TAPE OK); dac PASS; depth OK (sam.b15 79.00, pre-merge
  701965a 79.50; ABC abort is pre-existing); synth OK (10.1k LUT, 24 RAMB36
  + 4 RAMB18, 1 DSP). depth/synth: json/stat paths now under $(B).
  sim/board dos PASS (DIR, LOAD"HELLO", RUN -> LOADED OK via SRAM).
- ALL GATES GREEN. Remaining: Vivado builds by the user (BOARD.md).
- Pitfall: disk filled up (frames.bin ~100-256 MB per run); delete
  out_*/*/frames.bin, bus.txt after each gate.
- f7f853c build.tcl gui()/Tcl vars, package.sh CRC check, TESTPLAN tape.
  Package check with dummy .bit: tree/core.cfg consistent with ks3_board.
- DAC: rtl/board/sd_dac.v + sim/board make dac (C model of XAPP154), PASS;
  the same tb vs GHDL-converted dac.vhd PASS; mutant FAIL. dac.vhd removed.
- Speed: no cheap fix (see notes below).

## Speed notes (20 frames, this box, idle)
- pre-DOS 701965a 0.73; merged 0.63; wd2797 stubbed 0.75.
- wd2797 activity guard 0.65; ce&cart_dos 0.66; ce const 0.69; negedge
  input-latch wrapper 0.71.  gprof: ~57% in Verilator "ico" (input-
  dependent comb, run on every eval) - keyboard matrix, CPU, PIA.
