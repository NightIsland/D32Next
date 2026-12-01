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
- Final gates (main = 94afb4c, no rebase needed): fw tier + targeted, then smoke.

## Re-run
- `setsid nohup sh -c 'XROAR=/home/claude/ref/xroar-build-tapefast/src/xroar FWSCOPE="helper roms tapefast" GATES="sim/system:tapefast sim/system:tape sim/system:cue sim/system:rec sim/board:rec sim/board:all-short sim/board:roms sim/board:tapefast" sh tools/gates.sh fw; echo RUN-DONE' > sim/gates/tf_gates.log 2>&1 &`
- then `rm -f sim/gates/smoke.txt; setsid nohup sh -c 'sh tools/gates.sh smoke; echo RUN-DONE' > sim/gates/tf_smoke.log 2>&1 &`

## Gates passed
- Batch 1 (sim/gates/fw1.txt): system tapefast tape cue rec, board helper rec roms tapefast
  PASS; board all-short FAIL (keys: F1 answered late: the boot-time ROM CRC) -> fw fix 7th commit.
- Batch 2 (sim/gates/fw.txt, restarted after the board tb media-check fix 1ad225f):
  helper PASS, all-short PASS; roms, tapefast, rec (narrow key), then smoke running
  (log sim/gates/tf_gates2.log; restart command: see Re-run, with these GATES).

## Rebase (main 9fb501d, rstvid)
- Trial rebase done in scratch worktree /tmp/claude-0/-home-claude/3329d2a9-4c5e-5b8c-b009-5d86c763870f/scratchpad/rb
  (conflicts: RELEASE-NOTES both bullets kept; gates.sh full lists = main's + tapefast).
  Its system gates (tapefast tape cue rec) run there (cache shared); tapefast + tape PASS.
  Branch reset to it here and force-pushed (on 9fb501d). Now here: fw tier + board
  all-short roms tapefast rec, then smoke (sim/gates/tf_gates3.log).

## Pitfalls
- D64 64K BASIC has the tape routines $FB lower: traps only in map type 0, ROM 0.
- Each debug stop costs a video frame on the board: never stop the machine per trap.
- Don't rebuild sim/system while a make tapefast run uses build/Vdragon_core.
- XRoar's in_pulse_width at the hook = player cnt + 1 (hold starts the tick after).
