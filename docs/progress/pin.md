# pin - v1.0 item 5: pin board scripts to XRoar ticks; OS-9 fastdisk gate (worktree /home/claude/pin)

## Resume after interruption
1. `cd /home/claude/pin && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. Read "In progress"; restart the runs listed there (one long sim at a time:
   the m104 agent shares the 2 cores; keep a run_in_background waiter on each).

## Done
- (start) branch pin from master de113d8.

## In progress
- XRoar reference runs for the key/insertion ticks (os9s, os9, fmts, e2e).

## Next
- pin os9s/os9/fmts/e2e scripts (tick <n>: F11 at 3 rev - 6156, keys mid-gap of XRoar's $FF00 reads)
- probe: os9-short with a board-clock perturbation + --bus == XRoar bus trace
- sim/system os9fast (OS-9 boot + COPY at 1x vs 16x fastdisk) in gates.sh table
- rebase, targeted gates + smoke, docs

## Re-run commands
- (to fill)

## Gates passed
- (none yet)

## Pitfalls
- any sim/board file change re-runs every sim/board gate (fingerprint = the dir's files).
- traces are big: gzip, keep in sim/board/out_* (not committed), delete after use.
