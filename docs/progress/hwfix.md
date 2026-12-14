# hwfix - installer on real NextZXOS (KS3: checks flicker, ENTER resets) (branch hwfix from f3b0ee0, worktree /home/claude/wt-hwfix)
(The old KS3 "hwfix" note of 20 Nov is in git history: `git show f3b0ee0:docs/progress/hwfix.md`.)

## Resume after interruption
1. `rm -rf sim/*/build`; read this note; `git log --oneline -5`.
2. `roms` is an untracked symlink: never add it. `git add` named files only.
3. Check `pgrep -a jnext` before any JNext run (one instance per card image). Card copy: tools/installer/emu/out/card.img
   (copy of ~/.jnext/sdcard/jnext-sdcard.img + INSTALL.NEX + both zips in /; out/ is git-ignored).
4. Original release build kept in tools/installer/emu/out/orig/ (INSTALL.NEX + map, from f3b0ee0).

## Done
- Worktree and card copy prepared.

## In progress / next
- Reproduce under real NextZXOS (boot card, Browser, INSTALL.NEX), ZRCP/script watch on 0x5B00-0x5BFF and IY.

## Results
(none yet)

## Pitfalls
- JNext --load without --esxdos-stub runs the NEX directly on a warm-start NextZXOS recording (not via the Browser).
