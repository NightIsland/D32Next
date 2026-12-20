# D32Next
Dragon 32/64, and Color Computer 1/2 FPGA core for the ZX Spectrum Next (KS3 currently)

D32Next turns a ZX Spectrum Next KS3 (PCB issue 5, Artix-7 xc7a35t) into a
Dragon 32, a Dragon 64 or a Tandy Colour Computer 2. It is a hardware
reimplementation of the original chips, not an emulator program, and every
part of it is checked cycle by cycle against the XRoar 1.12.1 emulator.

**Status:** version 1.2.1 (20 December 2026; 1.0 was released on 30 November). Running on real KS3 hardware
since 21 November 2026 (Dragon 32 and 64, DragonDOS, disks, tapes,
cartridges, turbo up to 16x), on several testers' machines and screens. The
few points marked "to be confirmed on hardware" in the guide are still being
checked.

**No ROM images are included.** You supply your own Dragon or CoCo ROMs.

**Installing:** copy the two zips and `INSTALL.NEX` to the same folder on
the Next's SD card, and start `INSTALL.NEX` from the Browser. It checks
the Next and the zips, asks what to install, puts the core in `C:/machines`
(BREAK stops it and puts the old core back) and finds your ROM files by
itself, or lets you choose them with its own file chooser. Details:
[docs/GUIDE.md](docs/GUIDE.md), section 3.

## Documentation

| document | for |
|---|---|
| [docs/GUIDE.md](docs/GUIDE.md) | installing and using the cores on the Next |
| [docs/RELEASE-NOTES.md](docs/RELEASE-NOTES.md) | what's in the current release, credits |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | design, decisions, workflow and test rules |
| [docs/BOARD.md](docs/BOARD.md) | the KS3 board layer: video, SD cards, helper CPU, memory map, packaging |
| [docs/ISSUES.md](docs/ISSUES.md) | findings, deviations from XRoar, open questions |
| [docs/TESTPLAN.md](docs/TESTPLAN.md) | hardware test plan |
| [docs/ROADMAP.md](docs/ROADMAP.md) | what's still to do |
| [docs/investigations/](docs/investigations/) | design studies (MMU, 6309, turbo, Pi, KS1/KS2...) |

## Features

* Two cores: **Dragon 32/64** (switch in the menu) and **Tandy CoCo 1/2**
  (a 64K NTSC CoCo 2).
* Bus-cycle-exact against XRoar in simulation, including tmgtest v1.3.
* On-screen media menu (F11): four disk drives (DragonDOS / RS-DOS, VDK and
  JVC images, written back), cassette play and record (`.CAS`), ROM
  cartridges, ROM chooser, settings kept on the SD card.
* CPU turbo 2x-16x with real-time video, disk and tape; fast disk.
* i-MMU-nity memory expansion (512K / 2 MB) for NitrOS-9 Level 2; OS-9 and
  NitrOS-9 Level 1 on the Dragon 64.
* CPU debug monitor (F9): registers, disassembler, assembler, breakpoints,
  watchpoints, stepping, memory editor.
* HDMI (720x576 50 Hz Dragon, 720x480 60 Hz CoCo, genlocked) and VGA;
  membrane and PS/2 keyboards, joysticks, audio, EAR/MIC.
* Becker port for DriveWire (Pi link in development).
* Snapshots: save the whole machine and carry on later (quick save and
  load on F5 / F6).
* An installer (`INSTALL.NEX`) that puts the cores and your ROMs on the
  Next's boot card.

## Repository layout

| path | what |
|---|---|
| `rtl/` | the machine: `mc6809i.v` (6809E, Greg Miller, modified), `sam6883.v`, `vdg6847.v`, `pia6821.v`, `wd2797.v` (ports of XRoar's models), `cas_player.v`, `dragon_core.v` (machine glue and core interface) |
| `rtl/board/` | KS3 top level, board logic, HDMI, SRAM, constraints, helper CPU (PicoRV32) |
| `fw/` | helper firmware: menu, SD cards (FatFs), media, settings, debug monitor (`d32mon.bin`); built images committed |
| `sim/` | Verilator tests: unit tests in lockstep with XRoar's C code (`sam`, `vdg`, `pia`), whole-machine tests against XRoar traces (`system`), board-level tests (`board`) |
| `tools/xroar-ref/` | patches and scripts for the instrumented, headless XRoar that writes the reference traces |
| `tools/gates.sh` | the test runner (targeted gates, smoke, full suite, result cache) |
| `tools/vivado/` | bitstream build and power report scripts |
| `tools/next/` | SD-card package, release script, splash images, `FIXCAS.DOT` |
| `tools/installer/` | `INSTALL.NEX`, the installer (C, z88dk; host tests with `make test`) |
| `tools/dw/`, `tools/os9dw/`, `tools/pi/` | DriveWire server for the tests, OS-9 DriveWire images, Pi check script |

## Building the bitstreams

Vivado 2023.1 or later (the free Standard edition covers the xc7a35t).
In a Vivado Tcl console, with no project open, run `tools/vivado/build.tcl`
once per core; the variant comes from Tcl variables:

| core | settings | output |
|---|---|---|
| Dragon | (none) | `build/ks3/` |
| CoCo | `set D32_MACHINE coco` | `build/coco/` |

Each run ends with `WNS=... WHS=...`; both must be >= 0 or the bitstream
must not be used. Batch: `D32_MACHINE=coco vivado -mode batch
-source tools/vivado/build.tcl`. (`D32_FB=1` builds the frame buffer
fallback; it is not shipped: known faults in docs/ISSUES.md.) Then `sh tools/next/release.sh <version>
build out` writes the two zips (no ROMs), `INSTALL.NEX` (needs z88dk) and
a source zip. Full
details: docs/BOARD.md.

## Running the tests (Linux)

Needs Verilator 5, gcc/g++, make, python3, yosys, and the XRoar 1.12.1
source (built by `tools/xroar-ref/build.sh`; `D32_REF` points at the
reference directory). Some tests also need ROMs in `roms/` and OS-9 disk
images, which are not in the repository. `sh tools/gates.sh smoke` runs the
quick suite; docs/ARCHITECTURE.md describes the rest.

## Hardware evidence wanted

The SAM and VDG are behavioural ports of XRoar's models, matched tick for
tick, not gate-level reconstructions of the silicon. The rule is "XRoar
wins unless we have hardware evidence", so captures from real Dragons and
CoCos that disagree with XRoar are very welcome (see docs/ISSUES.md).

## Credits and licence

Authors: Claude Opus and Ian Wellock. Reference: XRoar by Ciaran Anscomb.
Includes Greg Miller's 6809 core (BSD, modified), official ZX Next board
files (GPLv3), PicoRV32 (ISC) and ChaN's FatFs (BSD-style). Beta testing:
James Williams, Julian Brown, Steve Payne and Tim Gilberts. Full credits are in docs/RELEASE-NOTES.md.

Licence: GNU GPL version 3 (`LICENSE`, `COPYING`). ROM images are not part
of D32Next and are not covered by this licence.
