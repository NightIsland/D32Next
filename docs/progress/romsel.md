# romsel: choose any BASIC ROM file from the menu (user decision 14 Nov)

## Resume after interruption
1. `rm -rf sim/*/build` (stale verilator objects after a restart).
2. Check the summary files (sim/gates/gates.txt, sim/gates/smoke.txt) and
   `git log --oneline -5`; read this note's "in progress".
3. Restart only the runs not yet PASS (gates.sh skips PASS lines itself).

## Task
Main-screen "ROMs" row opens a page: Dragon BASIC (16K) / D64 ROMs (IC17+IC18)
/ DOS (8K); CoCo Color BASIC / Extended BASIC / DOS (8K each). Each line:
"default" + right-sized files in ROM_DIR; choice saved, cold reset + reload.
Lower link.ld stack guard 4096 -> 3072 after measuring the high-water.

## Done
- baseline stack high-water (master de113d8): rom12a 832, fmt-short 768 of
  4104 B; link.ld guard 4096 -> 3072 (fw text 33082, stack area 3265 B)
- menu.c ROM page, media.c d64rom1=/d64rom2=, sim/board romsel target +
  romsel.script; rom12a/rom64 scripts updated; BOARD.md, README docs

## In progress
- `cd sim/board && make romsel` (then rom12a rom64)

## Next
- ROADMAP line; rebase on master; gates; smoke

## Re-run commands
- `cd sim/board && make romsel roms` (ROM page + ROM loading)
- `GATES='sim/board:roms sim/board:romsel ...' sh tools/gates.sh`
- `sh tools/gates.sh smoke`

## Gates passed
- (none yet)

## Pitfalls
- Another agent (worktree /home/claude/pin) shares the container: one long
  sim at a time; do not edit os9/os9-short/fmt-short/e2e scripts.
