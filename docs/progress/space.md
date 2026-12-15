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
- B done: spacing = leading/trailing "\n" in flow.c texts (checks groups, 2n, 5), item heading "\n" (3c groups, Done; chooser entries), ui_draw TEST check row<=22 (blank row above footer). No view had to drop a gap (host tests pass). Work screen list kept together (tick rows 2+wline).
- Coordinator 15 Dec: bare "v" = stub scenario (di=/ci= leave instver empty) AND a real bug: empty/non-numeric VERSION.TXT gave "v" and I_SAME_OK. Fixed main.c (non-digit -> "1.1") + flow_init guard (instver "" -> "1.1"), host test in test_flow.c; walks use real fixtures (inst-11-11, inst-99-none) for update/newer/3b.
- Shots: emu/walks-space.sh before|after [PATTERN] (REAL=1 for chooser/work/real fixtures), emu/sheet.py; builds in emu/out/{before,after}/INSTALL.NEX.
## Results
- make test: all pass (flow 1280972, journal 1253, work 44514, chooser 508).
