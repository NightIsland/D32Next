# fastfp - M10.4 turbo-only fast FP multiply patch (agent fastfp)

## Resume after interruption
1. `cd /home/claude/fastfp && rm -rf sim/*/build`
2. Check `sim/gates/*.txt` (PASS lines kept), `git log -3`, this note.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- docs/investigations/patched-rom.md brought in from m104 (14 Nov study).
- Phase 2 tools: tools/fastfp/{fastfp.s, mkpat.py, harness.s, harness.sh, safepc.sh, Makefile}.
  safe_pc = BASIC's statement executor ($84DC D32/D64, $ADC6 CoCo): the loop head is
  replaced by Extended BASIC's own copy on the CoCo (RVEC20 hook LEAS 2,S).
  fp windows (1x): d32 3213758 -> 2003428, d64 3215112 -> 2004782, coco 3224303 -> 2019179.
  H flag after the multiply differs (dead: no BASIC code runs DAA); harness masks it.

## In progress
- Phase 2: tools/fastfp/ patch sources, builder, equivalence harness, safe_pc.

## Next
- Phase 3 RTL (dragon_core page mux + safe-point swap), phase 4 firmware.

## Re-run
- final gates: `setsid nohup sh -c "GATES='$G' sh tools/gates.sh fw; sh tools/gates.sh smoke" > sim/gates/final.log 2>&1 &`
  G = sim/system:{fastfp,turbo-d1-short,cputest,d64-short,snapchain,snap-short}
      sim/board:{fastfp,turbo,roms,all-short,cocoall,synth-coco,depth-coco,ce-mutant,turbo-d1}
      tools/fastfp:harness-short
- long harness: `make -C tools/fastfp harness` (KEEP=1 resumes; log tools/fastfp/harness_long.log)
- safe_pc proof + windows: `sh tools/fastfp/safepc.sh` (out/safepc/RESULTS, restart-safe)
- `cd sim/system && make fastfp` (out_fastfp/summary.txt, speed.txt); `cd sim/board && make fastfp`

## Gates passed
- (none yet)

## Pitfalls
- Never commit ROMs or ROM-derived bytes; fastfp.pat holds only our bytes.
- Don't rebuild /home/claude/ref/xroar-build (shared); private copy in scratch.
