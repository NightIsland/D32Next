# tmgtest: Stewart Orchard's tmgtest v1.3 (PAL Dragon video timing) vs XRoar

## Resume after interruption
1. `cd /home/claude/tmgtest && rm -rf sim/*/build`
2. Check sim/gates/*.txt (summaries), `git log -3`, this note.
3. `roms` is an untracked symlink to /home/claude/d32next/roms (recreate if gone).
4. Restart remaining runs (commands below); re-arm a run_in_background waiter.
   One heavy sim at a time (2 cores shared with /home/claude/becker), J=1.

## Done
- tools/cart/mkcart.py `bin IN.bin OUT.rom`: plain cart (EXEC 49152) that
  copies a DragonDOS binary to its load address and jumps to it (tmgtest
  .bin from /home/claude/ref/tmgtest/tmgtest_v1_3, never committed).
- asm6809 is not reachable here (6809.org.uk / Debian blocked by the proxy):
  the shipped .bin (Orchard's own asm6809 2.3.1 build) is used.
- Key flow checked on XRoar: EXEC 49152 at 66, menu digit, a space per page.

- First full run (D32 + D64): identical to XRoar up to frame 403, then a
  key release at the very tick of an $FF00 read (FS rise) was seen late by
  the core (known 5-clk keyboard latency, dragon_core.v).  Fix in
  sim/system/tb.cpp only: scripted keys applied 6 ticks before the FS rise
  (VDG pos 906 of scanline 261), KEYS event still logged at the rise.

## In progress / next
- sim/system `tmgtest` target (D32 + D64, all 61 pages) and `tmgtest-short`.
- board model run (HDMI, FB if cheap); gates.sh rows; docs.

## Commands
- `cd sim/system && make tmgtest J=1`  (short: `make tmgtest-short`)

## Gates passed
(none yet)

## Pitfalls
- Typed keys take 6 frames each (hold 3 + gap 3): EXEC 49152\n ends ~frame 132.
