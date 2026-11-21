# installer: NextBASIC installer for the KS3 package (branch installer)

## Resume after interruption
1. `cd /home/claude/installer; git log --oneline -5; git status`
2. After a container restart: `rm -rf sim/*/build`; check sim/gates/*.txt.
3. Read the sections below; continue at "Next".

## Done
- Research: NextBASIC file commands (sources in the final report), firmware
  facts (home card = first of CS0/CS1 with machines/<dragon|coco>/; fb builds
  use machines/dragon|coco for ROMs + d32next.cfg; rom= may be "<vol>:/path"
  up to 39 chars; ROM page of the menu picks ROMs from either card).
- Design: main menu 1 install / 2 copy ROMs / 3 tidy other card / 0 quit
  (coordinator, 21 Nov); install offers 2 and 3 at its end (same code).

## In progress
- tools/next/install/install.txt template; package.sh writes INSTALL.TXT
  (+ INSTALL.BAS via txt2bas 1.22.3, MIT, if on PATH).

## Next
- host test, docs (GUIDE, RELEASE-NOTES, package README), gates (smoke).

## Pitfalls
- ZEsarUX clone at /home/claude/chernandezba/zesarux (emulator test attempt).
