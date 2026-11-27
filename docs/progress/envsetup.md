# envsetup: rebuild the workspace after a reclaim (27 Nov)

## Resume after interruption
1. `cd /home/claude/d32next && rm -rf sim/*/build`
2. Check `sim/gates/smoke.txt` (PASS lines are kept) and `git -C /home/claude/envsetup log -3`.
3. Re-run `sh /home/claude/envsetup/tools/setup-env.sh /home/claude/resources`
   (idempotent) if /home/claude/ref is incomplete, then restart smoke (below)
   with a run_in_background waiter.

## Done
- apt: verilator 5.020, yosys 0.33 (Ubuntu 24.04 = the versions of the gate logs).
- Mac Resources staged (tarball, Mac copy removed) to /home/claude/resources.

- tools/setup-env.sh written and run (idempotent re-run OK); ref + roms laid out.

- smoke run 1: all PASS up to board synth, which FAILed: yosys -m ghdl needs yosys-plugin-ghdl (now installed, in setup-env.sh).
- restore mode tested in scratch: XRoar bus = golden M1 window, debs install (simulated).

## In progress / next
- Snapshot to Mac D32Next/workspace (setup-env.sh snapshot/restore) after smoke DONE; test restore in scratch.
- smoke on master (started 27 Nov ~20:30), then ARCHITECTURE section.

## Re-run
`cd /home/claude/d32next && setsid nohup sh -c 'LANES=1 J=1 sh tools/gates.sh smoke' > sim/gates/smoke.log 2>&1 &`
