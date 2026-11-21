# xadcfix - XADC readings never valid on the KS3 (branch xadcfix, worktree /home/claude/xadcfix)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/*.txt (summary files) and `git log --oneline -5`.
3. Restart the runs listed under "Re-run" that are not PASS yet.
4. roms is an untracked symlink: never commit it or .claude/ (`git add` named files only).

## Done
- Branch from master 6fcbb43; investigation (UG480 v1.9) started.

## In progress / next
- helper.v DRP reader (start after por, timeout + re-issue, refresh gap),
  XADC RESET = por (ks3_board -> ks3_top); tb.cpp DRP model (--xadc <drops>);
  sim/board xadc target + xadc.script (menu row 1, monitor io row 17).

## Re-run
- new scenario: `make -C sim/board xadc`
- gates: GATES='sim/board:all-short sim/board:cocoall sim/board:dbg sim/board:becker sim/board:ce-mutant sim/board:mmu-short sim/board:os9-short sim/board:xadc' LANES=1 J=1 sh tools/gates.sh
  then: LANES=1 sh tools/gates.sh smoke

## Gates passed
- (none yet)

## Pitfalls
- 2 cores shared with romsimp (/home/claude/romsimp): J=1, one heavy sim at a time.
- romsimp edits fw/media.c, fw/menu.c ROM page, tools/next: stay out of them.
