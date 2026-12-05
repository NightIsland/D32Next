# snapinv progress (snapshot investigation, docs only)

## Resume after interruption
1. Read this file and `git log --oneline -5` on branch snapinv.
2. Check docs/investigations/snapshots.md: which sections exist.
3. Continue at "Next"; do not redo finished sections. No gates on this branch.

## Done
- Worktree /home/claude/snapinv from origin/main (dcd62a4), roms symlink.

- Read: debug-monitor.md, BOARD.md M11, dragon_core.v (map, MMU, turbo,
  misc flops), reg lists of sam/pia/vdg/wd2797/cas_player/cas_fast/mc6809i,
  XRoar 1.13.1 snapshot.c/serialise.c/part ser structs (= 1.12.1's).
- Decision: state chain (shift) + snap-safe stop (vblank, FDC quiet, tape
  motor off, 1x); own chunked format; XRoar via host converter.

- docs/investigations/snapshots.md written (all 7 sections).

## In progress
- Nothing; report to the caller. Branch not merged (by brief).

## Next
- Architect/user decide: questions in snapshots.md section 7.

## Pitfalls
- Docs only: no rtl/ fw/ changes, no tools/gates.sh (d64fast is gating).
