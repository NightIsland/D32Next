# os9dw: DriveWire for OS-9 / NitrOS-9 (plan P3 + P4)

Worktree /home/claude/os9dw, branch os9dw (from master 6b2e97d).
Plan: docs/investigations/pi-storage-network.md section 4, 8 (P3, P4).

## Resume after interruption
1. `rm -rf sim/*/build`; `ln -s /home/claude/d32next/roms roms` if missing.
2. Check `sim/gates/*.txt` and `git log -3`; read "In progress" below.
3. Restart the remaining runs (commands below); gate runs skip PASS lines.

## Done
- tools/os9dw: dwserver.py (own DW4 server, GPLv3), run.sh (XRoar real
  time + server), dwgen.sh (adds DW to OS9Boot; RBF by hand), os9l1.patch
  (dwio D.Clock hook, rbdw/scdwv D.DWSubAddr check), nitros9.sh (coco1 DW
  boot recipe, dragon-l2), test.sh + Makefile, gates.sh area/full entry.
- all 15 test.sh scenarios PASS in XRoar (17 Nov): n9coco1 n9l2 n9d64 v12
  v20 t100 t101 t200 t201 + 6 -ns. Docs written (plan As built, GUIDE, ROADMAP).

## In progress
- done; reported back (not merged)

## Next
- report back (no merge)

## Re-run commands
- `KEEP=1 setsid nohup sh tools/os9dw/test.sh > tools/os9dw/out/all.out 2>&1 &`
- gate: `GATES='tools/os9dw:short' LANES=1 sh tools/gates.sh`
- smoke: `setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &`

## Gates passed
- tools/os9dw:short PASS (531 s, cdfb17f); smoke PASS (17/17 cached: no
  sim input changed). Branch on master 6b2e97d (no rebase needed).

## Pitfalls
- pyDriveWire 0.6 is Python 2 only; no python2 here: own server.
- XRoar Becker is wall-clock: run rate-limited (1500x fast = timeouts).
- original L1 kernels leave $0C-$0F (D.DWSubAddr) as DragonDOS left it.
- `os9 gen` fragments OS9Boot on full disks: dwgen.sh places it itself.
- keys typed while a COPY runs are lost: 700/840-frame gaps.
- D64 NitrOS-9 L1 from source: built (stage0 + track 34) but hangs after
  "NITROS9 BOOT"; dropped, n9d64 uses NITR09.DSK + dwgen.
