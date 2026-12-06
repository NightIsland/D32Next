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
- (step 0 analysis)

## In progress

## Next
- resident hooks, fw/snap.c, sim/board snap test, docs.

## Commands

## Gates passed

## Pitfalls
