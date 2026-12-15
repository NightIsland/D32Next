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
- FIXES (uncommitted until verified): jf_hasd (M_GETSETDRV, journal.h/jfile_zxn.c/chooser.c); ui_status redraws cells in place, no
  clear (JNext per-frame check of the status line during the CRC pass: original 31/100 frames damaged + 1 blank, fixed 0/100);
  glyph/text/ui_status clip to row 23 (TEST: ui_over + a white dot at the last pixel); host tests draw every flow view and every
  chooser view through ui_zxn.c on a host array (test_flow.c, test_chooser.c; a deliberate 25-line view proves the detector);
  ui_key: `fresh` (set by ui_draw) ignores keys until all are released.
- Held-ENTER bug REPRODUCED in JNext (ENTER pressed during the checks and held: original skips the intro screen at once; fixed build waits).
- Full Dragon install under real NextZXOS with the first fix build: reached "Done" (Dragon 32/64 1.2 installed), 0 writes to 0x5B00-0x5FFF by our code.
- Sizes (final): .NEX 98816 B both. Release BSS end 0xF065 (was 0xEFC7): stack 3827 B. TEST BSS end 0xF44B (was 0xF382): stack 2829 B
  (the 3072 rule was already broken by 42 B; now 243 B). Real use: during the full Dragon install under real NextZXOS nothing wrote
  below 0xFA00 (jds write rules, PC>=0x8000, frames 1830-40100): stack depth < 1368 B.
- inst2 run (fix2, real NextZXOS, full Dragon install): Done screen reached; key at Done -> NextZXOS "Welcome" screen. That is how a NEX ends
  (crt __Exit pops the loader's stack word at 0xFF58 and rets to 0 = reset); same in the original, not a crash. W5B hits: 0 during the run.
- Real NextZXOS with a second card (jnext --sdcard2 emu/out/d2.img, MBR+FAT16 made with mformat): chooser shows "Switch to D:", D:/ lists: the
  hasd path works too.
- The JNext esxDOS stub answers M_GETSETDRV with an error (no D:), so under the STUB the chooser has no "Switch to D:" and its item numbers
  shift by one (emu/walks-chooser.sh keys/README assume D:); host test_chooser covers D: (fake jf_hasd). Walk scripts not renumbered.
## In progress / next
- walks-choices.sh (17 walks, TEST build): all ran, screens/keys as before. walks-work.sh and walks-chooser.sh not re-run (see above).
- DONE: report to the coordinator. Not merged, not pushed.

## Pitfalls
- JNext --load without --esxdos-stub runs the NEX directly on a warm-start NextZXOS recording (not via the Browser).
