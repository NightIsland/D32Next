# M5d agent progress (machine ROMs from the SD card) — branch m5d

Worktree /home/claude/m5d (from master 906e4eb). Don't touch /home/claude/d32next
(frozen: tag friday-cp2). Merge only after the first hardware test (31 Oct).
Gates need `D32_REF=/home/claude/ref`. roms/ is a symlink to /home/claude/d32next/roms.

## Design (docs/MEDIA.md M5d, docs/ISSUES.md M5d)
- ks3_board: after the power-on load the core is held (`hold`) until the
  helper releases it (ROM register), it traps, or 2^27 clks.  The helper reads
  the loaded BASIC CRC (ROMCRC) first thing: a known one -> release within the
  loader's 1023-clk reset tail (boot identical to before).
- media_init: rom=/dos= from d32next.cfg (defaults d32.rom, ddos10.rom); loads
  the files from 0:/machines/dragon/ into pages 12/13 (size + CRC check);
  differs from what the core runs -> ROM register reload (loader ROM step,
  then DOS or the ROM cart) + cold reset.  No firmware ROMs: the core is
  still held, so that is its first start.  Missing BASIC and no known
  loaded ROM: release + menu with the message.
- dragon_core RAM_CLEAR: every cold reset (board: >= 33791 clks) fills the RAM
  with XRoar's pattern = XRoar's hard reset (power-on in sim unchanged:
  RAM_INIT is that pattern).
- menu: ROMs row, DOS chooser (none + 8 KiB files in ROM_DIR), saved, reload.
- fw: FF_FS_TINY 1 (-1 KiB bss), cfg read line by line (-1 KiB), main.c test
  buffers on the stack.

## Status (28 Oct, late)
- roms: romfw, romsd (bus = XRoar d32+ddos10, 1.97M cycles), rom12a (bus.1 =
  XRoar ddos12a, 1.97M; bus.3 = golden to the CC push; chooser, warning,
  dos=none saved), romnone: PASS.  video: bus = golden 1.26M.
- 28 Oct: a first full gate run was cut by a container restart (passed before it:
  sim/system cmp m2 cart warm ghost cputest tape dos media; sim/board all, e2e;
  sim/vdg; sim/hdmi).  Re-running everything; logs in sim/board/out/gates/.

## How to test
- sim/board: `make roms` (romfw romsd rom12a romnone; XRoar refs out/x10, out/x12a)

## Pitfalls
- run_in_background dies at 2 h: long runs via `setsid nohup sh -c '...' &`.
- sim/system leaves GBs in out_dos/out_tape/out_media: delete after a pass.
- DragonDOS is reached at frame ~63 of the boot: compare >= 100 frames.
- fw/Makefile now depends on fatfs/*.h (ffconf.h changes rebuild ff.o).
