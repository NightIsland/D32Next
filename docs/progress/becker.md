# P1/P2/P0 Becker port + Pi UART (agent becker)

## Resume after interruption
1. `cd /home/claude/becker && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if missing; never `git add -A` at top level).
4. Restart the remaining runs (see "Re-run"), keep a run_in_background waiter on them.

## Done (commits 5a0e846, 0aee6c2)
- RTL: dragon_core becker + bk_* (FIFOs in one 2048x8 TDP RAM), wd2797 latch gate; helper BECKER 0x48;
  ks3_board "Pi UART" (fractional 24-bit accumulators), ks3_top accel_io[14..17]. lint + lint-coco clean.
- fw: Becker row (R_BECK before Power cycle), becker= setting, HW_BECKER | BK_RATE (921600).
  romsel.script: Power cycle is row 19 now (Down x6).
- tools/dw: dwserver.h (DW4 server), dwsrv.cpp (TCP for XRoar), build.sh (NitrOS-9 L1 Becker d64|coco),
  gate.sh (dec cdec d64 coco). sim/system make becker; sim/board make becker (becker.script, tb UART model).
- tools/pi/pi-check.sh (P0). Docs drafted: plan "As built", GUIDE s.18, BOARD, TESTPLAN 19a, ROADMAP, RELEASE-NOTES.
- Manual: XRoar + RTL D64 NitrOS-9 boot over Becker OK (same DW transactions); XRoar CoCo OK.

## In progress / next
- system becker: dec cdec PASS; d64 coco equal to XRoar (only the log's count line differed: filter fixed).
- sim/board make becker PASS (3967 bytes from the board, 143 sector reads, 11 writes; X = STARTUP).
  It found a fw bug: becker= was never parsed (digit table "2412" -> "24121"), fixed 6f11121.
- running: sim/gates/becker_synth.sh (log sim/gates/becker_synth.log, SYNTH-DONE at the end).
- then: rebase onto master (os9dw merged: move its GUIDE subsection under section 18; gates.sh merge),
  final targeted gates + smoke.
- yosys Dragon/CoCo deltas (board synth), rebase, targeted gates + smoke.

## Re-run
- `cd sim/system && sh ../../tools/dw/gate.sh out_becker/g build dec cdec d64 coco` (restart-safe)
- `cd sim/board && make becker`
- final: `GATES='sim/system:becker sim/system:dos-short sim/system:d64-short sim/system:coco-short sim/system:cart
  sim/board:becker sim/board:all-short sim/board:cocoall sim/board:os9-short sim/board:romsel' LANES=1 sh tools/gates.sh`, then smoke

## Gates passed
- (none yet)

## Pitfalls
- 2 cores shared: J=1, one heavy sim at a time. Gate runs rewrite fw/d32mon.bin, fw/helper_fw.hex:
  commit them only when the fw code changed (it did: Becker row).
- No Python 2 here: pyDriveWire can't run; our server is used (say so in the report).
- XRoar Becker is wall-clock: compare DW transactions without 'C' polls and '#' TIME.
- Key scripts: ';' separates entries (no ';' inside BASIC lines); typing costs 6 frames/char.
