# tapefast - fast tape loading (XRoar -tape-fast) (agent tapefast)

## Resume after interruption
1. `cd /home/claude/tapefast && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines kept) and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing).
4. XRoar with patch 0011: /home/claude/ref/xroar-build-tapefast (private; rebuild:
   `D32_REF=/home/claude/ref tools/xroar-ref/build.sh /home/claude/ref/xroar-1.12.1 /home/claude/ref/xroar-build-tapefast`);
   export XROAR=/home/claude/ref/xroar-build-tapefast/src/xroar for `make tapefast`.
5. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done
- Design note (as built), rtl/cas_fast.v, cas_player hold/fast-forward, core reg 0x020.
- xroar-ref 0011 + run.sh --tape-fast; tb --tape-fast; tfcmp.py; mkcas short.
- sim/system make tapefast: all 9 scenarios = XRoar (trap logs + RAM) (bd18c1d).
- sim/board make tapefast (menu row, fw tape_fast, fast CLOAD): PASS (stack 832/3856).
- fw: fasttape=, Fast tape row, mslot -> SRAM 0x038100. Docs GUIDE/RELEASE-NOTES/ROADMAP.
- XRoar D64 64K mode: no intercepts either (= ours).

## In progress / next
- Done; reported to the Architect. Not merged, no Vivado build.

## Gates passed (rebased on 9fb501d)
- system: tapefast (new, 22 min) tape cue rec - PASS (sim/gates/system_rebased.txt)
- fw tier: helper; board: all-short roms tapefast (new) rec - PASS (sim/gates/fw.txt)
- smoke: 17/17 PASS (sim/gates/smoke.txt)
- XROAR for sim/system tapefast: a build with xroar-ref 0011 (private:
  /home/claude/ref/xroar-build-tapefast); the shared xroar-build needs a rebuild after merge.

## Pitfalls
- D64 64K BASIC has the tape routines $FB lower: traps only in map type 0, ROM 0.
- Each debug stop costs a video frame on the board: never stop the machine per trap.
- Don't rebuild sim/system while a make tapefast run uses build/Vdragon_core.
- XRoar's in_pulse_width at the hook = player cnt + 1 (hold starts the tick after).
