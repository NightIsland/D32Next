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
- Coordinator 2nd message (spacing "barely changed"): measured on the shots: every view already had a blank row after the title and
  before the first item/body (rows e.g. 3a [0,1,_,3..], quit [0,_,2,3], ch-size [0,1,_,3]); the rule is in ui_draw (row = title + 1,
  body + 1, footer row 23 with row 22 blank). Added test_ui.h (gapcheck in test_flow + test_chooser, with block glyphs): blank after the
  title, before the menu, between body and menu, row 22; a mutation (no gap after title) fails 81370 checks. 0 views lost a gap.
- Sizes: release .NEX 98816 B, BSS end 0xF17F (was 0xF065): stack 3545 B; TEST .NEX 98816, BSS end 0xF565 (was 0xF44B): stack 2547 B.
- C:/tmp walks (JNext stub, writable C:): real Dragon install: before build leaves empty C:/tmp, after build: tmp gone;
  C3 after a crash: fixture unfinished-tmp (tmp record first) -> core restored, tmp gone; fixture unfinished (no record) -> tmp kept.
- Real NextZXOS full install: not run (hwfix's emu/out/real.sh and w6.jds are not in this container).
- Contact sheets: emu/out/space-sheet.png (after), space-sheet-before.png; shots emu/shots/26-space-{before,after}-*.png (34 each).
