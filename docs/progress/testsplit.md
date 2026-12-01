# testsplit: every gate under 2 h (user, 1 Dec) -- PARKED

PARKED 1 Dec 22:25 (v1.1 release): runs 1-2 killed (their own process groups),
runs 3-4 never started.  Resume after the release from here.

## Resume after interruption
1. `cd /home/claude/testsplit && rm -rf sim/*/build` (and in /home/claude/testsplit-b)
2. `git log --oneline -3`; results so far: sim/gates/run1.txt here,
   /home/claude/testsplit-b/sim/gates/run2.txt (copies of gates.txt).
3. Before a new run: `rm sim/gates/gates.txt` in that worktree (it holds
   old-definition turbo-1/turbo-2 PASS lines that gates.sh would skip).
4. Never two runs in one dir; at most 2 runs on the container (time proof);
   setsid nohup + a run_in_background waiter re-armed until DONE.

## Task
Split the gates over 2 h into parts of <= ~90 min, original names kept as
aggregates; gates.sh full tier, GATES and FWSCOPE use the parts.

## Done (head: 26268dc code, progress notes after it; on origin/main 6759570)
- system turbo = turbo-1..10, turbo-d1 = turbo-d1-1..5, fmt = fmt-1..3,
  os9 = os9-1..2; board roms = roms-1..3.  Each part filters the scenario
  list (last part = the rest), so union = list; sort split by speed via
  tools/turbo/run.sh BT (turbo-1 / turbo-d1-1 x2 x4, turbo-6 / turbo-d1-3
  x8 x16; each repeats the 1x run and its checks).
- Coverage (e2444c8): make -n old target vs union of parts: same lines
  (out dir, list normalized; roms exact).  Re-check needed for 26268dc.
- Measured 1 Dec, 2 CPUs at load 3-4 (d64fast's run alongside): BASIC
  workloads 60-70 min each, sw 41, firq 14, tape 17, m2 13; old whole sort
  131 min, old m2+sw+for+arith 177 min (both superseded).

## Gates passed (wall time)
- board roms-1 2333 s, roms-2 3462 s, roms-3 3630 s (e2444c8)
- system turbo-1 5180 s (f915c88, same def), turbo-6 4736 s (same def; "not
  cached": checkout moved mid-run), turbo-3 5624 s, turbo-4 5497 s (26268dc)

## Still to run
- here:  GATES='sim/system:fmt-1 sim/system:os9-1 sim/system:turbo-d1-1 sim/system:turbo-2 sim/system:turbo-7 sim/system:turbo-8 sim/system:turbo-d1-2 sim/system:turbo-d1-4'
- testsplit-b (git checkout --detach testsplit first):
  GATES='sim/system:turbo-5 sim/system:fmt-2 sim/system:fmt-3 sim/system:os9-2 sim/system:turbo-9 sim/system:turbo-10 sim/system:turbo-d1-3 sim/system:turbo-d1-5'
  (fmt-1, turbo-5 were cut off mid-run: no result)
- cmd: setsid nohup env GATES='...' sh tools/gates.sh > sim/gates/runN.log 2>&1 &
- then: make -n coverage re-check for turbo/turbo-d1 (old HEAD~N Makefile vs
  the union of the parts, BT and out dir normalized); rebase onto
  origin/main; `sh tools/gates.sh smoke` here; git worktree remove
  /home/claude/testsplit-b; report.

## Pitfalls
- board fmt is one RTL run (fmt.script, DSKINIT1,2 via the menu, 141 min
  recorded): not split; report it.
- fmt/os9 parts are untested for time yet: fmt-1 (g10, 8500 frames) may be
  near 90 min under load; split further if a part goes over ~100 min.
- CLAUDE.md's example FWSCOPE='helper roms' GATES='sim/board:roms' still
  works (gates.sh expands roms to its parts; FWSCOPE matches the base name).
