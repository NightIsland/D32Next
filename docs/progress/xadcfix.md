# xadcfix - XADC readings never valid on the KS3 (branch xadcfix, worktree /home/claude/xadcfix)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/*.txt (summary files) and `git log --oneline -5`.
3. Restart the runs listed under "Re-run" that are not PASS yet.
4. roms is an untracked symlink: never commit it or .claude/ (`git add` named files only).

## Done
- Root cause + fix + tb DRP model + board xadc scenario (commits f511c67,
  69054e6); docs/ISSUES.md 2026-11-21 section has the UG480 citations.
- make xadc PASS (3 min); with master's helper.v it FAILs like the hardware
  (sim/gates/neg_xadc.log).

## In progress / next
- targeted gates (below) running on 69054e6 (master 6fcbb43), then smoke;
  then yosys delta vs /home/claude/becker/sim/board/build/synth_stat.txt.

## Re-run
- new scenario: `make -C sim/board xadc`
- gates: GATES='sim/board:all-short sim/board:cocoall sim/board:dbg sim/board:becker sim/board:ce-mutant sim/board:mmu-short sim/board:os9-short sim/board:xadc' LANES=1 J=1 setsid nohup sh tools/gates.sh > sim/gates/gates.log 2>&1 &
  then: LANES=1 J=1 setsid nohup sh tools/gates.sh smoke > sim/gates/smoke.log 2>&1 &

## Gates passed (tree 69054e6 on master 6fcbb43)
- board xadc, all-short, ce-mutant, mmu-short, os9-short, cocoall: PASS.
- still running at handback (gates.sh PID 28404): becker, dbg. Then smoke
  and the yosys delta (vs /home/claude/becker/sim/board/build/synth_stat.txt).

## Pitfalls
- 2 cores shared with romsimp (/home/claude/romsimp): J=1, one heavy sim at a time.
- romsimp edits fw/media.c, fw/menu.c ROM page, tools/next: stay out of them.

## Final (Architect, 22 Nov)
All targeted gates PASS (xadc, all-short, ce-mutant, mmu-short, os9-short, cocoall, becker, dbg); smoke PASS 0 FAIL. Yosys: a few LUTs, +13 FF, +3 CARRY4. Rebased on 436c277 (docs-only). Merged.
