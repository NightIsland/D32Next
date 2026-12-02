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

- sim/board bootcard target (4 runs: swapped cards, CS0 only, both with
  the folder, save failure + long RESET with no ROM): PASS (23 min).
- Task 3: not reproduced in sim (bootcard run 4: reboot answered at once).
- Installer: guided flow, LOAD restart between steps (REG 127 = step;
  D32INST.TMP holds the ROM folders); emulator runs passed (see Pitfalls).
- release.sh/package.sh: no fb folders.

## In progress / next
- docs (GUIDE, README, BOARD, RELEASE-NOTES, ISSUES); rebase on d64fast when
  the coordinator says it is merged, then the final gates.

## Re-run commands
- fw tier: FWSCOPE='helper roms' GATES='sim/board:roms' sh tools/gates.sh fw
- installer host test: TXT2BAS=/home/claude/ref/tools/txt2bas/node_modules/.bin/txt2bas sh tools/next/test_install.sh

## Gates passed
- pre-run (before rebase): bootcard PASS 1387 s; helper FAIL: expected
  until the rebase on d64fast (tf_cfg ce_excl, 9aa704a); roms PASS 7834 s (02:00 London, tree 2312d05 + docs). Rebased on origin/main ef5987a (tf_cfg ce_excl only; d64fast not in v1.1) at 01:56; final gates (restarted after the 02:00 container restart): helper PASS 259 s, bootcard PASS 791 s, roms PASS 4284 s; DONE 5077 s wall, 0 FAIL. Done; report sent, not merged.

## Pitfalls
- Emulator: /home/claude/chernandezba/bc (start.sh with --enable-mmc-2,
  drv.py steps w:/k:/e/o, reset.sh rebuilds the package and starts the
  installer). NextZXOS 2.10a there: a later GO TO/RETURN/RESTORE went astray
  ("No DEFPROC, 8512:1") after trapped errors, typed INPUT or READs, so each
  step starts from a fresh LOAD; no FOR loop is left early; no number in DATA.
- tools/gates.sh is read by the running sh: never edit it during a run (the committed version is newer: `git checkout tools/gates.sh` after the run).
- helper BRAM: stack must stay >= 3 KiB (link.ld); 3352 B after the fw changes.
- worktree needs the untracked roms -> /home/claude/d32next/roms link.
