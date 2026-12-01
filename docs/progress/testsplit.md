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
- 26268dc: turbo = turbo-1..10, turbo-d1 = turbo-d1-1..5 (one BASIC workload
  per part; measured at load 4: BASIC 60-70 min each, sw 41, m2 13; old
  full sort 131 min).  turbo-1 (sort x2 x4) PASSed on f915c88 = same def.
- Run 1 (here, PID 1153): ..., turbo-2 (OLD def, timing only), turbo-3 (new),
  fmt-1, os9-1, turbo-d1-1.  Run 2 (testsplit-b, PID 6161): turbo-1, turbo-6,
  turbo-4, turbo-5, fmt-2, fmt-3, os9-2.
- Run 3 (here, after run 1 DONE; run1.txt keeps run 1's results): turbo-2
  turbo-7 turbo-8 turbo-d1-2 turbo-d1-4.  Run 4 (testsplit-b, after run 2;
  run2.txt): turbo-9 turbo-10 turbo-d1-3 turbo-d1-5.  Then smoke here,
  coverage re-check (make -n), remove testsplit-b (git worktree remove).

## Re-run commands
cd <worktree>; setsid nohup env GATES='sim/system:<part> ...' sh tools/gates.sh > sim/gates/runN.log 2>&1 &
Results: sim/gates/gates.txt (+ run1.txt / run2.txt) in each worktree.

## Gates passed
- roms-1 2333 s, roms-2 3462 s, roms-3 3630 s; turbo-1 5180 s (load 4)

## Pitfalls
- board fmt is one RTL run (fmt.script, DSKINIT1,2 via the menu): not split.
