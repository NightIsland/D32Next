# Merge m7 + os9 into merge-m7-os9 (integration agent)

## Resume after interruption
1. `cd /home/claude/merge && rm -rf sim/*/build`
2. Check `sim/gates/summary.txt` (PASS lines are kept) and `git log -3`.
3. `roms` is a symlink to /home/claude/d32next/roms (untracked; recreate if gone).
4. Restart remaining runs: `setsid nohup sh tools/gates_merge.sh > sim/gates/run.log 2>&1 &`
   (skips PASS gates; a FAIL line is retried: delete it first, or leave it).

## Done
- master 15bd971 + m7 061b989 (d2aa480), then `git merge os9` (3bb0924).
- Conflicts: sim/{board,system}/Makefile (.PHONY/clean union, coco + os9
  targets both kept); docs/ISSUES.md (M7 and M9.1 sections both kept);
  tools/tracediff (os9 frame-at-a-time streaming + m7 frame size from the
  events, --lines, LINE-event hazard placement); ROADMAP did not conflict.
- rtl/wd2797.v auto-merged: os9 T11 -> v1 / t13 in one clk (no RSDOS gating,
  so it applies to RS-DOS too); m7 RSDOS paths unchanged.
- rom64.script: identical on both sides (84F68BF9 / E6F290DA).

- $D32_REF/xroar-build rebuilt with 0001-0007 (old binary kept as
  $D32_REF/xroar-build-pre-merge.bin).  Dragon 32 (300 fr, PMODE4) and CoCo
  NTSC warm (soft reset): bus.txt and frames.bin byte-identical to the old
  binary; events differ only by 6 added "HAZARD gm0" tags (Dragon).
- tracediff check on those traces (40 flipped bytes, truncated dump): merged
  output == m7's on both; == os9's on Dragon (bar m7's "Dragon:" wording).

## In progress / next
- Full gates: tools/gates_merge.sh, LANES=2 (default), started 1 Nov ~08:40.
- Then ROADMAP (M7 done in sim, Vivado pending; M9.1 done), report.

## Gates passed
(see sim/gates/summary.txt)

## Pitfalls
- 2 cores only: LANES=2 with J=1 each, no other heavy job meanwhile.
- Unit sims (vdg hdmi pia sam) need XROAR unset (it is a source dir there).
- Never commit roms/, disk images, bitstreams.
