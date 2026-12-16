# fixcas: INSTALL.NEX installs FIXCAS.DOT as C:/dot/FIXCAS (branch fixcas from b945991, worktree /home/claude/wt-fixcas)

## Resume after interruption
1. cd /home/claude/wt-fixcas; `roms` is an untracked symlink: never git add it. `git add` named files only. git log -5; read this note.
2. Logs/shots: tools/installer/emu/out/ (git-ignored), never /tmp. `pgrep -a jnext` before a JNext run.
3. Commands: `make -C tools/installer test`; `make -C tools/installer nex [TEST=1]`; walks: tools/installer/emu/README.md (WRITABLE=1).
4. Do not merge, push, tag, or run tools/next/release.sh.

## Design
- Journal core letter T (index 2) = C:/dot: `dir T`, `mv  T FIXCAS` (old/dot/FIXCAS), `add T FIXCAS`; no `old` header for it; C3 shows no line for T.
- main (C5) notes the zip entry of FIXCAS.DOT (dotm[core] = 1+index); steps page (82) extracts it with the one-member command to new/dot/FIXCAS, then install(2). Page 81 unchanged (28 B free).

## Done (16 Dec)
- Code + host tests committed (journal, steps, main, flow Done line, test_journal/test_work/test_flow). Docs/credits/date/spec edited (uncommitted until walks).
- Sizes: release BSS end 0xF104 (stack 3668 B), TEST 0xF4DA (2686 B); page 82 0x1C06; page 81 0x1FE4 (unchanged). NEX 98816 B.
- Walks: emu/out/fixwalk.sh fresh|break (logs emu/out/fixw-*), results below.
- Walks (JNext stub, WRITABLE, TEST build, nomenu.tst, rel-1.2 Dragon zip + rom-all): fresh install: manifest ok, C:/dot/FIXCAS == zip's FIXCAS.DOT, tmp gone, Done shows "FIXCAS is in C:/dot.".
  BREAK-Yes with a user C:/dot/FIXCAS + OTHER (BREAK ~540 frames after the work started, i.e. after the ~285-frame FIXCAS extract): old FIXCAS content back, OTHER kept, no core, tmp gone. emu/out/fixwalk.sh, logs emu/out/fixw-*.
- make test all green (work 136005 checks, journal 1540, flow 1455342).
