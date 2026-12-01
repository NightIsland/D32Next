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
- Design note docs/investigations/tape-fast.md.
- rtl/cas_fast.v (trap + substituted code + XRoar engine), cas_player hold/fast-forward,
  dragon_core reg 0x020 {short, enable}, addresses by COCO. Lint clean.
- xroar-ref 0011 (XREF_TAPEFAST log, XREF_RAMEND + S), run.sh --tape-fast.
- tb --tape-fast, tools/tape/tfcmp.py, mkcas.py short, sim/system make tapefast.
- All 9 scenarios: trap logs identical to XRoar (run 1, before the speed-up); RAM
  identical except a lost EXEC keystroke (keys now later). Re-running after restart (01:45).
- fw: fasttape= setting, "Fast tape" row, tape_fast(); mslot moved to SRAM 0x038100
  (fw was 4 bytes from its 3 KiB stack limit). romsel.script rows updated.

## In progress / next
- Scenario keys after the load later (RTL load takes a few frames); all scenarios.
- Engine speed-up (samples without a pulse crossing in one clk), then all scenarios again.
- gates.sh area table, existing tape gates (option off), fw tier, smoke; docs.

## Re-run
- `setsid nohup sh -c 'cd sim/system && XROAR=/home/claude/ref/xroar-build-tapefast/src/xroar make tapefast; echo "RUN-DONE rc=$?"' > sim/gates/tf_system.log 2>&1 &`
- `setsid nohup sh -c 'cd sim/board && make tapefast; echo "RUN-DONE rc=$?"' > sim/gates/tf_board.log 2>&1 &`
  (board script still a draft: ends at the browser dump; finish the mount/CLOAD part)

## Gates passed
- (none yet)

## Pitfalls
- D64 64K BASIC has the tape routines $FB lower: traps only in map type 0, ROM 0.
- Each debug stop costs a video frame on the board: never stop the machine per trap.
- Don't rebuild sim/system while a make tapefast run uses build/Vdragon_core.
- XRoar's in_pulse_width at the hook = player cnt + 1 (hold starts the tick after).
