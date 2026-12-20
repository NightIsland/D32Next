# D32Next release notes

**Version:** 1.2.1
**Date:** 20 December 2026

D32Next is a Dragon 32, Dragon 64 and Tandy CoCo 2 core for the ZX
Spectrum Next KS3. Version 1.2.1 follows 1.2 (12 December 2026) and the first public release
(1.0, 30 November 2026); what is new is under "Changes in 1.2.1" and
"Changes in 1.2". How to install and
use it: [GUIDE.md](GUIDE.md).

## Headline features

* **Two cores:** Dragon 32/64 (switch between the two in the menu) and
  Tandy CoCo 1/2 (a 64K NTSC CoCo 2), with an installer, `INSTALL.NEX`,
  that sets them up on the card and finds your ROM files.
* **Bus-cycle-exact** against the XRoar emulator in simulation (below).
* **On-screen media menu (F11)**, with the machine paused while it is open:
  * four disk drives, with changes saved back to the image files;
  * cassette playback from `.CAS` files, including XRoar's timing data;
  * cassette recording (`CSAVE`, `CSAVEM`) to `.CAS` files;
  * ROM cartridges (up to 16 KiB; 4 KiB and 8 KiB images repeat, as on a
    real cartridge);
  * new blank disks and tapes;
  * snapshots: save the whole machine and carry on later, with undo
    (quick save and load on NMI + 5 / NMI + 6);
  * Power cycle (a cold reset, memory cleared).
  Files come from either SD card, and the last disks, tape and cartridge
  are loaded again at start-up.
* **DragonDOS** (WD2797) on the Dragon and **RS-DOS** (WD2793) on the CoCo,
  including disk formatting. Disk formats: VDK, raw/JVC `.DSK` images of
  up to 720 KiB (40 or 80 tracks, 1 or 2 sides; CoCo also 35 tracks).
* **Choose your own ROMs** from the menu's ROM page, for example an
  enhanced BASIC or another ROM revision, kept in a plain-text settings
  file.
* **CPU turbo** 2x to 16x (CPU only; the picture, timers, disk and tape
  keep real time), plus **fast disk** (no waiting for the disk to
  turn; at any speed, 1x included; off by default).
* **i-MMU-nity memory expansion** (512K or 2 MB) for NitrOS-9 Level 2.
* **CPU debug monitor (F9):** registers, memory, disassembler and line
  assembler, 8 breakpoints, 4 watchpoints, step, step over, run to
  address or frame, a history of the last 512 instructions, symbols, I/O
  view, a full-screen memory editor, an 80-column screen, and memory saved
  to or loaded from the SD card.
* **Video:** HDMI 720x576 at 50 Hz (Dragon) or 720x480 at 60 Hz (CoCo),
  locked to the machine for smooth motion; VGA at 31 kHz or 15 kHz RGB;
  scanlines; CoCo artefact colours.
* Next membrane and PS/2 keyboards, two joysticks, sound on the audio jack,
  speaker and HDMI, EAR/MIC for real cassettes, and a diagnostics screen.

## Machines

| core           | machine                               |
|----------------|---------------------------------------|
| Dragon 32/64   | Dragon 32 (PAL, 14.31818 MHz crystal) |
|                | Dragon 64 (PAL, 14.218 MHz crystal)   |
| Tandy CoCo 1/2 | Tandy CoCo 2, 64K, NTSC               |

Each machine runs at its own crystal's speed; the core changes clocks when
you switch between the Dragon 32 and 64. A PAL CoCo is a build option.

## Accuracy

At normal speed (turbo 1x, fast disk off), D32Next is bus-cycle-exact against XRoar
1.12.1 in simulation: on every cycle the CPU's address, data and
read/write lines are the same as XRoar's, and every video frame is
identical. The SAM, VDG and PIA chips were each run in lockstep with
XRoar's own C code on random input and compared at every tick. The whole
machine was then simulated and compared with an instrumented build of
XRoar running the same software: cold boot, keyboard (including key
ghosting), cartridges, warm reset, DragonDOS and RS-DOS disk work and
formatting, tape loading and recording, the Dragon 64, the CoCo, and
OS-9 Level One V1.2 and NitrOS-9 Level 1 and Level 2 (with the MMU), and
Stewart Orchard's PAL Dragon video timing tests (tmgtest v1.3: all 61 pages,
Dragon 32 and 64, every highlighted area where the test expects it). Board
level tests drive the complete design (menu, SD card, disk write-back) and
compare the resulting disk and tape files with XRoar's. The full test suite
passed on 16 November 2026 (48 of 49 tests; the one failure is in an
experimental turbo build option that release builds do not use). Turbo and
fast disk are, by design, not cycle-exact; with both off, 1x is.

Where XRoar simplifies the real hardware, D32Next follows XRoar unless
there is hardware evidence otherwise.

## Requirements

* A ZX Spectrum Next **KS3** (PCB issue 5). KS3 only for now.
* System/Next 26.11 firmware (or later): the core is supplied only as
  `core3.bit`, the file that firmware loads on a KS3. There is no
  `core.bit` for older firmware, so that no other board is ever offered a
  KS3 bitstream.
* Your own ROM files, which are not included: Dragon 32 BASIC (and Dragon
  64 BASIC for a Dragon 64), Colour BASIC and Extended Colour BASIC for the
  CoCo, and a DOS ROM for disk use. Names, sizes and checksums are in
  GUIDE.md section 2.
* For `INSTALL.NEX`: NextZXOS 2.07 or later, and a `machines` folder on
  the boot card.
* An SD card formatted FAT12, FAT16 or FAT32. A second card in the External
  slot is optional (needed for New disk and New tape).

## Changes in 1.2.1

Released 20 December 2026. The cores are the same as in 1.2.

* **Core files carry their version** (1.02.01) for Next firmware (TBBLUE.FW)
  1.48 and later, so the firmware can tell whether a core file is an update
  to the one you have flashed.
* **A flashed core no longer needs `core3.bit` on the card** (firmware 1.48
  and later). The installer no longer offers a repair when it is missing.
* **Installing over 1.2 is a quick update:** run the new `INSTALL.NEX` with
  the 1.2.1 zips.

## Changes in 1.2

Version 1.1 was prepared but never released, so its changes are included
here.

### Installer

* **A new installer, `INSTALL.NEX`.** It replaces the NextBASIC
  `INSTALL.BAS`. Copy the two zips and `INSTALL.NEX` to one folder on the
  card and start it from the Browser. It never sits inside a zip: it
  knows the exact size and checksum of the zips of its own release.
  * It looks at everything first: the NextZXOS version, the zips (a
    damaged one is named and not used), what is installed (new, update,
    already installed, repair), the free space and which ROM files it can
    find. Then it asks only what it cannot work out, and does the work on
    one screen with a progress line for each step.
  * It installs to `C:/machines` and never writes to another card. Your
    settings, disks, tapes, cartridges, snapshots and ROM files are kept.
  * **BREAK stops it and puts the old core back.** If the power fails or
    the card is removed half way, the next start puts the old core back
    too.
  * **ROM files are found automatically** (by CRC-32, or by their contents
    for another version) in its own folder, in a zip of ROMs there, or in
    the core's folder. Otherwise you choose them with its own **file
    chooser**: folders, `.ROM`, `.BIN` and `.ZIP` files, either card, or
    *Use this folder* to set every ROM it recognises at once. ROMs that
    are already set are kept and not asked again.
  * It works with one zip or both, and running it again is safe.
  * It puts `FIXCAS.DOT` in `C:/dot` as `FIXCAS` (the dot command), once
    per run; an older `FIXCAS` there is replaced, and put back if the
    install is stopped (GUIDE.md section 8).
* **Separate Dragon and CoCo packages.** Each release is two zips,
  `D32Next-<version>-Dragon.zip` and `D32Next-<version>-CoCo.zip`.

### Snapshots

* **Save the whole machine** (CPU, memory, video and sound chips,
  settings, and which disks, tape and cartridge are in) and carry on later
  from exactly that point (GUIDE.md section 6).
  * **Snapshots** is the top row of the menu (NMI + M / F11): **Save
    snapshot** asks for a name (up to 8 letters and digits; it starts as
    the name of the cartridge, disk or tape you are using) and asks before
    replacing one; **Load snapshot** lists **Undo last load**, your quick
    saves, then your named snapshots in alphabetical order.
  * **Quick save** (NMI + 5 / F5) saves at once, with no questions, as
    `SNAP0001`, `SNAP0002` and so on. **Quick load** (NMI + 6 / F6) loads
    the newest quick save after you press Enter.
  * Every load first saves the machine as it was, so **Undo last load**
    takes you back.
  * The files are on the boot card, in `snaps/` in the core's folder
    (quick saves in `snaps/quick/`); the core makes the folders the first
    time you save. Disks, tapes and cartridges are stored by file name
    and loaded again with the snapshot.
  * **You can save with the tape motor on** (a game that loads from tape
    and leaves the motor running): the tape carries on after a load. While
    a tape is being read the screen says "The tape is being read. Try
    again when it stops." instead of the general busy message.

### Tape

* **Fast tape loading** (new **Fast tape** row, off by default; saved as
  `fasttape=`): as XRoar's "fast" tape option, BASIC's tape routines
  (`CLOAD`, `CLOADM`, `SKIPF`, data files) read straight from the `.CAS`
  file, so a program loads in a second or two, and short-leader archive
  tapes load without FIXCAS.DOT. Programs with their own loaders still load
  at real speed, and real-time loading stays the default (GUIDE.md
  section 8).
  * It works on the Dragon 32 and on the Dragon 64 in both 32K and 64K
    mode. 64K BASIC runs from RAM, so the core first checks it is really
    there; if a program has changed it, the tape loads at real speed.

### Speed

* **Fast FP** (above 1x turbo): BASIC's floating-point multiply uses a
  faster routine, so BASIC using `SIN`, `SQR` and `*` runs about 1.6 times
  faster on top of the turbo, with exactly the same results. The Turbo row
  shows "+FP" when it is in use. It needs a standard ROM (Dragon 32 BASIC,
  Dragon 64 in 32K mode, CoCo Colour BASIC 1.3); with another ROM it is
  simply not used (GUIDE.md section 11).

### Video and reset

* **A reset no longer upsets HDMI or VGA screens** (a tester's HDMI
  monitor lost the picture after a reset). The Dragon's reset (red
  button, F4/F12, NMI + 4, also one pressed while the debug monitor is
  open) restarts its video timing, as on a real Dragon; the core now
  keeps the HDMI/VGA signal steady through it: the screen shows the
  border colour for two or three frames and then the Dragon again, with
  no break in the signal. The Dragon itself behaves exactly as before.
* **The fallback HDMI (frame buffer) cores are no longer in the package**:
  they have known faults (garbage over the picture, a blank screen while
  the ROM page is open). Every tester's display has taken the normal
  cores. If yours shows no picture with the core, please report it
  (GUIDE.md section 16).

### ROMs and settings

* **The boot card is found automatically.** On some Nexts (a tester's,
  with Next core 3.02.04) the boot card sits on the other SD chip select,
  and the core could not find its ROMs or save its settings there. At
  start-up the core now picks as C: the card whose `d32next.cfg` matches
  the one the Next firmware passed to it (else the card with the core's
  folder and `core3.bit`), so it matches NextZXOS's C: on every Next core
  version. Tested on Next core 3.03.03 (System/Next 26.11); 3.02.04 is now
  handled too (GUIDE.md section 2).
* **A clearer ROM page.** It shows one machine and only the ROM files that
  machine needs: **Machine** (Enter switches between the Dragon 32 and 64),
  then its BASIC ROM ("not set: needed to start" until you choose one) and
  the DOS ROM ("not set: optional"). You only need ROM files for the
  machine you use. The CoCo page shows Color BASIC, Extended BASIC and the
  DOS ROM (which needs Extended BASIC).
* **A failed settings save is shown on the menu:** `Settings NOT saved
  (C: d32next.cfg)` stays on the status line until a save works (before,
  only the helper's console said so).

### Menus and helper firmware

* **The menus name the Next's own keys first** (the membrane keyboard has
  no function keys): `NMI+M/F11 close`, `NMI+5 save  NMI+6 load`, and so
  on. The bottom line names `Bksp/DELETE`, `Esc/BREAK` and `Tab/EXTEND`;
  EXTEND switches the file browser to the other card, as Tab does.
* **More room in the core's helper firmware:** the New disk and New tape
  forms now run from `d32mon.bin`, like Snapshots and the debug monitor,
  which keeps a safe margin for future features. Copy the whole core
  folder when you update (the installer does): without the matching
  `d32mon.bin`, these rows say "Needs d32mon.bin".

## Changes in 1.0

* **The cores' pictures show in the System/Next 26.11 core browser**
  (`core.nxi`: the browser's 258 x 108 layout and palette; found with the
  testers' working pictures and confirmed on a KS3). The cores themselves
  are the RC3a builds.
* **`FIXCAS.DOT`, a tape fixer that runs on the Next** (in the package's
  root; `INSTALL.BAS` offers it as the dot command `.fixcas`): many archived `.CAS` files (TOSEC's among them) have leaders too
  short for loading at real speed and no byte after the last block, so they
  give `?IO ERROR` or never finish loading, on a real machine and on the
  core alike. It writes a fixed copy (GUIDE.md section 8). Tested on a KS3:
  Donkey King (would not start) and Android Attack (hung at the end) both
  load and run after fixing (with its first version, a BASIC program; the
  dot command applies the same rule and gives the same bytes, ZEsarUX).
* `INSTALL.BAS`'s Quit clears it away (`NEW`) and returns to the NextZXOS
  main menu, not the NextBASIC editor (no reset).
* Credits: beta testers James Williams, Julian Brown, Steve Payne and Tim Gilberts.
* The source holds no ROM-derived data: the tests make their XRoar
  references, the cold-boot one included, from your own ROMs.

## Changes in 1.0 RC3a

* **4 KiB and 2 KiB cartridges load** (reported by James Williams: Meteoroids
  and Cave Hunter were refused). The Cart row now takes any image of up to
  16 KiB; a smaller one repeats through the cartridge area, as a smaller
  ROM chip does on a real cartridge. Images load from their first byte (no
  header is assumed). Checked against XRoar on 50 Dragon and 34 CoCo
  cartridges, all identical in simulation.

## Changes in 1.0 RC3

* **DragonDOS sector reads fixed** (found by Julian Brown in XRoar, which
  the core follows). When DragonDOS turned off the field-sync interrupt in
  the very cycle of the field-sync pulse, the PIA still raised that
  interrupt 1 µs later and kept it raised; the 6809's `SYNC` then stopped
  waiting, and the read loop ran on through the sector, storing 351 bytes
  instead of 256. Rare, but any disk read could hit it and overwrite the
  95 bytes after its buffer.
  The delayed interrupt is now dropped if it was turned off within that
  1 µs; an interrupt whose flag was read in that time still happens, as on
  a real Dragon (Stewart Orchard's timing tests 8.7 and 9.7, which
  give the same pictures as stock XRoar 1.12.1 on the Dragon 32 and 64).
  The XRoar reference patch is in `tools/xroar-ref/0010-*.patch`.
* **Switch cards from any folder.** The file browser's first row is now the
  other card (`<D: other card>` or `<C: boot card>`), and Tab also switches
  cards.
* **FPGA temperature and supplies now shown on the KS3.** The XADC is read
  only once the clocks have settled, and a read that gets no answer is
  retried (the menu's row stayed empty before).
* **The ROM page's header shows the card letter** (`C:/machines/dragon/`)
  instead of the volume number.
* **Installer:** asks before replacing an existing `d32next.cfg`, and no
  longer copies one from the ROM folder.
* **Becker port** (in development, off by default): see Known issues.

## Changes in 1.0 RC2 (first tests on a real KS3)

* **The cores now survive flashing.** The RC1 bitstreams had a long header
  (Vivado 2026.1) that the Next firmware does not accept, and all four had
  the same internal name. The package now writes the short header the
  firmware expects, with one name per core: `d32_dragon`, `d32_dragonfb`,
  `d32_coco`, `d32_cocofb`. The configuration data is unchanged.
  **Flash each core again into its slot** (GUIDE.md section 3, "Updating
  from 1.0-RC1").
* **The core uses the boot card only, and finds its files without
  searching.** The ROMs, the settings file `d32next.cfg` and the debug
  monitor are always read from the core's folder on the card the Next
  boots from ("C: boot card" in the menu; on the KS3 that is SD chip
  select 1). The other card ("D: other card") is not touched until you
  open the menu, and a ROM comes from it only if you choose it there. The
  Next firmware now hands the core its settings file as it starts it
  (`core.cfg` has `resource=d32next.cfg,15`; do not delete that file: the
  firmware stops with `ERROR` without it). Media paths saved by RC1 or the
  first hardware fix (`0:/`, `1:/`) may now point at the other card:
  choose those disks again.
* **Only `core3.bit`.** The package no longer has a `core.bit` copy, so a
  board other than the KS3 is never offered a KS3 bitstream; System/Next
  26.11 firmware (which loads `core3.bit` on a KS3) is needed. Old
  `core.bit` files on your card can be deleted.
* **No built-in ROM names.** The ROM entries start empty; on its first
  start the core opens its ROM page with "Choose your ROM files", or the
  installer sets them for you. `core.cfg` no longer loads any ROM.
* **ROMs from any folder or card.** The ROM page's file list now shows
  folders, and Backspace leads to the list of cards, so each ROM can be
  taken from anywhere (saved with its path; `D:` in front of a ROM on the
  other card).
* **An installer, `INSTALL.BAS`,** in the package's root. Run it from the
  NextZXOS Browser on either card: it copies the cores to the boot card
  (C:), can copy your ROM files there too and name them in the core's
  `d32next.cfg` so the core starts at once (it asks first), and offers to
  rename (or delete) old copies of the core folders on the other card, so
  the cores, ROMs and settings all end up on one card (GUIDE.md section
  3). Tested on NextZXOS 2.06H in the ZEsarUX emulator with two cards;
  to be confirmed on a real Next.
* **FPGA temperature and supplies on the menu**, for example `FPGA 43.2 C,
  VCCINT 1.00 V, AUX 1.80 V`, from the FPGA's built-in XADC; also on the
  debug monitor's `io` page.  Vivado estimates the core at about 0.8 W.
* Developers: the Vivado build also writes a power estimate and timing
  checks (`power.rpt`, `check_timing.rpt`); `tools/vivado/power.tcl` makes
  them from an existing build.

## Known issues and limitations

* **Hardware testing.** Confirmed on real KS3s by the testers: the default
  HDMI signal (624 / 524 lines instead of 625 / 525) on every screen tried,
  so far; the Next firmware's video
  settings; loading original tapes through EAR and saving through MIC (to a
  cassette recorder and to a PC, both loaded back); the cores' entries in the
  26.11 core browser (details and picture in the list and card views);
  31 kHz VGA (on one cheap PC monitor with no controls the Dragon's 50 Hz
  picture sits too far right; the CoCo's is fine: GUIDE.md section 16);
  CoCo artefact colours (off and both on settings). Still to be confirmed:
  VGA 15 kHz.
* No ROMs or DOS are included.
* The Dragon is PAL only; the CoCo core is a 64K NTSC CoCo 2 (no other RAM
  sizes, no CoCo 3).
* SD cards: no exFAT.
* Disk images up to 720 KiB, tapes up to 400 KiB, recordings up to
  128 KiB; `.CAS` only (no `.WAV`); the tape position is not remembered.
* The file browser lists up to 96 entries per folder; ROM files are saved
  by their 8.3 names.
* Turbo also speeds up software timing loops (`SOUND`, `PLAY`, some games).
* The MMU's extra memory shares space with the disk drives: with 512K,
  drives 1 to 3 stay available; with 2 MB, only drive 1. NitrOS-9 Level 2
  has been tested with 2 MB. OS-9 boots from a disk image in a
  drive, as on a real Dragon; there is no OS-9 driver for the SD card
  itself.
* Dragon 32 HDMI sound runs at 48.3 kHz instead of 48 kHz.
* Debug monitor: a stop in the first moments after a cold reset causes one extra picture roll.
* The PS/2 keyboard's lights are not set.
* In development: a DriveWire "Becker port" joined to the accelerator Pi's
  serial port (menu row "Becker", off by default), for hard disks and later
  networking from NitrOS-9. Tested in simulation only; the Pi-side server
  and recipes are still to come (GUIDE section 18).

## Source

The source code is in `D32Next-<version>-src.zip`, with the Vivado build
steps in its `README.md`. It holds no ROM-derived data: the tests make
their XRoar references as they run, from your own ROMs in `roms/`
(including the cold-boot reference in `sim/golden/d32_boot`, checked
against its committed checksums).

## Credits

* **Authors:** Claude Opus and Ian Wellock.
* **Reference:** XRoar by Ciaran Anscomb. D32Next's SAM, VDG, PIA, disk
  controller and tape logic are ports of XRoar's code, and every test
  compares against it.
* **Also includes:** Greg Miller's cycle-accurate 6809 core (BSD licence,
  modified), the official ZX Next board files (membrane, joystick,
  flash boot, EAR conditioning by Alvin Albrecht; GPLv3), the PicoRV32 CPU
  for the helper (ISC licence) and ChaN's FatFs (BSD-style licence).
* **Test software:** Stewart Orchard's tmgtest v1.3 (PAL Dragon video
  timing tests, 2014), run in simulation against XRoar.
* **Beta testing:**
  * James Williams, on a KS3: found the cartridge size problem (4 KiB
    cartridges refused), and confirmed loading original tapes through EAR
    and the border colour changes (which the MiSTer core gets wrong), among
    other checks.
  * Julian Brown: found the DragonDOS disk controller bug (sector reads
    overrunning their buffer; fixed in RC3).
  * Steve Payne and Tim Gilberts: beta testing of 1.2.
* **Thanks:** Marco Kühnel aka EISENSEIL, for diagnosing the bitstream
  header problem on the KS3.

## Licence

GNU General Public License version 3 (GPLv3); see `COPYING`. ROM images
are not part of D32Next and are not covered by this licence.
