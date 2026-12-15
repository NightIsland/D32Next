# hwfix - installer on real NextZXOS (KS3: checks flicker, ENTER resets) (branch hwfix from f3b0ee0, worktree /home/claude/wt-hwfix)
(The old KS3 "hwfix" note of 20 Nov is in git history: `git show f3b0ee0:docs/progress/hwfix.md`.)

## Resume after interruption
1. `rm -rf sim/*/build`; read this note; `git log --oneline -5`.
2. `roms` is an untracked symlink: never add it. `git add` named files only.
3. Check `pgrep -a jnext` before any JNext run (one instance per card image). Card copy: tools/installer/emu/out/card.img
   (copy of ~/.jnext/sdcard/jnext-sdcard.img + INSTALL.NEX + both zips in /; out/ is git-ignored).
4. Original release build kept in tools/installer/emu/out/orig/ (INSTALL.NEX + map, from f3b0ee0).

## Done / findings (real NextZXOS 2.10a in JNext 1.5.0, card copy emu/out/card.img; scripts in emu/out/: real.sh, w6.jds walk, zrt.py ZRCP client)
- JNext runs INSTALL.NEX from the real Browser (keys: space, enter, 11 downs, enter). The walk reproduces the checks and screens.
- BUG 2 REPRODUCED: ENTER on the "Dragon ROM files" screen (item 1) -> NextZXOS "Welcome" screen = crash/reset.
  Cause: chooser.c ch_open probes drive D: with esx_f_opendir("D:/"); with no D: mapped NextZXOS's F_OPENDIR returns into
  our work-page data (PC=6cb0, a NOP slide to 0000; stack at the crash held 5c3a,6cb0). opendir("C:/zzzzz") (no such folder) is fine.
  Fix: probe with M_GETSETDRV (rst 8 / $89; set D:, carry = no D:, restore): chooser opens, no crash (exp3).
- Hypotheses DISPROVED under real NextZXOS: 0x5B00-0x5FFF is never written by our code (jds `on write` rule, 0 hits with PC>=0x8000;
  ROM writes there only before/after the checks); IFF stays 0 (DI) all through the run, IY stays 5c3a, so the IM1 ISR never runs
  while our code runs; our code never touches IY (code has only di at start, im 1 + ei at __Exit). startup=31 = DI at start, EI at exit.
- BUG 1 (flicker) so far: ui_status() clears the 8 pixel rows of the status line and redraws glyph by glyph on every 2 KiB read
  (PC samples in JNext during the CRC pass: ~1/3 of the time in ui_status/text/glyph, ~1/3 crc, rest esx). The line is half-drawn
  in many frames (JNext shots at frame boundaries show "Packages: che_"): visible flicker. To fix: draw only changed cells / only when percent changes.
## In progress / next
- Apply M_GETSETDRV fix (done in chooser.c, uncommitted), fix ui_status flicker, clip rows, host test for views <= 24 rows,
  re-walk under real NextZXOS (full Dragon install), stub walks, make test, sizes.
## Pitfalls
- JNext --load without --esxdos-stub runs the NEX directly on a warm-start NextZXOS recording (not via the Browser).
