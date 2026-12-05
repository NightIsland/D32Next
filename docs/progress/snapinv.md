# snapinv progress (snapshot investigation, docs only)

## Resume after interruption
1. Read this file and `git log --oneline -5` on branch snapinv.
2. Check docs/investigations/snapshots.md: which sections exist.
3. Continue at "Next"; do not redo finished sections. No gates on this branch.

## Done
- Worktree /home/claude/snapinv from origin/main (dcd62a4), roms symlink.

## In progress
- Reading debug-monitor.md, BOARD.md M11, dragon_core.v map, XRoar snapshot.c.

## Next
- Write snapshots.md: inventory, fidelity, format, UI, cost, testing, phases.

## Pitfalls
- Docs only: no rtl/ fw/ changes, no tools/gates.sh (d64fast is gating).
