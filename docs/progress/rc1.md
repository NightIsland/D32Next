# rc1 - v1.0 release candidate 1 package (branch rc1, from master 93518ae)

## Resume after interruption
1. `cd /home/claude/rc1 && rm -rf sim/*/build`
2. Check sim/gates/full.txt (one line per gate) and `git log --oneline -3`.
3. Is the suite still running? `ps -eo pid,args | grep "gates.sh full"`.
   If not and full.txt is incomplete, restart it (restart-safe, skips PASS):
   `setsid nohup sh tools/gates.sh full > sim/gates/full.log 2>&1 < /dev/null &`
   and keep a run_in_background waiter on it (2 h max, re-arm until DONE).
4. Continue from "next" below.

## Done
- Full suite started 15 Nov (from 93518ae tree; no gate reads tools/next,
  so the package work below does not affect it).

## In progress
- Full suite (sim/gates/full.txt, full.log).
- Package: package.sh ROM-less public mode (ROMDIR `none`), release.sh
  (public zip + source zip), RELEASE-NOTES "1.0 RC1", Vivado build steps.

## Next
- Suite green: tag master 93518ae `green-2026-11-<dd>`; update the
  RELEASE-NOTES "full test suite passed" sentence (date, count).
- Build out/ (source zip; SD zip needs the user's bitstreams).

## Re-run commands
- Suite: as step 3.  Package: `sh tools/next/release.sh 1.0-RC1 build out`

## Gates passed
- (pending)

## Pitfalls
- Never ship ROMs/disk images; public package = ROMDIR `none`, RESOURCES=0.
- Only kill PIDs we started (suite PGID 31468).
