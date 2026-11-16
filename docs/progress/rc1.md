# rc1 - v1.0 release candidate 1 package (branch rc1, from master 93518ae)

## Resume after interruption
1. `cd /home/claude/rc1 && rm -rf sim/*/build` (roms -> /home/claude/d32next/roms
   symlink is set up by the user: untracked, never commit it).
2. Check sim/gates/full.txt (one line per gate) and `git log --oneline -3`.
3. Is the suite still running? `ps -eo pid,args | grep "gates.sh full"`.
   If not and full.txt is incomplete, restart it (restart-safe, skips PASS):
   `setsid nohup sh tools/gates.sh full > sim/gates/full.log 2>&1 < /dev/null &`
   and keep a run_in_background waiter on it (2 h max, re-arm until DONE).
4. Continue from "next" below.

## Done
- 15 Nov: first suite start failed (no roms/ link); user made the link.
- 16 Nov ~00:00: full suite restarted (PGID 13660) on the 93518ae tree.
- c75c3bf: package.sh ROMDIR `none` (public, RESOURCES=0); tools/next/release.sh
  (KS3 zip + source zip w/o sim/golden/d32_boot bus/events/frames/last_frame
  and docs/archive chat-*/emails/agent-reports); README "Building the
  bitstreams"; RELEASE-NOTES 1.0 RC1 + Source; Woolham name removed (user,
  until after 5 Dec); GUIDE: fb uses machines/dragon|coco ROMs. Tools/docs
  only: no gate reads tools/next, README or docs.
- Tested release.sh with dummy bitstreams (scratchpad): no *.rom, no resource=.

## In progress
- Full suite (sim/gates/full.txt, full.log).
- **board rec FAIL** (16 Nov, 93518ae tree; last PASS bb9ccd3 15 Nov): CLOAD
  of REC.CAS: the second motor-on (after the namefile) is 1600 ticks later
  than XRoar's (gap 43024 vs 41424) = an IRQ in the gap: the CLOAD's frame
  phase differs (board motor-on 8528 ticks after FS, XRoar 124864; board
  m_tick = tapelog tick - 649963, from the boot motor pulse 650987 vs XRoar
  1024).  Harness, like fmt (8 Nov): rec.script's CLOAD is sleep-timed and
  tidy's fw changes moved it.  Fix after the suite: `tick N` before
  `type CLOAD"A"|`; run 1 N1 = 190937552 + 2*284544 = 191506640, measure
  motor-on T1 (m_tick), then N2 = N1 + ((124864 - T1) mod 284544).
  Run alone: `cd sim/board && make rec` (only after the suite is DONE).
- **board turbo-d1 FAIL** (last PASS 8ce77c2 14 Nov; since then M10.2c,
  M10.3, M10 timing RTL and tidy fw): turbo.script's final 1x RUN printed
  "T 19", want "T 18" (board turbo, same script: T 18).  The 1x loop is ~55-56
  frames, right at INT((TIMER+1)/3)'s 55|56 boundary, and RUN is typed at a
  board-clock time after the 16x part (which differs per build), so the frame
  phase decides.  Check: `tick N` before the 1x `type RUN|` in both builds; same
  T in both = harness (pin it), different = a DEAD1 1x bug (bisect).
- Results: rec PASS with `tick 191506640` (motor-on phase 67056, not XRoar's
  124864); now trying the exact phase `tick 191564448` (out/exp-rec2.log).
  turbo pinned `tick 180000000`: turbo T 18, turbo-d1 T 19 at the SAME machine
  tick = not harness: the DEAD1 build is slower at 1x after 16x (DEAD1 is not
  a release build).  Bisect: 8ce77c2 tree in sim/board/out/bis/8ce77c2 (git
  archive + pinned turbo.script), make turbo-d1 there; candidates be0a0ee,
  561da19 (posted writes), f49932c (M10.3).
- 2cc9456: rec + turbo pins committed (rec exact-phase run PASS too; phase
  isn't linear in the pin, both pins pass).  Bisect: 8ce77c2 + pinned
  turbo.script turbo-d1 = T 19 as well, so DEAD1's slower 1x is OLD (14 Nov
  PASS was phase luck), not a regression; DEAD1 is not a release build.
  Left FAILing (pinning it to pass would hide it): user decides.
- Next after the suite: GATES='sim/board:rec sim/board:turbo' sh tools/gates.sh
  (records the pinned scripts), rm -rf sim/board/out/bis.
- Earlier (board lane done; uncommitted pins in rec.script
  `tick 191506640` and turbo.script `tick 180000000`; `make J=1 rec turbo-d1
  turbo` in sim/board, logs sim/board/out/exp-*.log).

## Next
- Suite green: `git tag green-2026-11-<dd> 93518ae`; RELEASE-NOTES "The full
  test suite passed on <date> (<n> tests)"; commit; then
  `sh tools/next/release.sh 1.0-RC1 none out` (source zip; the KS3 zip needs
  the user's bitstreams in build/).

## Status 16 Nov 20:15: DONE
- Tag green-2026-11-16 on cf45fe6.  out/D32Next-1.0-RC1-src.zip (core-cf45fe6/,
  289 files; no *.rom/disk/trace files, no ROM byte runs).  KS3 SD zip: after
  the user's Vivado builds, `sh tools/next/release.sh 1.0-RC1 build out`.

## Gates passed
- Full suite (16 Nov, 69332 s): 47 PASS, 2 FAIL (board rec: fixed by the pin,
  re-gated PASS with turbo in sim/gates/gates.txt; board turbo-d1: known
  failure, user 16 Nov: ship RC1 with it).  RELEASE-NOTES: 48 of 49.

## Pitfalls
- Never ship ROMs/disk images (TEST.DSK is ours: shipped, user 15 Nov).
- fb cores read ROMs/settings from machines/dragon|coco (fw/media.h ROM_DIR).
- Only kill PIDs we started (suite PGID 13660).
- tools/next IS in the board gates' fingerprint (tools/helper/mkcards.py names
  tools/next/mkcas.py, so all of tools/next is hashed): don't edit tools/next
  while the suite runs ("inputs changed: not cached"; the PASS is still valid,
  the gates do not run package.sh/release.sh).
