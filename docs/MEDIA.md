# Media service (milestone M5) — specification

Owner: Architect. Status: specified 27 Oct 2026.

## Goal

Disks, tapes, cartridges (and later ROMs) come straight from the Next's SD
cards, are chosen and swapped from an on-screen menu while the Dragon runs, and
disk writes are saved back to the image file. No dependence on the firmware's
`userfile` mechanism or its 0-15 page limit; all 4 MB of SRAM is usable.

## Architecture

```
          +------------------- ks3_board -------------------------------+
SD slots  |  sd_spi  <-->  helper SoC (PicoRV32 + BRAM, C firmware)      |
 (2, KS3) |                   |  FatFs, media manager, OSD menu           |
          |                   |  mailbox / SRAM port / OSD text buffer    |
Pi Zero   |  (later) pi_spi --+  same block protocol as SD back end       |
          |                   v                                          |
          |  SRAM arbiter  <--+-- dragon_core dsk_* (per-drive base+size)|
          |                   +-- loader, frame buffer                   |
          |  video: OSD overlay on the Dragon picture                    |
          +---------------------------------------------------------------+
```

* **Helper SoC** (`rtl/board/helper/`): PicoRV32 (ISC licence; from the PyPI
  package `pythondata-cpu-picorv32`), RV32IC (no M: saves ~1k LUT; helper time is SPI-bound) at clk_sys (28.4 MHz) or a
  derived clock, 32 KiB BRAM for code+data (48 KiB planned for M5c), memory-mapped peripherals:
  SD SPI controller (both slots), SRAM window (DMA-style byte/word access
  through the board arbiter), OSD text buffer, keyboard event FIFO, media
  control registers, timer. Lives entirely in the board layer.
* **Firmware** (`fw/`, C, gcc-riscv64-unknown-elf + picolibc): FatFs (R0.16,
  BSD-style licence; source supplied by the user into `Resources/`), SD-SPI
  disk I/O layer, media manager, OSD menu.
* **Core changes** (`dragon_core`, `wd2797.v`, `cas_player.v`):
  * up to 4 drives: per-drive `present`, `base` (SRAM byte address of the
    image), `size` (bytes) and `wp` (write protect) registers, written by the
    helper; geometry from VDK header or size (40/80 tracks, 1/2 sides,
    18 x 256-byte sectors), as XRoar's vdisk.c; empty drives exactly as XRoar.
  * tape image with its own base/size, independent of the disks; cartridge
    loadable at run time through the existing cart load port.
  * the core keeps its XRoar-exact timing: the helper never sits in the
    timing path. Images are fully resident in SRAM; the core reads/writes SRAM.
  * a `pause` input that stops the machine (gates `ce` for the whole core, so
    the Dragon simply sees time stop) while the menu is open.
  * write snooping: each core write to a disk image sets a dirty bit for its
    256-byte sector (bitmap in BRAM, readable/clearable by the helper).
* **Write-back**: the helper flushes dirty sectors to the image file on SD
  after ~2 s of disk inactivity, on eject/swap, and before reboot to the Next.
  Read-only files and write-protected images are never written.
* **OSD**: text-mode overlay (e.g. 40 x 24 chars, 8x8 font, colour attributes)
  composited in the board video path, so it works on HDMI, VGA and the
  frame-buffer build. Reuse the diagnostics screen's font/template machinery.
* **Input**: a hotkey opens the menu (PS/2 F11 and membrane NMI+M, both
  configurable); while open, key events go to the helper, not the Dragon,
  and the core is paused.

## SD slots

The KS3 has two SD card chip selects (assumed at first: **internal** for cores and ROMs,
**external** for user content). Pins: `sd_cs0_n_o`, `sd_cs1_n_o` with shared
SCLK/MOSI/MISO (issue 5 xdc). Which CS is which slot is **not yet known**
(the Next core can swap them via NR 0x0A bit 5). Therefore:

* firmware mounts both as FatFs volumes `0:` (CS0) and `1:` (CS1)
  (`fw/board_cfg.h`);
* KS3 first hardware (20 Nov, ISSUES): which physical card is CS0 depends on
  the board and on NR 0x0A bit 5 (zxnext.vhd: port_e7 swaps the two CS
  lines), and the firmware's boot card (NextZXOS C:) may be either.  So the
  **home volume** is the first card (0, then 1) on which
  `machines/<dragon|coco>/` exists (fw/main.c; `bd_list(dir, 0, 0)`):
  ROMs, d32next.cfg and d32mon.bin come from it (`rom_dir`, `ROM_DIR`).
  The menu labels it "C: boot card", the other "D: other card"; the
  browser header shows the letter ("C:/disks").  The browser starts on, and
  New disk / New tape write to, the other card if mounted, else home
  (`other`).  No card with the folder: home stays 0, the ROMs fail and
  the menu's line 20 says "No machines/dragon/ on SD: CS0 CS1" (the cards
  found and searched; "no card" if none);
* a missing or unreadable card is not an error; the menu shows only what
  mounted.

M11: the CPU debug monitor's overlay `d32mon.bin` is on the home card
too (`/machines/dragon/`, CoCo `/machines/coco/`; in the SD package), loaded
at start-up into SRAM 0x114000-0x11FFFF (pages 69-71, free in every build;
fw/media.c's map). The monitor's `save` / `load` use the same blockdev
calls: volume 1 (external) unless the name starts `0:/`; the media menu (F11)
opens from inside the monitor to mount a disk first. Writing into a
DragonDOS disk image's directory is not done.

## Pi Zero back end (later)

KS3 connects the Pi over SPI on `accel_io`. The block protocol between the
media manager and any back end is kept as a narrow C interface
(`fw/blockdev.h`: open/read/write/size/list) so a Pi back end can implement it
over SPI later (Pi as SPI master polling an FPGA mailbox plus an attention
GPIO). No Pi work in M5.

## Persistence

`/machines/dragon/d32next.cfg` (home card): last mounted media per drive,
tape position, menu preferences. Plain text.

## Milestones

* **M5a** helper SoC + SD SPI + FatFs + OSD/keyboard plumbing, in sim with a
  behavioural SD-card model backed by FAT32 images built with mtools; firmware
  lists directories of both cards on the OSD.
* **M5a — DONE (66a5a5b)**: helper SoC (PicoRV32 RV32IC, 32 KiB), SD SPI on
  both CS lines, FatFs R0.16 (FAT12/16/32, LFN, CP437, r/w, no exFAT), OSD
  40x24 overlay on all video paths, F11 / NMI+M menu, card/dir browser; memory
  map in docs/BOARD.md "Helper SoC and OSD menu". ~1.7k LUT, 9 BRAM36.
* **M5b** core: 4 drives with base/size/wp, independent tape, `pause`, dirty
  bitmap; all existing XRoar comparisons still identical; new multi-drive and
  80-track/double-sided DragonDOS tests vs XRoar.
* **M5c** media manager + menu: mount/eject/swap disks and tapes, cartridge
  load, write-back, persistence; end-to-end board sim (menu -> mount ->
  DragonDOS DIR -> SAVE -> file on SD image updated).
* **M5c — DONE (27 Oct)**: helper -> core `mr_*` wiring, pause with steady
  picture, run-time cartridge load, media manager (drives 1-4: VDK / raw
  180/360/720K; tape; cartridge), menu, write-back (2 s idle, eject, reboot),
  d32next.cfg remount; `make e2e`: the SD image after DIR/LOAD/RUN/SAVE equals
  XRoar's. HELPER_KB 48; ~12.7k LUT, 36 RAMB36 + 6 RAMB18 (yosys).
* **M5d** ROM loading from SD by the helper (firmware `resource` becomes
  optional); Vivado build; hardware test.
* **M5d — DONE in sim (branch m5d, merge after the 31 Oct hardware test)**:
  ROMs live in `<home>:/machines/dragon/` (`fw/media.h ROM_DIR`), chosen by
  `rom=` / `dos=` in d32next.cfg (default `d32.rom`, `ddos10.rom`;
  `dos=none`), the DOS also from the menu's **ROMs** row (none or any 8 KiB
  file there; saved; cold reset).  Size checked, CRC-32 against XRoar's
  known Dragon 32 BASIC / DragonDOS-cartridge ROMs + DragonDOS 1.2a (unknown:
  used, warning on the menu's row 21).  Order: (a) after the power-on load
  the board holds the core until the helper has read d32next.cfg (M6
  follow-up: one cold start): the defaults with a known firmware BASIC
  (`resource=`) release it at once; otherwise the helper loads the chosen
  files into pages 12/13 and, if they differ from what the loader copied,
  reruns the loader's ROM step, which starts the core (still one start).
  With a known firmware BASIC the wait is capped at 1.5 s (`fw/sd.c`
  HOLD_CAP): a slow card starts the firmware's ROMs and the reload comes
  later with a cold reset; (b) no firmware ROM: the core is held until the
  SD ROMs are loaded (hardware cap 2^27 clks); (c) no
  usable BASIC: the core is released anyway and the menu opens naming the
  missing file.  Every cold reset is now XRoar's hard reset: dragon_core
  `RAM_CLEAR` fills the RAM with XRoar's pattern (so a ROM or cartridge
  change cold-starts BASIC and the DOS initialises; the trace from it equals
  XRoar's cold boot).  Standalone unchanged (no hold; menu: "built in").
  sim/board `make roms` (romfw, romsd, rom12a, romnone; bus traces vs XRoar
  with ddos10 / ddos12a and the golden plain boot), `video` also compares the
  bus trace with the golden.  Decisions in docs/ISSUES.md M5d.
* **M5e** disk formatting: WD2797 Write Track / Read Track as XRoar
  (`wd279x.c`, `vdisk.c`), "new blank disk" from the menu. See docs/ROADMAP.md.
* **M5e — DONE (28 Oct)**: WD2797 write track (layout per track, image by
  ID field, growth with split side 1), GEOM/STAT readback, grown write-back,
  menu "New blank disk"; sim/system `make fmt` (DSKINIT 1.0/1.2a, 40/80,
  SS/DS, bus + image identical to XRoar), sim/board `make fmt`.  yosys:
  ~13.9k LUT (+1.2k) + 48 RAM64M (layout table), BRAM unchanged.
* **M5f** tape recording to .CAS (agreed 27 Oct, before M5d): decode the
  cassette output (1200/2400 Hz cycle lengths, as XRoar's tape writer) while
  the motor runs into a tape-write SRAM area; helper appends to / creates a
  .CAS on SD with the same flush points as disk write-back; separate "record"
  slot in the menu. Verify byte-for-byte against XRoar tape-write. Optional
  cross-check: a passive tap on the ROM's cassette byte-output routine (read A
  from the CPU's register outputs when its entry is fetched; no skipping, so
  timing is unaffected) — not primary, because custom/turbo savers bypass the
  ROM.
* **M5f — DONE (28 Oct)**: dragon_core tape recorder (XRoar tape.c output
  path + the front of cas_sample_out, tick-exact, records into an SRAM ring
  through med_*), fw/caswr.c (the rest of XRoar's tape_cas.c writer incl.
  CUE data, shared with the sim tb), menu Record / New tape, write-back (2 s
  after the motor stops, eject, reboot).  sim/system `make rec` (CSAVE,
  CSAVEM, a POKE saver, append to CUE / plain files, reset during a save,
  pauses: bus + .CAS identical to XRoar's -tape-write), sim/board `make rec`
  (menu -> CSAVE -> card file == XRoar's -> CLOAD).  The passive ROM tap
  was not needed.  Decisions in docs/ISSUES.md M5f.  yosys: +363 LUT,
  +240 FF, +5 RAM32M, BRAM unchanged.
* **M5g — DONE (28 Oct)**: CUE-aware playback: the helper parses a .CAS's CUE
  trailer at mount (`fw/caswr.c cw_table`, XRoar's read_cue_data) into a
  table after the image (CUE register 0x01E); cas_player follows it
  (silences, per-section bit timing, file offsets; the trailer is not
  played), XRoar-exact; plain .CAS unchanged.  sim/system `make cue`, sim/board
  `make rec` (CLOAD vs XRoar).  Decisions in docs/ISSUES.md M5g.
