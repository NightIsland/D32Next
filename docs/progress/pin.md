# pin - v1.0 item 5: pin board scripts to XRoar ticks; OS-9 fastdisk gate (worktree /home/claude/pin)

## Resume after interruption
1. `cd /home/claude/pin && rm -rf sim/*/build`
2. Check `sim/gates/gates.txt`, `sim/gates/smoke.txt` (PASS lines are kept) and `git log -3`.
3. Read "In progress"; restart the runs listed there (one long sim at a time:
   the m104 agent shares the 2 cores; keep a run_in_background waiter on each).

## Done
- (start) branch pin from master de113d8.
- e60bfe4 scripts pinned: F11 tick 8611572 (pause at 3 rev = XRoar's phase); e2e
  remount F11 tick 292996596 (102 rev); keys mid-gap of XRoar $FF00 reads
  (scratch generator: XRoar run with events+bus, KEYS ticks; PS/2 latency
  make 6300 / 2 bytes 15000; reproduces fmt.script's ticks). os9: DIR now in
  XRoar's keys (frame 2000, --frames 2300).
- 32f6686 sim/system os9fast (tools/turbo/run.sh fos9), gates.sh table + full.

## In progress
- gate board os9-short (sim/gates/gates.txt), then probe (perturbed, --bus vs XRoar).

## Next
- pin os9s/os9/fmts/e2e scripts (tick <n>: F11 at 3 rev - 6156, keys mid-gap of XRoar's $FF00 reads)
- probe: os9-short with a board-clock perturbation + --bus == XRoar bus trace
- sim/system os9fast (OS-9 boot + COPY at 1x vs 16x fastdisk) in gates.sh table
- rebase, targeted gates + smoke, docs

## Re-run commands
- `GATES='sim/board:os9-short' setsid nohup sh tools/gates.sh > sim/gates/gates.log 2>&1 &`
  (then fmt-short, os9, e2e, sim/system:os9fast one at a time; delete gates.txt between runs or keep PASS lines)
- waiter: `until grep -q '^DONE' sim/gates/gates.txt; do sleep 60; done`

## Gates passed
- (none yet)

## Pitfalls
- any sim/board file change re-runs every sim/board gate (fingerprint = the dir's files).
- traces are big: gzip, keep in sim/board/out_* (not committed), delete after use.
