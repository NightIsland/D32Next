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

## Status (6 Nov): DONE
- Short variants timed alone (sim/gates/t_*.log, PASS; machine shared with
  m11, so ~2x slow): system fmt-short 502 s (q10 q12 w), os9-short 1872 s;
  board fmt-short 1843 s, os9-short 1658 s.  q12 then dropped (smoke budget).
- smoke run: started 22:08, killed 22:22 after 5 PASS (restart test),
  resumed 22:23, DONE 23:09: 15/15 PASS (sim/gates/smoke.txt; ~60 min wall
  with m11 sims on the same 2 cores).  Units then moved to lane A (balance).
- Long runs started 23:09 (GATES=..., sim/gates/gates.txt, long.log): board
  fmt PASS 11278 s, board os9 PASS 5272 s, system fmt PASS 17590 s, system
  os9 PASS 6089 s (all loaded by m11); container restart during media.
  Resumed 6 Nov 20:45 (long2.log): media PASS 2145 s, coco PASS 2074 s,
  DONE 0 FAIL.  All six long gates unchanged and green.  Branch done.

## Re-run commands
- smoke: `sh tools/gates.sh smoke` (sim/gates/smoke.txt)
- long:  `GATES='sim/system:fmt sim/system:os9 sim/system:media sim/system:coco
  sim/board:fmt sim/board:os9' setsid nohup sh tools/gates.sh > sim/gates/long.log 2>&1 &`
  (sim/gates/gates.txt)

## Gates passed
smoke: all 15 PASS (1 Nov).  Long: see sim/gates/gates.txt.

## Pitfalls
- 2 cores, shared with the m11 agent: J=1 per lane.
- DragonDOS DSKINIT accepts only 40/80 tracks (?PR ERROR otherwise) and
  ignores BREAK; a cut mid Write Track gives different images (XRoar decodes
  the raw track at save): cut between tracks.
- Unit sims (vdg hdmi pia sam) need XROAR unset (it is a source dir there).
- Interrupting: kill -TERM -- -<pgid of gates.sh>; `pgrep -f` also matches
  the calling shell's own command line.  out_os9/<scenario>.log PASS lines
  are reused by make os9 (rm -rf sim/system/out_os9 before a fresh run).
- Never commit roms/, disk images, bitstreams.
