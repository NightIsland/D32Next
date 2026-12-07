# snap3: the snapshot UI reworked (firmware + its test; no rtl/)

## Resume after interruption
1. `cd /home/claude/snap3 && rm -rf sim/*/build`; `ls -la roms` (symlink to
   /home/claude/d32next/roms; never git add it).
2. Check sim/gates/fw.txt and `git log --oneline -5`; this note.
3. Restart the runs under "in progress" (commands below); keep a
   run_in_background waiter on every run > 20 min.

## Brief (6 Dec, Architect)
snaps/ and snaps/quick/ under ROM_DIR; page = Save snapshot / Load snapshot;
F5 quick save SNAPnnnn, F6 quick load (newest, after Enter); bd_mkdir at the
end of mon_api; slot_txt and slots removed; docs; sim/board snap scripts.

## Done
- fw: bd_mkdir (blockdev.h, _fatfs, _stub, mon.h end of mon_api, main.c);
  snap.c rewritten (page, name form + Replace, Load list, quick list bitmap).
- Resident 37,528 -> 37,884 B (+356; stack 3,432 -> 3,076, guard 3,072):
  to fit, menu.c's two "New blank disk" strings became one + a patch (same text).
- Overlay 47,908 -> 48,788 B (of 57,344).

## In progress
- FINAL gate run (started after commit "snap3: final"): log sim/gates/snap3_fw.log
  (~70 min; DONE line at the end); results go to sim/gates/gates.txt/fw.txt.
  If it died without DONE: `rm -rf sim/*/build`, run the command below again
  (PASSes are skipped).  Done meanwhile: all code, docs, scripts; `sh tools/gates.sh fw`
  PASS (helper 264 s); origin/main had nothing new (no rebase needed).

## Next
- when the run passes: report to the coordinator (merge is theirs)

## Commands
- final: `setsid nohup sh -c "FWSCOPE='helper snap' GATES='sim/board:snap' sh tools/gates.sh fw > sim/gates/snap3_fw.log 2>&1; echo DONE >> sim/gates/snap3_fw.log" &`

## Gates passed
- none yet

## Pitfalls
- A make run inside a run_in_background task dies at the 30 min limit:
  use setsid nohup + a waiter.  The tb's stdout is buffered: stdbuf -oL.
- Don't press F11 during the 1 s toast after F5: scripts sleep 1500 after "Saved".
- Kill only by PID (no pkill -f).
