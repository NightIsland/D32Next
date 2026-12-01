# bootcard: boot card detection, installer guided flow, FB cores dropped (v1.1)

## Resume after interruption
1. `cd /home/claude/bootcard; rm -rf sim/*/build; git log --oneline -5; git status`
2. Check sim/gates/*.txt (fw.txt) and sim/board/out/*/log.txt of running tests.
3. Restart remaining runs (commands below); continue at "Next".

## Done
- fw: boot card detection in main.c (scores: preload match 4, core3.bit 2,
  mounts 1; CS1 first, tie CS1); board_vols[].cs writable; console
  "boot card: CS<n> (CS1 a, CS0 b)".
- fw: settings save failure kept in cfg_err, shown on the menu status row.
- fw: footers name Next keys (Bksp/DELETE, Esc/BREAK, Tab/EXTEND); EXTEND
  (membrane 40) = Tab.

## In progress / next
- Task 3 (slow reboot, no ROM): reproduce in romnone with rstbtn.
- board tests: swapped cards, CS0 only, both with the folder.
- installer guided flow; FB cores dropped; docs.

## Re-run commands
- fw tier: FWSCOPE='helper roms' GATES='sim/board:roms' sh tools/gates.sh fw
- installer host test: TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas sh tools/next/test_install.sh

## Gates passed
- (none yet)

## Pitfalls
- helper BRAM: stack must stay >= 3 KiB (link.ld); 3352 B after the fw changes.
- worktree needs the untracked roms -> /home/claude/d32next/roms link.
