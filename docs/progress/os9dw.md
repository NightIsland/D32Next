# os9dw: DriveWire for OS-9 / NitrOS-9 (plan P3 + P4)

Worktree /home/claude/os9dw, branch os9dw (from master 6b2e97d).
Plan: docs/investigations/pi-storage-network.md section 4, 8 (P3, P4).

## Resume after interruption
1. `rm -rf sim/*/build`; `ln -s /home/claude/d32next/roms roms` if missing.
2. Check `sim/gates/*.txt` and `git log -3`; read "In progress" below.
3. Restart the remaining runs (commands below); gate runs skip PASS lines.

## Done
- (nothing yet)

## In progress
- DW server (tools/os9dw/dwserver.py), XRoar harness

## Next
- P3 NitrOS-9 recipes (CoCo1 dw becker, D64 L1, Dragon L2 immunity)
- P4 original OS-9 (Dragon V1.2, V2.0; Tandy L1 V1.00-V2.01)
- gates, docs (plan "As built", GUIDE subsection, ROADMAP)

## Re-run commands
- (to come)

## Gates passed
- (none yet)

## Pitfalls
- pyDriveWire 0.6 is Python 2 only; no python2 here: own server.
