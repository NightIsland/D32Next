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
- 21-22 Nov: rebased on a215675 (hwfix), then 719708b (installer): BECKER 0x48 -> 0x50 (XADC took 0x48/0x4C); ROM warning bar row 20 -> 2
  (CoCo list reaches row 20); fw trimmed to stack 3200 bytes (assert 3072 kept).
- On a215675 all PASS except board becker (fixed: hwfix's 'vol 1 (CS1)' message). Running on 719708b:
  sim/gates/becker_run.sh (targeted incl. board roms dbg, then smoke; log sim/gates/becker_run.log),
  then sim/gates/becker_synth.sh (base a215675). Then report (no merge).

## Re-run
- `cd sim/system && sh ../../tools/dw/gate.sh out_becker/g build dec cdec d64 coco` (restart-safe)
- `cd sim/board && make becker`
- final: `setsid nohup sh sim/gates/becker_run.sh > sim/gates/becker_run.log 2>&1 &` (untracked script: the
  GATES list there = system becker dos-short d64-short coco-short cart, board becker all-short cocoall
  os9-short romsel ce-mutant mmu-short; LANES=1; then smoke)

## Gates passed
Rebased on de16022 (re-run 21 Nov: system cached, board re-run, all PASS; smoke PASS). Before, on 210c45a: targeted 18-20 Nov: all PASS (system becker dos-short d64-short coco-short cart;
board becker all-short cocoall os9-short romsel ce-mutant mmu-short). Smoke 20 Nov: PASS (0 FAIL, 4 cached).
DONE; not merged (report to the caller).

## Pitfalls
- 2 cores shared: J=1, one heavy sim at a time. Gate runs rewrite fw/d32mon.bin, fw/helper_fw.hex:
  commit them only when the fw code changed (it did: Becker row).
- No Python 2 here: pyDriveWire can't run; our server is used (say so in the report).
- XRoar Becker is wall-clock: compare DW transactions without 'C' polls and '#' TIME.
- Key scripts: ';' separates entries (no ';' inside BASIC lines); typing costs 6 frames/char.
