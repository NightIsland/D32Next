# rel12 - release 1.2 (branch rel12, worktree /home/claude/wt-rel)

## Resume after interruption
1. Read this note, `git status`, `git log --oneline -5`; roms is an untracked symlink (never add it).
2. `rm -rf sim/*/build` after a container restart. Logs stay in the worktree (rel12-logs/, untracked).
3. Do not merge, push or tag. Report to the user's Architect when done (see the brief below).

## Brief (15 Dec)
Ship INSTALL.NEX beside the two zips (no INSTALL.BAS, no txt2bas); docs for INSTALL.NEX; RELEASE-NOTES
"Changes in 1.2" (1.1 never released); docs/release-1.2-github.md; build with
`sh tools/next/release.sh 1.2 /home/claude/bld-beb4678 /home/claude/rel-1.2`; verify; JNext run; commit pkgsums.h.

## Done
- Done and committed: package.sh/release.sh (INSTALL.NEX, no BAS), install.txt + tools/next/emu.py removed, test_install.sh = package test,
  README/GUIDE/ISSUES, RELEASE-NOTES 1.2, docs/release-1.2-github.md, release built into /home/claude/rel-1.2, pkgsums.h committed.
- Verified: zips (core3 tail 2,000,000 B equal to bld-beb4678, VERSION 1.2, MANIFEST OK, no ROM/INSTALL.BAS), make -C tools/installer test.
- Running: JNext install (TEST build + nomenu.tst; release NEX stops at C1 in the stub: it reports NextZXOS 1.94), output rel12-logs/run2 (untracked).
- To do: check run2 C: (manifest CRCs, tmp gone), final report.
