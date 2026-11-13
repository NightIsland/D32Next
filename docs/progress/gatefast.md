# gatefast: gate cache, rebase-then-gate, short per-branch variants

## Resume after interruption
1. `cd /home/claude/gatefast && rm -rf sim/*/build`
2. Check sim/gates/*.txt (summaries; cached/PASS lines kept), sim/gates/cache.txt,
   /home/claude/gatecache.txt and `git log -3`.
3. `roms` is a symlink to /home/claude/d32next/roms (untracked; recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.  Never touch /home/claude/d32next/sim.

## Done
- (nothing yet)

## In progress
- tools/gates.sh fingerprint cache (local + shared), NOCACHE / full force.

## Next
- short variants: board mmu-short turbo-short turbo-d1-short all-short; system
  turbo-d1-short d64-short mmuoff-short os9l2-short dos-short; area table.
- CLAUDE.md "Testing": rebase-then-gate.
- Verify after d32next's smoke is DONE: (a) smoke twice, (b) touch
  rtl/pia6821.v, (c) each new short once; trace-cost experiment.

## Re-run commands
- smoke: `sh tools/gates.sh smoke` (sim/gates/smoke.txt)

## Gates passed
- none yet

## Pitfalls
- 2 CPUs shared with d32next's runs: J=1 per lane, never two gates.sh in one dir.
- Kill only own PIDs (kill -TERM -- -<pgid>).
