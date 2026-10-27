# Board agent progress (rtl/board, sim/board, tools/{board,next,vivado})

Updated 2026-10-27. Task: Friday 30 Oct KS3 test build; Architect integrates by Thu 29 midday.
Spec: docs/ARCHITECTURE.md; board details: docs/BOARD.md; tester checklist: docs/TESTPLAN.md.

## Done (see git log for commits)
- Media port: ks3_board serves dragon_core dsk_* from SRAM pages 0-11 via an arbiter
  (loader / media / FB write / FB read) and sram_ctl (now byte or 16-bit word).
  dsk_present = cfg+17 & !cfg+18, tape_present = cfg+18, dsk_size = 0. Ports connected
  when dragon_core.v has them: build.tcl and sim/board Makefile grep for `dsk_req` /
  `tape_present` and define D32_CORE_MEDIA / D32_CORE_TAPE. tb drives tb_dsk_* otherwise.
- DragonDOS ROM: resource page 13 -> cartridge port (mirrored), cart_dos, when no cart
  (parameter DOS_LOAD; Vivado default 1 when the core has the DOS ports).
- Variants (env vars of tools/vivado/build.tcl): D32_FB=1 (625-line 27 MHz, SRAM triple
  buffer pages 48-71), D32_ROM=/D32_DOS= (standalone, ROMs in BRAM; never commit outputs).
- Diagnostics screen (NMI held at start / NMI+D / F10): tools/board/diag_gen.py ->
  rtl/board/diag_rom.v (BRAM template + 6847 font); test tone L 500 / R 1000 Hz.
- EAR conditioning (official debounce + relaxation) -> cas_in; MIC = DAC bit 5.
- core.cfg (cart uf0 p15, disk uf1 / tape uf2 p0, DOS p13), tools/next/package.sh
  (+ test media: mkcart, mkdisk --test, tools/next/mkcas.py TEST.CAS, XRoar-checked).
- build.tcl bug fixed: unbraced get_cells ...Inst1_reg[1] aborted before write_bitstream.
- ce_excl: wd2797 disk-port flops (fdc/dsk_*, q_st, h*, f_q, f_done, g_*).

## Gate status
- sim/board `make CORE_REV=HEAD all` (core e791f84, 17 runs, 31 min): all PASS;
  ce-mutant caught; depth unchanged (CPU->sam.b15 77.75); synth OK (~10.2k LUT, 26 BRAM36).
- After the D32_CORE_DOS split (6484e02): media, fb, diag rerun on HEAD: PASS; lint clean
  against HEAD and the tape branch.
- `make B=build_tape CORE_REV=worktree-agent-a7461640f31763c4f cas`: PASS (TEST.CAS via
  SRAM, 318 core media reads equal the image, "TAPE OK 42" on screen).
- `make CORE_REV=HEAD dos` (slow, ~1.5 h under load, not in all): PASS (1293 WD2797 reads
  via SRAM equal the image; DIR, LOAD"HELLO", RUN -> "LOADED OK").

## Next steps
1. (done) gates green, committed.
2. (done) dos end-to-end PASS.
3. Tape branch (worktree-agent-a7461640f31763c4f): board side pre-integrated (defines
   D32_CORE_MEDIA/DOS/TAPE, ce_excl tape/*); cas PASS. After the Architect's merge:
   rerun all + dos + cas on HEAD.
4. Final report to the Architect (variants, evidence, resources, hardware-only items).

## How to test
cd sim/board; make CORE_REV=HEAD all   # ~30-60 min on the shared box; logs -> build/*.log
make CORE_REV=HEAD synth depth ce-mutant lint; make CORE_REV=HEAD dos (slow)
Single tests: video scan nocfg keys buttons sound media fb fbfast fbslow standalone sados diag tape.
CORE_REV=<rev> copies rtl/*.v of that commit to build/core (other agents edit rtl/ live).

## Pitfalls
- Other agents share the tree and CPU: build against CORE_REV=HEAD; runs are slow.
- yosys-abc asserts on wd2797 with the default abc9 target: synth.ys sets abc9.D 200000.
- ce_flops.py fails if a ce_excl pattern matches nothing (e.g. if wd2797 regs are renamed).
- Background `&` jobs die with the session: use run_in_background, write logs to build/.
