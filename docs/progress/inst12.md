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

- install.txt rewritten (screens 1-9 via REG 127 + LOAD, state in
  C:/tmp/d32inst.dat); package.sh (VERSION.TXT, MANIFEST.TXT), release.sh
  (two zips + INSTALL.BAS beside); test_install.sh host part PASS.

- test_install.sh emu: 8 ZEsarUX scenarios all PASS (tools/next/emu_out/emu.txt,
  keyed by the INSTALL.BAS + script hash).

- Rebased: origin/main still 4518043 (nothing to rebase). Final gates:
  GATES='tools/next:test_install tools/next:emu' sh tools/gates.sh: 0 FAIL.

## In progress
- none: report sent to the Architect, not merged.

- tools/next/Makefile (test_install, emu), gates.sh area row, GUIDE s.1/3.

## Next
- Architect review/merge; hardware checks (report); fw ROM page wording
  is a separate task.

## Re-run commands
- host test: TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas sh tools/next/test_install.sh
- emulator: the same + ` emu` (log: tools/next/emu_out/emu.log of the run)

## Gates passed
- host test PASS; emu 8/8 PASS (before the rebase)

## Pitfalls
- emu.py waits must see text drawn last (footers are drawn first); BREAK
  is trapped only inside the key wait (handlers are local to subroutines).
- COPY prints on the screen whatever stream 2 is: copies come before a CLS.
- Emulator: private copy of /home/claude/chernandezba/bc (do not use the
  shared one); never rebuild /home/claude/ref/xroar-build.
