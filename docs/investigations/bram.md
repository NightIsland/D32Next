# Block RAM headroom before M7 (investigation, 29 Oct 2026)

Last Vivado build (friday-cp2, build A): **BRAM 43.5 / 50 tiles (87 %)**, LUT
13.0k (62.5 %). One tile = RAMB36 (32 Kbit data); a RAMB18 = 0.5. M6 (Dragon 64)
doubles the BASIC ROM, and M7 (CoCo) adds its ROMs and a T1 font. So the
headroom has to come from somewhere before then.

## 1. Where the tiles go (estimate from the RTL; to confirm)

| memory | source | size | tiles |
|---|---|---|---|
| Dragon RAM, dual port (CPU + VDG) | dragon_core.v:319 | 64 KiB | 16 |
| helper code+data+stack | helper.v:99 (`HELPER_KB` 48, ks3_board.v:76) | 48 KiB | 12 |
| BASIC ROM | dragon_core.v:320 | 16 KiB | 4 (**8 on D64**, M6) |
| cartridge / DragonDOS ROM | dragon_core.v:321 | 16 KiB | 4 |
| board line buffers lbuf, lbuf2 | ks3_board.v:977-978 | 2 x 4096 x 4 | 1 |
| OSD text buffer | helper.v:143 | 1024 x 16 | 0.5 |
| OSD font | osd_font.v:13 | 1024 x 8 | 0.5 |
| diagnostics template | diag_rom.v:23 | 2048 x 9 | 0.5 |
| media dirty map | dragon_core.v:440 | 512 x 32 | 0.5 |
| WD2797 track layout | wd2797.v:164 | 1024 x 8 | 0.5 |
| VDG font, VDG line buffer | vdg6847.v:255, :646 | 768 x 5, 744 x 4 | ~0.5-1 |
| FB reader rbuf (FB builds only) | ks3_board.v:1004 | 512 x 16 | 0.5 |
| **sum** | | | **~40.5-41** |

That leaves 2.5-3 tiles of the 43.5 unexplained (packing: Vivado may give a
small array a whole RAMB18, or split a 64K x 8 array into more than 16).
**To confirm on the Mac** (Vivado Tcl console, no project open):
```
open_checkpoint <core>/build/ks3-cp2/post_route.dcp
report_utilization -hierarchical -hierarchical_depth 4 -file /tmp/bram_hier.rpt
```
and send the Block RAM column.

Helper firmware today (fw/build/fw.elf, `riscv64-unknown-elf-size`): text
29 684, data 44, bss 16 072, so the stack gets 3 352 B of the 48 KiB (the link
check wants >= 3 072). Largest bss: menu `ents` 4 992 B (96 directory entries,
menu.c:29), media copy `buf` 4 096 B (media.c), media `t` 1 191 B, `mslot` 1 176 B,
FatFs `fs` (2 volumes) 1 128 B, `files` 1 104 B, main `buf` 700 B, `LfnBuf` 512 B.

## 2. Options

| # | option | saves | cost / risk |
|---|---|---|---|
| **D** | **Serve BASIC ROM and cart ROM from SRAM** through a CPU-cycle SRAM port. This is the same port the MMU needs (mmu-2mb.md §3): top priority, request at `cycle_start`, <= 11 clks vs the 15-clk budget of an 8-tick cycle. The ROMs are already in SRAM (pages 12, 13, 47), so the loader's copy goes away. | **8 now; 12 once D64's 32K ROM is in (M6); CoCo ROMs (M7) cost 0** | ~100 LUT. SRAM load +19 % (slow) / +37 % (fast rate) of sram_ctl: fine without VIDEO_FB, tight in FB builds at fast rate (check the FB FIFO margin in sim/board `fb`). The standalone variant keeps its BRAM ROM. 4-6 h, shared with M9.2. |
| A | Trim the firmware to 40 KiB: put `ents` and the media `buf` in SRAM (helper SRAM window `0x4000_0000`, e.g. page 15 which is free), `FF_FS_TINY=1` (-~1 KiB, slower FatFs), `-flto` (a few %) | 2 (48 -> 40 KiB); 1 if only to 44 KiB | 40 KiB leaves ~0 margin for M6/M7 menu features. Low risk, 2-3 h, sim/board helper/e2e rerun |
| B | Code in SRAM + a small I-cache (4 KiB direct-mapped, 16-byte lines): BRAM keeps data+stack (16-20 KiB) | ~5.5 (12 -> 5 + 1 cache + tags) | The code must reach SRAM before the helper starts. Either a Next `resource=` (one more file, 2 pages in the first 256K block at boot, e.g. pages 4-5 before the recorder needs them) or a BRAM boot stub. Misses cost ~10 clks (16-bit SRAM, 2 reads/word) and contend with FB/media. All helper timing in sim/board changes (e2e/fmt/rec rerun, slower sims). 6-10 h |
| C | XIP from SRAM, no cache | ~7.5 | Every fetch ~10-12 clks: helper 5-8x slower (mount/write-back time, menu latency, recorder drain). Simpler than B, but slower. 4-6 h |
| E | Small ROMs to distributed RAM: VDG font (~70 LUT), OSD font (~150 LUT), diag template (~300 LUT, or leave it out of release builds), T1 font when M7 needs it (~200 LUT instead of 0.5 tile) | ~1.5-2 | ~500-700 LUT (LUT is at 62.5 %, and the 6309 would want ~2k). Low risk, 1-2 h each; sim/vdg + diag gates |
| F | Shrink buffers: line buffers 4 -> 2 lines (genlock slack), the WD2797 layout buffer (1024 B -> LUTRAM, 128 LUT) | 0.5-1 | Video risk (the genlock margin was sized for 4 lines); not recommended |
| — | Dragon RAM 64 KiB | — | needed for D64/CoCo 64K and VDG port B; cannot move (exactness) |

## 3. Recommendation

1. **D** (with or before M6): -8 tiles now, and M6/M7 ROM growth becomes free.
   BRAM ~35.5/50 (71 %) after M6. It shares the port and the arbiter work with
   the MMU (M9.2), so build that port once, in a form that serves ROM, cart and
   MMU RAM.
2. **A** next if needed (cheap, -1 to -2).
3. **E** for fonts only when a specific tile is needed.
4. B/C only if the firmware outgrows 48 KiB (e.g. Pi back end + more menus).

Before deciding, get the hierarchical report (§1) so the 2.5-3 unexplained
tiles are known.
