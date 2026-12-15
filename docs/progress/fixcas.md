# fixcas: INSTALL.NEX installs FIXCAS.DOT as C:/dot/FIXCAS (branch fixcas from b945991, worktree /home/claude/wt-fixcas)

## Resume after interruption
1. cd /home/claude/wt-fixcas; `roms` is an untracked symlink: never git add it. `git add` named files only. git log -5; read this note.
2. Logs/shots: tools/installer/emu/out/ (git-ignored), never /tmp. `pgrep -a jnext` before a JNext run.
3. Commands: `make -C tools/installer test`; `make -C tools/installer nex [TEST=1]`; walks: tools/installer/emu/README.md (WRITABLE=1).
4. Do not merge, push, tag, or run tools/next/release.sh.

## Design
- Journal core letter T (index 2) = C:/dot: `dir T` (C:/dot made), `mv  T FIXCAS` (old/dot/FIXCAS), `add T FIXCAS`.
- unzip page: the first unpacked core's zip also extracts top-level FIXCAS.DOT to new/dot/FIXCAS; steps page: install(2) after that core's install.

## Done
(nothing yet)
