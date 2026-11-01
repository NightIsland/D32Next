# Gate tiers: short variants + tools/gates.sh (test-tooling agent, branch gates-short)

## Resume after interruption
1. `cd /home/claude/gates && rm -rf sim/*/build`
2. Check `sim/gates/summary.txt` (PASS lines are kept), `sim/gates/long.txt`
   and `git log -3`.
3. `roms` is a symlink to /home/claude/d32next/roms (untracked; recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.

## Done
- sim/system fmt-short (q10 q12 w), os9-short (seek v12s), media-short
  (dtp), coco-short (boot rsdos); sim/board fmt-short (fmts.script, mkcart
  wtrack ROM as the card's DOS), os9-short (os9s.script, cut 11 s into boot).
- tools/gates.sh; gates_m5h/m6/m7/merge/os9/pkg2.sh deleted; notes updated.

## In progress / next
- Timing of each short variant (sim/gates/t_*.log), then smoke twice
  (interrupt + resume), then the long fmt os9 media coco (system), fmt os9
  (board): GATES=... tools/gates.sh, summary sim/gates/gates.txt.

## Re-run commands
- smoke: `sh tools/gates.sh smoke` (sim/gates/smoke.txt)
- long:  `GATES='sim/system:fmt sim/system:os9 sim/system:media sim/system:coco
  sim/board:fmt sim/board:os9' setsid nohup sh tools/gates.sh > sim/gates/long.log 2>&1 &`
  (sim/gates/gates.txt)

## Gates passed
(see sim/gates/summary.txt)

## Pitfalls
- 2 cores, shared with the m11 agent: J=1 per lane.
- DragonDOS DSKINIT accepts only 40/80 tracks (?PR ERROR otherwise) and
  ignores BREAK; a cut mid Write Track gives different images (XRoar decodes
  the raw track at save): cut between tracks.
- Unit sims (vdg hdmi pia sam) need XROAR unset (it is a source dir there).
- Never commit roms/, disk images, bitstreams.
