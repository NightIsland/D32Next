# Gate tiers: short variants + tools/gates.sh (test-tooling agent, branch gates-short)

## Resume after interruption
1. `cd /home/claude/gates && rm -rf sim/*/build`
2. Check `sim/gates/summary.txt` (PASS lines are kept), `sim/gates/long.txt`
   and `git log -3`.
3. `roms` is a symlink to /home/claude/d32next/roms (untracked; recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.

## Done
- (nothing yet)

## In progress / next
- Short variants: sim/system fmt-short os9-short media-short coco-short,
  sim/board fmt-short os9-short.
- tools/gates.sh (smoke / full / GATES=), delete gates_*.sh, docs.
- Runs: smoke twice (interrupt + resume), then the long fmt os9 media coco
  (system) and fmt os9 (board).

## Re-run commands
(to be filled in)

## Gates passed
(see sim/gates/summary.txt)

## Pitfalls
- 2 cores, shared with the m11 agent: J=1 per lane.
- DragonDOS DSKINIT accepts only 40/80 tracks (?PR ERROR otherwise) and
  ignores BREAK; a cut mid Write Track gives different images (XRoar decodes
  the raw track at save): cut between tracks.
- Unit sims (vdg hdmi pia sam) need XROAR unset (it is a source dir there).
- Never commit roms/, disk images, bitstreams.
