# inst9: C3 real + the journal module (branch inst9, from main beb4678)

## Resume after interruption
1. cd /home/claude/wt-inst9; `roms` is an untracked symlink: never git add it. git log -3; read this note.
2. Tools: z88dk /home/claude/ref/z88dk (Makefile sets ZCCCFG/PATH). Host test: `make -C tools/installer test`; nex: `make -C tools/installer nex [TEST=1]`.
3. Re-run what is listed under "Next".

## Done
- (start) spec: "Journal format" under Screen 4 in docs/investigations/installer-c.md (20-byte records, write-ahead).

## Next
- journal.c/h, jfile_zxn.c, test_journal.c, flow.c jver, main.c C3, Makefile; nex size/BSS; walks.

## Pitfalls
- JNext and /home/claude/inst-pkg (test zips, fixtures) were gone after the restart (checked): walks may not be possible.
