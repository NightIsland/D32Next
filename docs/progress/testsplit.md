# testsplit: every gate under 2 h (user, 1 Dec)

## Resume after interruption
1. `cd /home/claude/testsplit && rm -rf sim/*/build`
2. `git log --oneline -3`; `cat sim/gates/gates.txt` (PASS lines are kept:
   gates.sh skips them; a run that stopped has no DONE line).
3. `pgrep -f 'tools/gates.sh'` empty: restart the remaining runs (below) with
   setsid nohup and a run_in_background waiter; never two runs in this dir.

## Task
Split the gates over 2 h into parts of <= ~90 min: system turbo (360 min),
fmt (201), turbo-d1 (157), os9 (123); board roms (179), fmt (141).
Original names stay as aggregates; gates.sh full tier + area table use parts.

## Done
- Design: each part filters the scenario list (TURBOS, FMT, OS9S,
  TURBOS_D1); the last part takes every scenario not named in an earlier
  one, so the union = the list by construction and FMT=/OS9S= overrides
  (fmt-short, os9-short) still work.  Out dir per part: out_<part>.
- Split by cost (simulated frames; roms by the 1 Dec tapefast mtimes:
  romsel 2282 s, romcoco 1600, rom12a 811, rom64 794, romhome 460,
  romfw 400, romsd 375, romnone 23).

## In progress / next
- Makefile + gates.sh edits; make -n coverage check; proof runs; smoke.

## Re-run commands
setsid nohup env GATES='...' sh tools/gates.sh > sim/gates/run.log 2>&1 &

## Gates passed
(none yet)

## Pitfalls
- board fmt is one RTL run (fmt.script, DSKINIT1,2 via the menu): not split.
