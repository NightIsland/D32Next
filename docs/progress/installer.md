# installer: NextBASIC installer for the KS3 package (branch installer)

## Resume after interruption
1. `cd /home/claude/installer; git log --oneline -5; git status`
2. After a container restart: `rm -rf sim/*/build`; check sim/gates/*.txt.
3. Read the sections below; continue at "Next".

## Done
- Research (sources in the final report): NextBASIC file commands; firmware
  facts (home card = first of CS0/CS1 with machines/<dragon|coco>/; fb
  builds use machines/dragon|coco for ROMs + d32next.cfg; rom= may be
  "<vol>:/path", 39 chars; the ROM page picks ROMs from either card).
- tools/next/install.txt (NextBASIC source); package.sh writes
  OUTDIR/INSTALL.TXT (+ DATA lines from the tree) and INSTALL.BAS (txt2bas
  1.22.3, MIT: TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas);
  release.sh requires INSTALL.BAS. Main menu 1 install / 2 ROMs / 3 tidy /
  0 quit (coordinator, 21 Nov); 1 runs 2 and 3 at its end (same code).
- tools/next/test_install.sh (host test): PASS.
- GUIDE section 3 (installer, by hand, one-card rule), sections 1, 2, 16;
  RELEASE-NOTES.
- Emulator: ZEsarUX (GPL, github chernandezba/zesarux, its bundled
  NextZXOS 2.06H tbblue.mmc) built in /home/claude/chernandezba/zesarux;
  harness in /home/claude/chernandezba/emu (prep.sh, runae.sh AE.txt,
  auto.py WAIT=KEYS...); package from /home/claude/chernandezba/pkg/mk.sh.
  card0 = C: (distro), card1 = D: (package at root + D:/roms fake ROMs).

- Emulator results (two cards, package on D: root, fake ROMs in D:/roms):
  install 3 of 4 cores (C:/machines/dragon byte-identical to the package),
  ROM copy dragon + coco incl. d32next.cfg and the replace questions
  (y / n / Enter = keep), tidy: rename to .old, leave, delete (CD +
  ERASE "*.*" + RMDIR), not-on-C: folders left alone. NextZXOS's own
  .txt2bas turns INSTALL.TXT into a file byte-identical to INSTALL.BAS
  (so it parses on the Next).

- Gates (at c4c9bd6, master a215675 unchanged): tools/next/test_install.sh
  PASS; smoke PASS (LANES=1: 0 FAIL, 12 cached; board lint, lint-coco,
  synth, depth, fmt-short ran, since sim/board's inputs include tools/next/).
  The worktree needs the untracked roms -> /home/claude/d32next/roms link.

## Next
- Done; report to the coordinator. Not merged.

## Pitfalls
- NextZXOS 2.06H: MOVE "D:/a" TO "D:/b" = "No rename between drives";
  CD there first, then MOVE "a" TO "b" (renames folders too).
- COPY overwrites silently; COPY onto itself = "In use" (file kept).
- ZEsarUX: sometimes interrupts stay off after copies, so PAUSE/INPUT hang
  at PC 0db5 (IFF--), and the first key typed into an INPUT is often lost.
  The program reads keys with INKEY$ (no PAUSE; a BEEP before INPUT did
  not help, removed); auto.py forces IFF1/2 on. Real Next: to be confirmed.
- auto.py steps are WAIT|KEYS (the wait text must be in the last 3 lines).
- remy's txt2bas -t barely validates; the real check is NextZXOS itself.
- Firmware warning "found on both cards": ~56 bytes (measured in a scratch
  build), helper RAM is full: not done (brief: no firmware changes).
