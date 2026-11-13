# gatefast: gate cache, rebase-then-gate, short per-branch variants

## Resume after interruption
1. `cd /home/claude/gatefast && rm -rf sim/*/build`
2. Check sim/gates/*.txt (summaries; cached/PASS lines kept), sim/gates/cache.txt,
   /home/claude/gatecache.txt and `git log -3`.
3. `roms` is a symlink to /home/claude/d32next/roms (untracked; recreate if gone).
4. Restart remaining runs (commands below; they skip PASS gates) and re-arm a
   run_in_background waiter on each.  Never touch /home/claude/d32next/sim.

## Done
- tools/gates.sh: fingerprint cache (sim/gates/cache.txt + shared
  /home/claude/gatecache.txt, flock), NOCACHE=1 / `full force`, header docs,
  area table on short forms; CLAUDE.md Testing (rebase-then-gate, cache).
- Short variants: system dos-short d64-short turbo-d1-short mmuoff-short
  (os9.sh v12b) os9l2-short (os9.sh l2s); board mmu-short (mmus.script)
  turbo-short turbo-d1-short (turbos.script) all-short.
- Cache logic checked on sim/hdmi:all (PASS, then cached, NOCACHE, FAIL not cached).

## Status 13 Nov 21:40: DONE (not merged).  Earlier plan, for reference:
- chain (sim/gates/chain.log): smoke (-> smoke1.txt), smoke again (cached,
  -> smoke2.txt), then the 9 new shorts (sim/gates/gates.txt).
- (b) touch rtl/pia6821.v: units + fingerprints of system/board; revert.
- trace-cost experiment (d64 m64-like run with/without --no-bus/--no-frames).

## Re-run commands
- chain (with X=/home/claude/ref/xroar-build-m9b/src/xroar; export XROAR=$X XMMU=$X XDBG=$X): `setsid nohup sh -c 'sh tools/gates.sh smoke; mv sim/gates/smoke.txt sim/gates/smoke1.txt; sh tools/gates.sh smoke; mv sim/gates/smoke.txt sim/gates/smoke2.txt; GATES="$SHORTS" sh tools/gates.sh' > sim/gates/chain.log 2>&1 &`
  SHORTS='sim/system:dos-short sim/system:d64-short sim/system:turbo-d1-short
  sim/system:mmuoff-short sim/system:os9l2-short sim/board:mmu-short
  sim/board:turbo-short sim/board:turbo-d1-short sim/board:all-short'
  (if interrupted, re-run only the missing steps; summaries skip PASS gates)

## Gates passed
- (a) smoke1 17/17 PASS 3895 s wall; smoke2 17/17 cached, 8 s wall.
- (c) shorts (sim/gates/gates.txt, 2 lanes): system dos-short 812 s,
  d64-short 790, turbo-d1-short 427, mmuoff-short 822, os9l2-short 1469;
  board mmu-short 4172 (full 8092), turbo-short 1654 (full 1633-2218: no gain,
  the cost is boot + menu, ~3 min wall per simulated second).
- board turbo-short/turbo-d1-short dropped (no gain); mmu-short v2: card
  cfg mmu=1, one Enter, shorter BASIC line (typing = 120 ms/char): run 20:50,
  `GATES='sim/board:mmu-short' sh tools/gates.sh`: PASS 3591 s alone on the
  host (1127 frames vs 1280; ~3.2 s wall per board frame: boot + menu
  dominate, 15 min needs a faster board sim).
- (b) pia6821.v comment: vdg/hdmi/sam cached, pia re-ran (57 s); system and
  board fingerprints changed (would re-run); back to cached after revert.
- trace cost (d64 m64, 960 frames): RTL 674 s with bus/frames/events vs 660 s
  without (~2 %); XRoar 6.6 vs 0.7 s; tracediff 11 s: ~4 % in all.

## XRoar reference (13 Nov 17:30)
- Architect asked to rebuild /home/claude/ref/xroar-build with 0001-0009
  (it lacks 0009: no XREF_EXTMEM_SET); writing to ref/ was denied to this
  agent (permission classifier), so it is NOT rebuilt.  Verification runs use
  XROAR=XMMU=XDBG=/home/claude/ref/xroar-build-m9b/src/xroar (env, so it is in
  every fingerprint).  After the rebuild these cache lines simply won't match.

## Pitfalls
- 2 CPUs shared with d32next's runs: J=1 per lane, never two gates.sh in one dir.
- Kill only own PIDs (kill -TERM -- -<pgid>).
