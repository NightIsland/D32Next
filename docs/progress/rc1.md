# rc1 - v1.0 release candidate 1 package (branch rc1, from master 93518ae)

## Resume after interruption
1. `cd /home/claude/rc1 && rm -rf sim/*/build` (roms -> /home/claude/d32next/roms
   symlink was set up by the user: untracked, never commit it).
2. Check sim/gates/full.txt and gates.txt, and `git log --oneline -3`.
3. Nothing is running; the work below is DONE.  Only the KS3 SD zip is left,
   and it needs the user's bitstreams.

## Done (16 Nov)
- c75c3bf: package.sh ROMDIR `none` = public (no ROMs, RESOURCES=0);
  tools/next/release.sh (KS3 SD zip + source zip as core-<hash>/ without
  sim/golden/d32_boot bus/events/frames/last_frame and docs/archive
  chat-*/emails/agent-reports); README "Building the bitstreams" (Vivado GUI
  steps); RELEASE-NOTES 1.0 RC1 + Source section; Steve Woolham's name removed
  (user, until after 5 Dec); GUIDE: fb cores use machines/dragon|coco ROMs.
- Full suite (69332 s): 47 PASS, 2 FAIL.  board rec = harness (CLOAD frame
  phase moved by fw timing; IRQ in the namefile/data gap): 2cc9456 pins rec's
  CLOAD and turbo's 1x RUN to machine ticks; re-gated rec + turbo PASS.
  board turbo-d1 = known failure (user 16 Nov): DEAD1 is slower at 1x after
  16x (pinned: T 19 vs T 18), same at 8ce77c2, so old; in ROADMAP (77827f4).
- cf45fe6: RELEASE-NOTES "48 of 49"; tag green-2026-11-16 (annotated, names
  turbo-d1).  out/D32Next-1.0-RC1-src.zip (core-cf45fe6/, 289 files; no
  *.rom/disk/trace files, no ROM byte runs found).

## Next (user)
- Vivado builds per README; then `sh tools/next/release.sh 1.0-RC1 build out`.

## Re-run commands
- Targeted: `GATES='sim/board:rec sim/board:turbo' sh tools/gates.sh`
- Suite: `setsid nohup sh tools/gates.sh full > sim/gates/full.log 2>&1 &`

## Pitfalls
- Never ship ROMs/disk images (TEST.DSK is ours: shipped, user 15 Nov).
- fb cores read ROMs/settings from machines/dragon|coco (fw/media.h ROM_DIR).
- tools/next is in the board gates' fingerprint (mkcards.py names
  tools/next/mkcas.py): editing it during a run gives "not cached" PASSes.
- Board scripts with sleep-timed typing are phase-sensitive: pin with `tick`.
