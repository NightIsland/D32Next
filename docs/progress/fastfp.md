# fastfp - M10.4 turbo-only fast FP multiply patch (agent fastfp)

## Resume after interruption
1. `cd /home/claude/fastfp && rm -rf sim/*/build`
2. Check `sim/gates/{fw,smoke,gates}.txt` (PASS lines kept), `git log -3`, this note.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- Phase 2 (tools/fastfp): fastfp.s (94 B in place, all ROMs), mkpat.py (fastfp.pat, no
  ROM bytes), harness (XRoar cartridge): D32 2M, D64 1M, CoCo 1M pairs, 0 differ
  (H flag masked: dead, no DAA in BASIC); safepc.sh: safe_pc = statement executor
  ($84DC / $ADC6), 0 violations over 7 workloads x 3 ROMs x orig/patched.
- Phase 3 RTL: dragon_core fp_on (chained) / fp_tc / fp_clr / FASTFP 0x021, xm_romp
  (ks3_board FP_PAGE 19), cache sweep via rclr_a (fills first, t_hit off meanwhile);
  ce_excl + DEAD1 xdc entries; tb --fastfp; snap layout 80b7.
- Phase 4 fw: patcher in the d32mon.bin overlay (resident had 175 B; guard kept at
  3 KiB, lowering it was refused by the permission system); resident trigger in
  media_roms + main loop, menu "+FP". Stack area 3100 B.
- package.sh fastfp.pat (dragon, coco); test_install.sh PASS; docs (patched-rom.md 8,
  snapshots.md M10.4, GUIDE, installer-1.2.md).
- Rebased onto main a03b203 (installer 1.2: fastfp.pat added to its core files).

## Gates (final, on main a03b203 + branch; all PASS)
- fw tier + targeted (sim/gates/fw.txt): fw build/helper, board fastfp turbo roms
  all-short cocoall synth-coco depth-coco ce-mutant turbo-d1, tools/fastfp harness-short,
  system cputest d64-short snapchain snap-short.
- smoke (sim/gates/smoke.txt): all PASS.
- sim/gates/gates.txt: system fastfp-short (ffp32 + ffpsw: 7 swaps), turbo-d1-short.
- Earlier run (before the ffpsw fix): system fastfp full: ffp32/ffp64/ffpcc PASS.
- tools/next/test_install.sh host test PASS (fastfp.pat a core file).
- Done; reported to the Architect. Not merged.

## Re-run
- `GATES='sim/system:fastfp-short sim/board:fastfp' sh tools/gates.sh` (log sim/gates/rerun.log)
- long harness: `make -C tools/fastfp harness`; safe_pc: `sh tools/fastfp/safepc.sh`

## Pitfalls
- Never edit tools/gates.sh or a script a running gate executes (sh reads it as it goes).
- Board tb `type` has no '*'.  tb runs are slow when other worktrees run sims.
