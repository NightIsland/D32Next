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

- Makefiles + gates.sh (e2444c8, on origin/main 6759570).  Coverage: make -n
  of the old target (HEAD~ Makefile) vs the union of the parts: same lines
  (out dir and list normalized; roms exact); lists: turbo sort|m2 sw for
  arith|cpu firq dos fp print|tape dbg d64 str gfx|coco fdos frsdos;
  turbo-d1 sort|cpu m2 dbg firq for fp print; fmt g10|s12 f10|t12 f12v;
  os9 seek v12 nitro|nitro51 b09 flex; roms romsel|romsd romcoco romhome|
  romfw rom12a romnone rom64.

## In progress / next
- Proof run 1 (here): roms-1..3 (lane B) + system turbo-1 turbo-2 turbo-3
  fmt-1 os9-1 turbo-d1-1 (lane A).
- f915c88: sort (~110 min alone: 1x 6000 frames + 4 speeds x ~23 min) split
  by speed via run.sh BT: turbo-1 = sort 1x + x2 x4, turbo-6 = 1x + x8 x16.
  Run 1's turbo-1 is the old full sort (a timing datum, not the proof).
- 82457e5: turbo-d1's sort split the same way (turbo-d1-1, new turbo-d1-3).
  Run 1's turbo-1 (old full sort) took 7847 s = 131 min: the split was needed.
- Proof run 2 (worktree /home/claude/testsplit-b, detached 82457e5; started
  when run 1's roms lane is done, so 2 processes at most): turbo-1 turbo-6
  turbo-4 turbo-5 fmt-2 fmt-3 os9-2.
- Proof run 3 (here, after run 1's DONE): turbo-d1-2 turbo-d1-3 (R3).  Then smoke here; then remove testsplit-b
  (git worktree remove).

## Re-run commands
R1: cd /home/claude/testsplit; setsid nohup env GATES='sim/board:roms sim/system:turbo-1 sim/system:turbo-2 sim/system:turbo-3 sim/system:fmt-1 sim/system:os9-1 sim/system:turbo-d1-1' sh tools/gates.sh > sim/gates/run1.log 2>&1 &
R2: cd /home/claude/testsplit-b; setsid nohup env GATES='sim/system:turbo-1 sim/system:turbo-6 sim/system:turbo-4 sim/system:turbo-5 sim/system:fmt-2 sim/system:fmt-3 sim/system:os9-2' sh tools/gates.sh > sim/gates/run2.log 2>&1 &
R3: cd /home/claude/testsplit; rm sim/gates/gates.txt (after run 1); setsid nohup env GATES='sim/system:turbo-d1-2 sim/system:turbo-d1-3' sh tools/gates.sh > sim/gates/run3.log 2>&1 &
Results: sim/gates/gates.txt in each worktree.

## Gates passed
- run 1: roms-1 2333 s, roms-2 3462 s

## Pitfalls
- board fmt is one RTL run (fmt.script, DSKINIT1,2 via the menu): not split.
