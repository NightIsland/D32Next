# d64fast - fast tape loading in Dragon 64 64K mode + XRoar upstream patch (agent d64fast)

## Resume after interruption
1. `cd /home/claude/d64fast && rm -rf sim/*/build`
2. Check `sim/gates/*.txt` (PASS lines kept), `sim/system/out_tapefast/` and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. Private XRoar (0001-0011 + upstream patch): /home/claude/ref/xroar-build-d64fast
   (rebuild: `D32_REF=/home/claude/ref tools/xroar-ref/build.sh /home/claude/ref/xroar-1.12.1 /home/claude/ref/xroar-build-d64fast`);
   export XROAR=/home/claude/ref/xroar-build-d64fast/src/xroar for gates.
   Don't rebuild the shared /home/claude/ref/xroar-build (testsplit uses it).
5. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- 64K address table verified against roms/d64_2.rom (CRC 17893a42).
- Part A: upstream patch vs 1.13.1 (www.6809.org.uk refused; user gave 1.13.1):
  tools/xroar-ref/upstream/0001-*.patch + .txt note; standalone builds
  /home/claude/ref/xroar-1.13.1-{d64fast,plain} tested (64K fast, -type across EXEC).
- 0012 = same change on 1.12.1 (ref build xroar-build-d64fast); 32K logs unchanged.
- Part B: cas_fast chk/ops + catch-up, dragon_core tf_64/rd0, reg 0x020 bit 2,
  fw tape_fast IC18 CRC, tb, run.sh --tape-fast-off, Makefile m64b m64m m64s m64x.
- Docs: GUIDE, RELEASE-NOTES, ROADMAP, investigations/tape-fast.md section 5.

## In progress / next
- Done; reported to the Architect. Not merged, no Vivado build.

## Re-run
- `export XROAR=/home/claude/ref/xroar-build-d64fast/src/xroar`
- `cd sim/system && make tapefast J=1` (13 scenarios)
- gates (XROAR exported): `GATES='sim/system:tapefast sim/system:tape sim/system:cue
  sim/system:rec sim/board:rec sim/board:all-short sim/board:tapefast' sh tools/gates.sh fw`,
  then `sh tools/gates.sh smoke`; results sim/gates/{fw,smoke}.txt

## Gates passed (tree 637694d on a066ccc; head = that + RELEASE-NOTES on 6006b8b, docs only)
- fw tier: helper (stack 1280/3768); system tapefast (13 scenarios) tape cue rec;
  board rec all-short tapefast - all PASS (sim/gates/fw.txt).
- smoke 17/17 PASS (sim/gates/smoke.txt). Earlier runs: sim/gates/prev/.
- Cost (board synth vs tapefast's): +104 LUT, +15 FF, +21 CARRY4 (cas_fast +83 LUT, +14 FF).

## Pitfalls
- XRoar's 32K/64K BASIC choice is PIA1 PB2 (dragon64.c), not the SAM map type.
- XRoar 1.13.1: a snapshot + tape CLOAD hangs (pristine too); test with -type instead.
- m64x typing: hold 2 gap 1, 64K prompt ready ~frame 140.

- 5 Dec: rebased on dcd62a4: targeted gates + smoke PASS (tapefast, cue, rec re-run after the shared XRoar was rebuilt with 0012 mid-run); then rebased on f19203e (docs only since: installer-1.2.md, snapshots.md), no re-run.
