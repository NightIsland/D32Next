# inst12: the 1.2 installer (docs/investigations/installer-1.2.md)

## Resume after interruption
1. `cd /home/claude/inst12; rm -rf sim/*/build; git log --oneline -5; git status`
2. Check sim/gates/*.txt and the last commit; restart remaining runs below.
3. Read this note; continue at "Next". Don't redo finished work.

## Done
- (start) worktree from main 4518043.
- Open checks done, findings in the spec (Open checks: Findings).
- tools/next/emu.py: private ZEsarUX driver (port 10712, cards in
  tools/next/emu_out/, ignored).

## In progress
- install.txt rewrite (screens via REG 127 + fresh LOAD).

## Next
- install.txt rewrite, package.sh/release.sh (two zips, MANIFEST, VERSION),
  test_install.sh, ZEsarUX scripted runs, gates.sh area row.

## Re-run commands
- host test: TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas sh tools/next/test_install.sh

## Gates passed
- none yet

## Pitfalls
- Emulator: private copy of /home/claude/chernandezba/bc (do not use the
  shared one); never rebuild /home/claude/ref/xroar-build.
