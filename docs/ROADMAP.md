# D32Next roadmap (agreed with the user 27 Oct 2026; updated 28 Oct)

Done: M1-M4 (Dragon 32, cartridges, DragonDOS, tape, KS3 board), M5a (helper
SoC/SD/OSD), M5b (core multi-drive/pause/dirty), M5c (media manager),
M5e (disk formatting), M5f (tape recording to .CAS).

## Checkpoint and Friday plan

* **Checkpoint `friday-cp1`** (git tag, commit 19b2d1f; source also on the Mac
  as `D32Next/d32next-src-19b2d1f.tgz` and unpacked in `D32Next/core/`):
  M5c + M5e + M5f, every gate passing. This is the Friday build if nothing
  newer is ready, or if work is interrupted mid-way. Rebuild it any time with
  `git checkout friday-cp1` (or just use the Mac's `core/` as it is now).
* **Until Thu 29 Oct evening:** small, low-risk items, each merged only with
  all gates green, each moving the checkpoint (`friday-cp2`, ...):
  1. M5g CUE playback (recorded tapes play back XRoar-exact).
  2. VDG mid-character-row write test vs XRoar (validation only, no RTL change expected).
  3. M5d ROMs from SD, only if 1-2 are done with time to spare.
* **Fri 30 Oct:** the Architect copies the newest checkpoint to the Mac's `core/`;
  the user runs Vivado (build A; plus the HDMI fallback, `D32_FB` = 1, if time);
  the Architect checks timing/BRAM and packages `SDcard/` + TESTPLAN for Tim.
* **Watch:** BRAM was 87 % on the M5c build (helper 48 KiB is the bulk); LUTs
  ~14.2k by yosys estimate (Vivado gave 11.1k for M5c's 12.7k estimate). M6/M7
  may need the helper RAM trimmed or moved to SRAM.

## After Friday (in order)

1. **HW:** fixes from Tim's test (SD slot mapping, video, keyboard...).
2. **M6 Dragon 64**, then **M7 CoCo 1/2**.
3. **M9 OS-9** validation (release gate) + MMU/2 MB and HD6309 investigations.
4. **M8 Pi Zero** back end, then **release**.

## Milestones

| # | milestone | content |
|---|---|---|
| M5c | media manager (done 27 Oct) | menu mount/swap disks, tapes, carts; disk write-back; remembered mounts |
| M5e | **disk formatting** (done 28 Oct, merged) | WD2797 Write Track (and Read Track) as XRoar wd279x.c/vdisk.c, so DSKINIT/FORMAT and software that formats work; image growth/creation from the menu ("new blank disk") |
| M5f | **tape recording** (done 28 Oct) | decode cassette output to .CAS (as XRoar tape-write), record slot in the menu, write-back to SD; passive ROM-routine tap as optional cross-check (MEDIA.md "Later") |
| M5g | CUE playback (small) | cas_player reads XRoar's CUE trailer (silences, bit timing) so recorded tapes play back bus-exact as in XRoar; today the trailer plays as data (CLOAD still works) |
| M5d | ROMs from SD | helper loads ROMs; firmware `resource` optional |
| HW | KS3 test feedback | fixes from the tester's session |
| M6 | Dragon 64 | 64K mode, ROM banking (PIA1 PB2), MOS6551 ACIA (XRoar mos6551.c), HS inhibit in padding, machine select |
| M7 | CoCo 1/2 | NTSC timing + 60 Hz output, CoCo keyboard, RS-DOS (WD1793 CoCo FDC), composite artefact colours |
| M9 | **OS-9 validation + investigations** (after M7, before M8) | see below |
| M8 | Pi Zero back end | block protocol over KS3 SPI |
| R | release | docs, package, offer to the Next team; requires M9 OS-9 tests green |

## M9 — OS-9

1. **Validation (gate for release):** OS-9 Level 1 v1.2 and v2.0, and
   NitrOS-9 Level 1, on the Dragon 64 (64K mode, DragonDOS controller, ACIA):
   boot, shell, disk I/O, multitasking; bus traces vs XRoar running the same
   disk images. Needs boot disks from the user.
2. **Investigation: MMU + 2 MB for OS-9 Level 2.** Start from what XRoar
   already emulates, because it gives us a reference: `mooh.c` (MOOH: 512K
   RAM, CoCo3-style task MMU, SPI/SD, runs NitrOS-9 Level 2 on Dragon/CoCo),
   `samx8.c` (SAMx8 512K SRAM SAM expansion), `nx32.c` (NX32). Questions:
   which design NitrOS-9 L2 supports on a Dragon 64, how far it scales to 2 MB
   (KS3 SRAM is 4 MB), whether a new 2 MB variant needs NitrOS-9 changes, cost
   in LUTs/timing. Deliverable: a written recommendation + effort estimate.
   **Leading approach (user, 27 Oct):** CoCo3 GIME-style MMU — 8 x 8K slots,
   task registers $FFA0-$FFA7 / $FFA8-$FFAF, enable $FF90 b6, task $FF91 b0 —
   as MOOH already implements, widened from 6-bit (512K) to 8-bit pages
   (256 x 8K = 2 MB) in KS3 SRAM. **Settled (user):** NitrOS-9 uses the full 8-bit
   width of the $FFAx page registers; boards without it are limited to 512K.
   So: plain 8-bit page registers, no extra latch. MOOH stops at 512K
   because it only implements 6 bits (upper bits ignored, so NitrOS-9's probe
   wraps at 64 pages); it never had to solve the wider case. Our variant is
   MOOH with all 8 bits kept. Still to check: MOOH's ROM/cart/$FFxx and
   constant-page ($FE00-$FEFF) behaviour; that the Dragon/MOOH NitrOS-9 build
   has no 512K cap of its own (init module / probe limit) and finds 2 MB.
3. **Investigation: HD6309.** XRoar has `mc6809/hd6309.c` (native mode,
   extra registers/instructions, different cycle counts) as a reference.
   Questions: extend Greg Miller's core vs a separate 6309 core; LUT/timing
   cost; verification plan (cputest-style vs XRoar HD6309); NitrOS-9 6309
   builds. Deliverable: recommendation + effort estimate.

## Validation extras (any time; need material from the user)

* Stewart Orchard's tmgtest_v1_3 Dragon timing suite: core vs XRoar.
* VDG: a write into a text row between its scanlines (Julian's point) vs XRoar.
* MC6847T1 font against silicon, if a decap turns up (MC6847 font: verified 28 Oct).

## Later pile

DOSPlus 4.9b / SuperDOS checks; exFAT; PAL composite colour rendering;
machine switch without reboot; hardware-evidence loop (Julian's SAM/VDG
captures); WAV tapes (via Pi); Dragon Professional (Alpha) and CoCo 3 are out
of scope unless requested.
