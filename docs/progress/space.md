# space - blank lines on every screen + remove C:/tmp when this run made it (branch space from c2478b7, worktree /home/claude/wt-space)

## Resume after interruption
1. `rm -rf sim/*/build`; read this note; `git log --oneline -5`; `pgrep -a jnext` (one JNext per card image).
2. `roms` is an untracked symlink: never add it. `git add` named files only. Logs/shots work dir: tools/installer/emu/out/ (git-ignored).
3. Baseline TEST build (before the change): tools/installer/emu/out/before/INSTALL.NEX (+ .map), BSS end 0xF44B (TEST).
4. Commands: `make -C tools/installer test`; `make -C tools/installer nex [TEST=1]`; walks: emu/run.sh, emu/walks-*.sh.

## Plan
A. C:/tmp: journal `tmp` record (first record) written when j_begin created C:/tmp; j_finish / j_recover rmdir C:/tmp (non-empty: kept).
B. Spacing: one rule in ui_draw/text; spec "Rules for every screen" + mockups.
C. Shots 26-space-* before/after, contact sheet emu/out/space-sheet.png.
D. make test, release + TEST builds, walks, full Dragon install under real NextZXOS (if emu/out/real.sh from hwfix exists).

## Done
(nothing yet)

## Results
- A done (not yet walked): journal.c `tmp` record + drop(); test_journal / test_work cases pass (journal 1253, work 44514 checks).
