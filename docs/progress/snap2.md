# snap2: snapshots phase 2 (firmware: Snapshots page, F5/F6, .D32S I/O)

## Resume after interruption
1. `cd /home/claude/snap2 && rm -rf sim/*/build`; `ls -la roms` (symlink to
   /home/claude/d32next/roms; recreate if gone, never git add).
2. Check `sim/gates/gates.txt` and `git log --oneline -5`.
3. Restart the runs under "in progress" (commands below); keep a
   run_in_background waiter on every run > 20 min.

## Brief (6 Dec)
docs/investigations/snapshots.md phase 2, firmware only.  Space first: the
stack guard (3072) and MEM_KB stay as they are (user).

## Step 0: space (findings)
- Resident: 28 B over the guard.  Overlay: 46,124 of 49,152.
- Overlay region: the frame buffer's third buffer ends at 0x111FFF (ks3_board
  ff_push: fy < VIS_L = 288 lines, 128 words a line), and media.c's static
  assert already allows MON_BASE >= 0x112000: MON_BASE 0x114000 -> 0x112000,
  MON_MAX 48 -> 56 KiB (+8 KiB), nothing else in 0x112000-0x113FFF.
- Resident: the testbench-only write test and SRAM test (HW_TEST bits 0-1)
  move into the overlay (-1,088 B text); the resident gains only hooks: the
  F5/F6 dispatch, a "Snapshots" row (drawn at row 2, Up from Drive 1) that
  calls the overlay, the tape counter text (SRAM, drawn on the tape row), and
  the API entries.  sim/board helper's card gets d32mon.bin (--mon).

## Done
- Space (above); fw/snap.c (save/load/page/F5/F6/tape counter/undo/fast FP
  rule); resident hooks; helper gate PASS (menu.script: row 6 = d32mon.bin).
- Docs: GUIDE (keys, menu, Snapshots), BOARD/MEDIA SRAM map, snapshots.md
  "Phase 2 as built"; tools/snap/d32s.py (check / craft .D32S).
- sim/board snap: run 1 snap.script, run 2 snap-b.script (crafted slots).

## In progress
- Run 1 (snap.script) passed all 102 lines (F5/F6, counter 36%/0%/36%,
  RUN after load, page save/load, undo) except the page title (fixed, 40
  cols) and the tb's final lock count (fixed: snapshot loads counted).
- Run 2 (snap-b.script) by hand: log sim/board/out/snapb.log.

## Next
- If run 2 passes: rebase, then the gate run
  `FWSCOPE='helper snap' GATES='sim/board:snap' setsid nohup sh tools/gates.sh fw`
  (~2 h: run 1 ~75 min + run 2); push; report.

## Commands
- `cd sim/board && setsid nohup sh -c 'make snap > out/snap.log 2>&1; echo EXIT $? >> out/snap.log' &`
  (a run takes ~1 h: the board sim is ~1/140 real time; keep a waiter)
- final: `FWSCOPE='helper snap' GATES='sim/board:snap' setsid nohup sh tools/gates.sh fw > sim/gates/fw.log 2>&1 &`

## Gates passed
- sim/board helper (gates.sh fw tier, 213 s, 6 Dec)

## Pitfalls
- A make run inside a run_in_background task dies at the 30 min limit:
  use setsid nohup + a waiter.  The tb's stdout is buffered: stdbuf -oL.
- Don't press F11 during the 1 s toast after F5 (the hotkey toggles the
  menu bit the overlay set): the scripts sleep 1500 after "Saved".
- Kill only by PID (no pkill -f).
