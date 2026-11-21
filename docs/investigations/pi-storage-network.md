# Plan: Pi-hosted hard disks and networking (Dragon 32/64, CoCo 1/2)

16 Nov 2026 (research thread; user's questions of 16 Nov). Docs only: nothing
here was simulated or built. It supersedes the recommendations of
m15-network.md and m18-harddisk.md where they differ (marked "correction").
The user's KS3 is an accelerated model, so a Pi Zero is fitted (user, 16 Nov).

## Short answer

- **One interface for both wishes: DriveWire over a Becker port, with the
  Pi as the server.** The core gets XRoar's Becker port (two registers on the
  DragonDOS / RS-DOS cartridge), and the board joins its byte FIFOs to the
  Pi's UART (GPIO 14/15). The Pi then sees an ordinary serial DriveWire
  client, so an existing server (pyDriveWire or the DriveWire 4 server) gives
  hard disks (images of any size on the Pi's microSD), virtual serial
  channels, a Hayes-style virtual modem and TCP: telnet, BBSes and file
  fetches from OS-9 and NitrOS-9. Core work is small (~10-15 h to a
  simulated NitrOS-9 boot from a Pi-hosted hard disk); no helper firmware
  in the data path.
- **Extending our FDC "in emulation" is not simpler** (opinion). The Becker
  port is already the smallest possible extension (status + data), and it
  comes with drivers, DOSes, servers and an XRoar model. A home-made FDC
  extension needs our own OS-9 driver, works with no BASIC DOS, and has
  nothing to compare against.
- **Glenside IDE stays the optional second route**, now with the Pi as the
  sector store. It is the only hard disk XRoar 1.12.1 models
  deterministically (zero-time commands), so it is the one we can prove
  bus-cycle-exact. Worth it for Fuzix, existing IDE images, or if the user
  wants a cycle-exact disk; ~30-40 h after an XRoar-compatible
  Multi-Pak Interface (the user wants one anyway, 16 Nov: ~12-20 h,
  section 6a), which the Dragons need to have DOS and IDE together.
- **Original OS-9:** the earlier write-ups looked at NitrOS-9 only. Answer
  now (section 4): no original Microware/Dragon Data OS-9 for these machines
  shipped a hard-disk or DriveWire driver we could use. NitrOS-9's `rbdw` +
  `dwio` assemble as plain Level One modules, and `rbdw` uses only F$Link,
  but `dwio` installs a virtual IRQ with F$VIRQ, which neither Dragon OS-9
  boot disk we have provides (their Clock module installs F$Time only), and
  its retry loop would then spin forever. Two cheap ways out: a small
  `dwio` patch, or a server that doesn't announce itself as DriveWire 4
  (dwio then skips the IRQ setup: disks work, virtual channels don't). To
  be proved in XRoar before we rely on it.
- **BASIC, cheapest first:** (1) the F11 menu mounts Pi-hosted floppy images
  into our four FDC drives: any DOS, unchanged, cycle-exact; (2) the user's
  own HDB-DOS (CoCo; Dragon builds exist) or DOSPlus with Pere's DriveWire
  extender: real hard-disk volumes from BASIC, nothing for us to write;
  (3) a tiny GPL "volume" utility that asks the Pi to put volume n of a big
  image into an FDC drive, giving HDB-DOS-style volumes to DragonDOS and
  RS-DOS. We ship no Microsoft-derived ROM in any of these.
- **SD streaming (M17) is not needed for hard disks or networking.**
  DriveWire and IDE move one sector per request, and the Pi answers in well
  under a millisecond. Streaming is needed for one thing only: four FDC
  drives at once with the 2 MB MMU (or three with 512K), whether the floppy
  images come from the Next's SD card or from the Pi.
- **Network:** realistic uses are OS-9 telnet/BBS, the DriveWire virtual
  modem, fetching files or images to the Pi, `dw` server commands. Text
  rates are no problem; a web browser or TLS on the 6809 is not on the table.
  The Pi needs a network itself: a Zero W, a USB adapter on its OTG port,
  or the Next's ESP8266 bridged through the FPGA. **Question for the user:
  which Pi does his KS3 have?** Keep the ESP-only path (m15 option A/B) as a
  non-Pi fallback, not built now.

## 1. What the hardware gives us

| item | fact | source |
|---|---|---|
| Pi header | all 28 Pi GPIOs reach the FPGA: `accel_io[27:0]`, LVCMOS33, pins in `rtl/board/ks3.xdc` (lines 535-562); tri-stated today (`ks3_top.v` line 230) | our tree |
| Next's own use | GPIO 14/15 = UART (with a direction swap bit), 7-11 = SPI, 2/3 = I2C, plus I2S audio (its pins not checked); every pin also plain GPIO | [NextReg 0xA0/0xA2](https://kliveide.net/en/book/app-B-nextreg-reference/), [System/Next 1.1 notes](https://www.specnext.com/system-next-1-1-rtm/) |
| Pi UART | Pi Zero: PL011 UART0 is primary on GPIO 14/15. Zero W / Zero 2 W: the mini UART is primary (PL011 drives Bluetooth) until `dtoverlay=disable-bt`; the mini UART loses characters more easily at high rates | [Raspberry Pi configuration docs, UART](https://www.raspberrypi.com/documentation/computers/configuration.html) |
| Pi UART speed in practice | NextPi runs 115200 by default; Next tools switch it to 2,000,000 baud | [pisend README](https://github.com/em00k/pisend) |
| NextPi | "a custom version of DietPi" (D. Rimron-Soutter); helper tools PiTools (`piput`/`piget`, NBN protocol), `.pisend`, `.uuencode` | [System/Next 1.1](https://www.specnext.com/system-next-1-1-rtm/), [PiTools](https://github.itlym.cn/StalePixels/PiTools) |
| Pi model on KS3 | "Pi Zero" in the accelerated review; m14 found "Zero or Zero W". Not confirmed for the user's machine | [MagPi review](https://magazine.raspberrypi.com/articles/zx-spectrum-next-accelerated-review), m14-serial.md |
| our clocks | clk_sys 28.4375 MHz (Dragon 64) / 28.6376 (Dragon 32) | ARCHITECTURE.md |

Not found: NextPi's own documentation (how its UART supervisor works,
whether the root file system is read-only, how users install packages). This
has to be checked on the user's Pi (stage P0 below).

**Link choice.** The UART is the cheapest start: ~150 LUT in the FPGA
(fractional baud generator, since clk_sys differs per machine), and no Pi
code at all, because DriveWire servers speak serial. 921600 baud is a
divisor of ~30.9 from 28.44 MHz; 2 Mbaud ~14.2 (needs the fractional
generator; error under 1%). Flow control: the PL011's CTS/RTS can sit on
GPIO 16/17 (also wired to the FPGA). The planned M8 SPI mailbox (Pi as
master on GPIO 7-11, FPGA as slave, plus an attention GPIO) is faster and
leaves the UART to NextPi, but needs our own Pi daemon. SCLK must stay
below ~clk_sys/4 (about 7 MHz) for an oversampling slave: ~0.8 MB/s raw.

## 2. Throughput, end to end

| step | rate | basis |
|---|---|---|
| NitrOS-9 `dwread_becker` read loop | 49 cycles/byte: ~18 KB/s at 0.89 MHz; a 256-byte sector ~14 ms | counted from `dwread_becker.asm` (correction: m15 said 15-20 cycles) |
| `dwwrite_becker` | 19 cycles/byte: ~47 KB/s at 1x | `dwwrite_becker.asm` |
| 16x turbo (Becker polling is CPU work; turbo stays on) | ~290 KB/s read demand | estimate |
| UART 115200 / 921600 / 2 M | 11.5 / 92 / 200 KB/s | 10 bits per byte |
| SPI mailbox at ~7 MHz | ~0.8 MB/s raw; Linux spidev adds ~0.1 ms per transfer | estimate (opinion) |
| Pi microSD, Pi Zero | several MB/s | well above every row above |

So at 1x, 921600 baud is already faster than the 6809 can take; 115200 is
slightly slower (OS-9 disk ~10 KB/s). In turbo only the SPI link keeps up.
A whole 160K floppy image over UART at 2 Mbaud takes about 1 s.

## 3. Options for hard disks, compared

| | A. DriveWire / Becker (Pi server) | B. Glenside IDE (Pi sectors) | C. Our own FDC extension | D. Helper-only DriveWire (no Pi) |
|---|---|---|---|---|
| core RTL | Becker FIFOs + UART: ~250 LUT, 1 RAMB18 | IDE task file + latch + 512 B buffer: ~500-700 LUT, 0.5 RAMB36; MPI on the Dragon (6a) | new registers, ours | as A, FIFOs to the helper |
| OS-9 driver | NitrOS-9 `rbdw`/`dwio` (patch for original OS-9) | NitrOS-9 `rbsuper` + `llide` | **write our own** | as A |
| BASIC | HDB-DOS DW (user's), DOSPlus + extender (user's), our menu/volumes | HDB-DOS LBA (user's) | none | as A |
| network | yes, same port | no | no | needs ESP AT client in the helper |
| XRoar reference | Becker decode exact; reply timing is wall-clock in XRoar (`becker.c` reads the socket on each status read), so compare byte streams, not bus cycles | **cycle-exact** (`idecart.c`, zero-time commands) | none | as A |
| SD streaming needed | no | no | no | no |
| helper firmware | none (settings row only) | none if Pi serves | — | DW server: ~1 KB over the stack guard already, needs an SRAM overlay |
| effort | 35-55 h to disks + network on hardware | ~30-40 h more (+ MPI) | 25-40 h, no ecosystem | 25-35 h + overlay |

**Correction (m18):** XRoar 1.12.1 has no `ide-dragon` profile. It has
`ide` (Glenside, base $FF50, `-cart-opt ide-addr=`, `-load-hd0/1`, 512-byte
sectors, a 256 MB image created on first use, optional Becker port), `nx32`
and `mooh` (Tormod Volden's SD-card memory cartridges, with `load-hd0` as
the SD image), and an experimental `ikon` (Ikon Ultra Drive, only with
`WANT_EXPERIMENTAL`). Becker ports exist on `dragondos` ($FF49/$FF4A),
`rsdos` ($FF41/$FF42), `ide`, `nx32`, `mooh` and `mpi`. XRoar's ROM list
tags HDB-DOS 1.4 LBA, HDB-DOS 1.4 DW3 CoCo 2, HDB-DOS 1.5 Becker CoCo 3 and
YA-DOS as IDE-cartridge ROMs (`rom.c`). On a Dragon, the IDE cartridge
needs the MPI next to DragonDOS.

**Also a correction (m18):** IDE does not need M17's slot cache. The pause
cost m18 worried about is per command and comes from the board resuming
only on a frame boundary (BOARD.md "Pause"), not from the SD card. Two
modes fix it: *exact* (pause until the sector is in the buffer; bus
trace = XRoar's, for gates) and *real-time* (BSY until the Pi answers, as a
real drive does; drivers poll BSY anyway). Real-time mode departs from
XRoar's zero-time model; the ATA standard and every real drive are the
hardware evidence that BSY time is legal (opinion: acceptable behind a
menu option, default exact in sim).

**Why not C (the user's idea).** It would work, but every piece is new:
an LBA register set, a 6809 RBF driver (~300-500 lines, 15-25 h with
tests), BASIC support (none possible without a DOS), and no reference to
check against. The Becker port costs the same RTL and brings drivers,
servers, XRoar and networking with it. Opinion: no.

## 4. Original OS-9 versus NitrOS-9

Machines: OS-9 needs 64K, so the targets are the Dragon 64 (OS-9 Level One
V1.2 and V2.0 by Dragon Data/Microware; NitrOS-9 Level 1; NitrOS-9 Level 2
with our i-MMU-nity option) and a 64K CoCo 1/2 (Tandy OS-9 Level One;
NitrOS-9 Level 1 `coco1`). OS-9 Level Two from Tandy is CoCo 3 only. The
Dragon 32 has no OS-9 unless it gets 64K or the MMU option (check whether
our D32 machine offers either).

**What original OS-9 shipped with.** The Dragon 64 OS-9 disks we hold
(`$D32_REF/os9`, V1.2 and V2.0) boot with IOMan, RBF, DDisk (D0-D3), SCF,
KBVDIO/Term, T1 (ACIA), P, Pipe and Clock: no hard-disk driver (`os9
ident` on both OS9Boot files). For the CoCo, hard disks under Tandy OS-9
came from the hardware vendors (Tandy 26-3145 with OS-9 2.0+, Burke &
Burke, Disto, Ken-Ton: m18 table); none of them is an interface we can
emulate against a reference. DriveWire 3 from Cloud-9 had its own OS-9
drivers and ROMs; we couldn't confirm which OS-9 editions they targeted
([DriveWire client docs](https://hathaway3.github.io/DriveWire/clients/coco),
[DW4 OS-9 module list](https://sourceforge.net/p/drivewireserver/wiki/OS9_Modules)).

**Can NitrOS-9's drivers load under original kernels?** From the source
(`/home/claude/ref/nitros9-src`, level1/modules):

| module | system calls used | original Level One? |
|---|---|---|
| `rbdw` (RBF driver) | F$Link only | yes in principle: the RBF driver interface is unchanged |
| `dwio` (+ `dwread_becker`/`dwwrite_becker`) | F$IRQ, F$VIRQ, F$STime, F$AProc, F$Find64, F$Send, F$SRqMem | **no as is**: on E$UnkSvc from F$VIRQ it sets the time and retries forever. The Dragon OS-9 V1.2 and V2.0 Clock modules install only F$Time (their service tables, read from the modules). But dwio installs IRQ/VIRQ only when OP_DWINIT returns 4 (DW4) or $FF (pyDriveWire); otherwise disks only |
| `scdwv` (virtual serial /N) | F$Link, F$Move, F$Send, F$Sleep, F$SRqMem | needs dwio's polling, so needs the patch |
| `clock2_dw` | F$Link | replaces the clock's time source; optional |
| `rbsuper` + `llide` | F$Link, F$SRqMem, F$SRtMem, F$Sleep, F$ID, F$Move | likely yes (Level 2 calls are under `ifgt Level-1`) |

Other risks, unverified: dwio keeps its pointers in direct-page globals
`D.DWSubAddr`/`D.DWStat`/`D.DWSrvID` (NitrOS-9 `defs/os9.d`, low direct page,
the area NitrOS-9 lists for driver use such as the FHL WD1002); original
kernels must not use those bytes. NitrOS-9 descriptors may carry fields
original RBF ignores (harmless).

**What we'd write:** a Level One build of `rbdw`, `dwio` (patched: on
E$UnkSvc, poll from the existing 50 Hz IRQ through F$IRQ instead of a VIRQ),
`scdwv` and descriptors `x0`-`x3`, `n1`-`n4` with `BECKBASE` = $FF49
(Dragon) or $FF41 (CoCo); an `os9gen` script that adds them to the user's
own OS9Boot (we never ship Microware modules). ~6-10 h, tested first in
XRoar (`-cart-opt becker` equivalent profile with DragonDOS, pyDriveWire),
then in our sim. NitrOS-9: recipes only (Dragon 64 L1 has no DriveWire
bootlist; `coco1` has `dw.bl`).

## 5. BASIC access, cheapest first

1. **Menu mounts of Pi-hosted floppies (no Dragon software).** The F11 menu
   lists a directory on the Pi and loads a `.vdk`/`.dsk` into an FDC drive
   exactly as it does from the SD card. Any DOS works (DragonDOS, SuperDOS,
   DOSPlus, RS-DOS, OS-9 floppies, games), and the FDC stays cycle-exact.
   Floppy-sized only. Needs the helper-to-Pi block path (M8) and a menu
   source switch: stage P7.
2. **The user's own DOS over Becker.** CoCo: HDB-DOS DW/Becker builds
   (XRoar's `becker` profile expects `hdbdw3bck.rom`). Dragon: HDB-DOS
   builds exist (one loads into $6000-$7FFF from tape/disk and uses
   RS-DOS-format volumes, not DragonDOS format:
   [World of Dragon](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=9260));
   DOSPlus with Pere's extender maps DragonDOS drives to DriveWire
   ([thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13970);
   the source was released as "open source and freeware", no named
   licence: ask Pere before shipping anything of it); pyDriveWire 0.6 lists
   "Dragon DosPlus support". All Microsoft- or DragonDOS-derived, so
   user-supplied. Our cost: test recipes only.
3. **Volumes into the FDC (our GPL utility).** A ~200-byte 6809 program,
   `EXEC`ed from BASIC, sends one request through the Becker port: "put
   volume n of image X into drive d". The Pi slices the volume (720 sectors
   for a 180K Dragon disk, HDB-DOS layout) and the menu path of item 1
   loads it. DragonDOS and RS-DOS then see HDB-DOS-style volumes without a
   new DOS. +4-6 h on top of item 1.
4. **Not recommended:** SuperDOS (ToolShed has a disassembly of the 1986
   ROM; not shippable, no DriveWire); our own DOS (NextDOS dropped, 16 Nov).

## 6. Networking

- **What the Dragon/CoCo can run:** NitrOS-9 `telnet`, `inetd`, `httpd`
  and the `dw` command (level1/cmds) over `scdwv` /N channels; DriveWire 4
  virtual modem (`ATDT host:port`, `tcp connect/listen`, in pyDriveWire's
  feature list); printing to the Pi (`scdwp`). BASIC terminal programs
  expect a 6551 or the bit-banger, so BASIC-side networking over DriveWire
  needs DriveWire-aware programs; few exist (opinion, not surveyed).
- **Throughput:** text at 9600-19200 baud equivalents is far below every
  link above; a 32x16 screen is 512 bytes.
- **File fetch:** done on the Pi (wget/curl), then mounted as a disk or
  dropped into a volume. TLS and HTTP only on the Pi.
- **FujiNet:** the DriveWire definitions include FujiNet opcodes ($E2/$E3)
  and `scdwv` has an SS.Fuji path. A later option if FujiNet-PC runs on the
  Pi; not costed.
- **ESP8266 (m15):** keep as the non-Pi fallback, deferred. If the user's
  Pi is a plain Zero (no Wi-Fi), the cheapest network for the Pi is a USB
  Wi-Fi/Ethernet adapter on its OTG port; the alternative is an FPGA bridge
  from the ESP UART to a second SPI-mailbox channel, so the Pi uses the ESP
  as a modem (~11 KB/s at 115200, fine for text; +6-10 h).

## 6a. Multi-Pak Interface (user, 16 Nov 23:22)

The user wants an MPI on all machines, so several cartridges work at once.
XRoar 1.12.1 `mpi.c` (416 lines) models two: the **Tandy MPI** (4 slots;
select register $FF7F, bits 5-4 = CTS route = which slot's ROM is seen at
$C000, bits 1-0 = SCS/P2 route = which slot sees $FF40-$FF5F; reading
$FF7F returns both; cartridge FIRQ follows the CTS slot) and the **RACE
Computer Expansion Cage** for the Dragon (select at $FEFF, one route for
both, no separate I/O select; a read of $FEFF selects too, with whatever
is on the data bus). I/O outside P2/CTS goes to every slot.

- **Role in this plan:** not needed for DriveWire (the Becker port lives on
  the DOS cartridge, P1-P9 work without an MPI). It is the **prerequisite
  for the IDE stage on the Dragons** (DragonDOS + IDE both decode in P2, so
  XRoar needs the MPI to have both) and for "DOS + a ROM cartridge" at once.
  Note: with XRoar's routing, only the P2-selected slot sees $FF40-$FF5F,
  so OS-9 using floppy (DDisk) and IDE together depends on drivers that
  switch $FF7F; `llide` does not. Whether real IDE cartridges decode
  without SCS is a question for the MPI write-up.
- **Cost:** RTL ~150-250 LUT (register, CTS/SCS/FIRQ routing, per-slot
  cartridge models staying as they are). SRAM: one 16 KiB page per ROM slot
  (today DOS = page 13, cartridge = page 47); two more pages fit even with
  the 2 MB MMU (one drive uses pages 72-117, the MMU 128-255, so 118-127
  are free). Menu: a slot page (slot 1-4: none / DOS / ROM file / IDE /
  ...; start slot), ~300-500 B of firmware, which must be found under the
  stack guard (or taken from a later tidy). Gates: XRoar `cart mpi` and
  `mpi-race` runs with DOS + ROM cartridge, slot switching by $FF7F/$FEFF,
  bus traces compared as for every other cartridge. **~12-20 h.**
- **Where:** stage P1m below, any time after P1; before P10.

## 7. Pi side

- **Environment:** NextPi (DietPi-based). Must check on the user's Pi:
  Pi model; free space on its microSD; whether apt works or the root is
  read-only; which service owns `/dev/serial0` (NextPi's UART supervisor),
  and how to stop it while our core runs; boot time (the Dragon must wait
  for the server: OS-9 boot retries, BASIC users wait).
- **Servers:** pyDriveWire 0.6 (Python 2 "last Python 2 edition", Python 3
  port "in progress" in Feb 2023; serial up to 921600, TCP 65504, virtual
  modem, named objects, VDK/JVC, DOSPlus;
  [repo](https://github.com/n6il/pyDriveWire),
  [announcement](https://pairlist5.pair.net/pipermail/coco/2023-February/179322.html)).
  Python 2 on a current DietPi/Debian is the risk (pyenv/pypy2 as its
  author suggests). The DriveWire 4 server (Java) is the alternative
  ([DriveWireServer](https://github.com/DriveWire/DriveWireServer)); Java on
  a Pi Zero is heavy but runs (opinion). lwwire (William Astle) was named
  in the brief; we found no current page for it, so it is not assessed.
- **Plan:** use pyDriveWire first (no code of ours). Write our own small C
  server (`d32wire`, GPLv3, ~25-35 h) only if Python 2 proves impractical
  on NextPi, or when stage P6 (SPI) needs the Pi side anyway; its scope:
  DW disk ops, named-object mount, serial channels to TCP, the volume
  request of 5.3, and the helper's block service.
- **Adding software:** users copy a release tarball to the Pi (NextPi's
  `.pisend`/`piput`, or scp if the Pi has a network) and run an install
  script; images go in one directory on the Pi's card.

## 8. Stages

Sim = Verilator + testbench (the testbench or host software plays the Pi);
XR = XRoar 1.12.1 runs; KS3 = real board; Pi = real Pi. "Pi" stages run on
the user's machine once it arrives (it has the Pi). Hours are agent hours.

| # | stage | needs | h | depends | gate / test |
|---|---|---|---|---|---|
| P0 | Facts on the user's Pi: model, NextPi version, apt, serial owner, boot time; try pyDriveWire there | Pi (user, 15 min with a script we write) | 1-2 | — | a short report |
| P1 | Becker port in `dragondos`/`rsdos` decode ($FF49/$FF4A, $FF41/$FF42, as XRoar), 1 KB FIFOs each way, menu row "Becker: off / Pi" (off by default) | Sim | 5-8 | — | all short gates + smoke unchanged with it off; new `becker` sim: testbench server answers OP_DWINIT/OP_READEX; NitrOS-9 D64 boots from `x0` |
| P1m | XRoar-compatible MPI (Tandy $FF7F, RACE $FEFF), ROM slots in SRAM, slot menu page (6a) | Sim, XR | 12-20 | P1 | all gates unchanged with no MPI; XRoar trace equality with DOS + ROM cart in slots, slot switching |
| P2 | Board UART on GPIO 14/15 (+CTS/RTS 16/17), fractional baud 115200-2M; FIFO-UART bridge; host pyDriveWire on a pty attached to the sim | Sim | 6-9 | P1 | NitrOS-9 boot from a pyDriveWire-served hard disk image at 921600; byte stream equals XRoar's `BECKER IN/OUT` log for the same boot |
| P3 | NitrOS-9 recipes: D64 L1 + Dragon L2 (i-MMU-nity) with `rbdw`/`x0-x3`/`scdwv`, `BECKBASE` $FF49; CoCo1 `dw.bl` with Becker | XR, Sim | 5-8 | P1 | boot + `dir /x0` + write/verify in XRoar and in sim; os9 gates unchanged |
| P4 | Original OS-9: Level One modules + `dwio` patch; os9gen script for the user's Dragon OS-9 V1.2/V2.0 (and Tandy L1 if he has it) | XR, Sim | 6-10 | P3 | V1.2 and V2.0 boot from floppy, `/x0` mounted, file copy both ways, no hang without a server |
| P5 | KS3 + Pi bring-up of the UART link: NextPi setup, error rate at 921600 and 2M, real boot from Pi disk | KS3, Pi | 4-8 | P2, P0 | 1 MB copy round trip without error; measured KB/s at 1x and 16x |
| P6 | Network: pyDriveWire virtual modem/TCP; NitrOS-9 `telnet` to a BBS, `dw` commands | XR, then KS3+Pi | 4-8 | P3 (P5) | XRoar telnet session scripted; then on hardware |
| P7 | M8 SPI mailbox (FPGA slave, attention GPIO) + Pi daemon `d32wire` minimal (Becker channel + block channel); UART left to NextPi | Sim, then KS3+Pi | 20-30 | P2 | sim: testbench SPI master; Becker traffic identical to P2 over SPI; hardware: turbo read rate >= 250 KB/s |
| P8 | Menu mounts of Pi floppies (5.1) + volume utility (5.3): helper block client as an SRAM overlay (d32mon precedent) | Sim, then KS3+Pi | 15-22 | P7 | sim: menu mounts a Pi image, dos/d64 gates pass from it; volume switch from BASIC |
| P9 | BASIC with user DOSes: HDB-DOS (CoCo, Dragon), DOSPlus + extender, recipes in GUIDE | XR, Sim | 3-5 | P1 | each boots and lists a DW drive in XRoar and sim (user's ROMs) |
| P10 | (optional) Glenside IDE, Pi-backed, exact + real-time modes | Sim (XR exact), then KS3+Pi | 30-40 | P7, P1m | bus trace = XRoar for a NitrOS-9 `llide` boot in exact mode |
| P11 | (deferred) non-Pi fallback: helper DW server or ESP channels (m15) | Sim, KS3 | 25-45 | P1 | m15 gates |

**Totals:** hard disks + network on hardware (P0-P6): ~31-53 h, of which
~22-35 h is sim/XRoar work that needs no KS3. Adding SPI and Pi floppies
(P7-P9): +38-57 h. MPI (P1m): +12-20 h. IDE optional (after the MPI):
+30-40 h.

**Without the KS3:** P1, P1m, P2-P4 and the sim halves of P6-P10 run now. P0, P5
and the hardware halves need the KS3 with its Pi.

Per CLAUDE.md, every stage branch runs its targeted short gates + smoke
after a rebase onto master; the new `becker` sim joins the system area.

### As built: P3 and P4 in XRoar (17 Nov, branch os9dw)

Everything in `tools/os9dw/` (GPLv3; no NitrOS-9 or Microware code
committed, images generated locally). Proved in XRoar 1.12.1 only; the sim
halves wait for the core's Becker port (P1, built in parallel).

- **Server.** pyDriveWire 0.6 doesn't run here (Python 2 only, no python2
  on the host). `dwserver.py` is our own small DriveWire 4 server, written
  from the DriveWire specification: disk ops (READEX/REREADEX, WRITE/REWRIT
  with checksums, GETSTAT/SETSTAT), DWINIT (answers 4, as DW4), a fixed
  OP_TIME, virtual serial (SERREAD "nothing", SERWRITE, FASTWRITE,
  SERWRITEM to `n<port>.txt`, SERINIT/TERM, SERSETSTAT incl. SS.ComSt),
  named-object mount "not found"; `--mute` = an enabled Becker port with
  nothing answering. TCP for XRoar's `-cart-becker` port; on the Pi it
  would need a serial front end (or pyDriveWire, P0).
- **XRoar runs real time.** XRoar's Becker port is wall-clock: at
  `-no-ratelimit` (~1500x) one server round trip costs 0.1-0.3 emulated
  seconds, against dwread's ~0.4 s timeout. `run.sh` therefore runs XRoar
  rate-limited; a scenario takes 1.5-2 min. Disk contents are compared, not
  traces.
- **dwgen.sh** (the os9gen-style script): assembles `rbdw`, `dwio`
  (`BECKER`, `BECKBASE` $FF49 / $FF41), `X0`-`X3`, `scdwv`, `N`, `N1`-`N4`
  from the user's NitrOS-9 checkout (Level 1, or Level 2 for the immunity
  build) and appends them to the disk's OS9Boot, replacing earlier copies.
  It writes the RBF structures itself: ToolShed's `os9 gen` allocates
  first-fit and fragmented OS9Boot on the nearly full V1.2 disk ("boot is
  fragmented", disk changed anyway); the original kernels need it in one
  piece. The kernel track is untouched.
- **`os9l1.patch`** (Level One only; NitrOS-9 takes the old paths):
  1. *Direct page* (found in XRoar, not by the source review): the original
     kernels clear their globals from D.FMBM ($20) up only, so
     `D.DWSubAddr` ($0C-$0D) holds what DragonDOS left (non-zero) and rbdw
     skipped linking dwio and jumped into garbage (DIR /X0 hung without a
     single Becker access). rbdw and scdwv now F$Link dwio and set it up
     unless `D.DWSubAddr` already holds dwio's entry point. Otherwise no
     clash: no system module of the original boot files or kernels (V1.2,
     V2.0, Tandy V1.00-V2.01) addresses $0B-$0F (static scan of the
     disassembly; the hits were data tables), and the runs pass.
  2. *F$VIRQ*: which clocks have it (disassembly): Dragon V1.2 and V2.0
     and Tandy V1.00/V1.01 no (their tick routine updates the time and jumps
     through `D.Clock`); Tandy V2.00/V2.01 yes (its clock polls a VIRQ table
     at D.CLTb, like NitrOS-9's). On E$UnkSvc dwio now calls F$Time +
     F$STime once (starting the clock without losing the user's time; the
     NitrOS-9 default time if none was set) and retries; if F$VIRQ is still
     unknown it hooks `D.Clock`: every tick it counts dwio's poll interval
     (the VIRQ packet's count/reset, so the poll-rate logic is unchanged),
     calls the poll routine and jumps on to the kernel's tick routine.
     *Correction to section 4:* "poll from the existing 50 Hz IRQ through
     F$IRQ" doesn't work on these kernels: their VSYNC tick never reaches
     the IRQ polling table (KBVDIO/CCIO and the clock handle it and go to
     D.AltIRQ / D.Clock); the F$IRQ entry is still installed, harmlessly.
- **NitrOS-9 recipes** (`nitros9.sh`): `coco1` = upstream recipe
  `coco/dw` (dw.bl: boot_dw, DD on DriveWire drive 0, clock2_dw) with
  `BECKER=1`, plus `X0`, rb1773 + `D0`, scdwv + `N`-`N4`: the CoCo boots
  from a floppy holding only the kernel track (Disk BASIC `DOS`), the rest
  over DriveWire. `dragon-l2` = our L2 build (tools/os9l2/build.sh) +
  `dwgen.sh dragon-l2`. Dragon 64 Level 1: the current tree has no recipe;
  ours (the CoCo recipe's shape with the d64 modules, kernel track on track
  34 loaded by stage0_d64 since $1019 bytes don't fit the boot area) built
  but hung after "NITROS9 BOOT", so it was dropped: `dwgen.sh dragon` on an
  existing D64 NitrOS-9 Level 1 disk (the user's V3.2.5 NITR09.DSK) instead.
- **Gate** `tools/os9dw` (`short` per branch, `all` in the full tier; area
  table in tools/gates.sh): `test.sh` boots each system from its floppy,
  types `DIR /X0`, `COPY /D0/DWT /X0/S1`, `COPY /X0/S1 /D0/S2`,
  `COPY /D0/DWT /N1`, `DIR /X0`, and checks S1 and S2 against DWT, DWT on
  channel 1 at the server, and that dwio's poller ran; `-ns` scenarios use
  a server that never answers: `DIR /X0` fails, the next floppy COPY must
  complete. Missing ROMs, OS-9 disks or NitrOS-9 checkout: SKIP.

**Results (XRoar 1.12.1, 17 Nov; `sh tools/os9dw/test.sh`, all PASS):**

| scenario | system | boots | `/X0` | copy both ways | `/N1` | poller | no server (`-ns`) |
|---|---|---|---|---|---|---|---|
| n9coco1 | NitrOS-9 L1 coco1, kernel track on floppy, rest over DW | yes | yes | yes | yes | VIRQ | - |
| n9l2 | NitrOS-9 L2 Dragon 64 + i-MMU-nity | yes | yes | yes | yes | VIRQ | - |
| n9d64 | NitrOS-9 L1 V3.2.5 D64 (NITR09.DSK) + dwgen | yes | yes | yes | yes | VIRQ | - |
| v12 | Dragon Data OS-9 L1 V1.2 | yes | yes | yes | yes | D.Clock hook | read error 244, no hang |
| v20 | Eurohard OS-9 Nivel I V2.0 | yes | yes | yes | yes | D.Clock hook | read error 244, no hang |
| t100, t101 | Tandy OS-9 L1 V1.00, V1.01 | yes | yes | yes | yes | D.Clock hook | read error, no hang |
| t200, t201 | Tandy OS-9 L1 V2.00, V2.01 | yes | yes | yes | yes | Tandy VIRQ | read error, no hang |

"copy both ways": a 2 KB file floppy -> /X0 -> floppy, byte-equal on both
images; "/N1": the file copied to /N1 arrives at the server; "poller":
OP_SERREAD polls seen (D.Clock hook = os9l1.patch). V2.01's system disk
needs files moved for the boot file to stay contiguous (GUIDE). Open: the
sim halves (P1 Becker port in the core, P2 UART); the Dragon 64 NitrOS-9
Level 1 recipe from source; `/N` wildcard and reading from virtual
channels are not tested (our server never sends channel data; P6).

## 9. Risks

| risk | handling |
|---|---|
| LUT/BRAM: Dragon ~14.8k LUT of 20,800, 38.5/50 BRAM, WNS +2.4 ns | P1+P2 ~250 LUT + 1 RAMB18; P7 ~250 LUT; IDE ~600 LUT. Run a Vivado build after P2 and P7; IDE only with margin |
| helper firmware (stack area 1 KB over the 3 KiB guard) | the Pi path keeps the helper out of the data path; P8's client goes in an SRAM overlay like `d32mon.bin`; only a settings row in the main image |
| Becker FIFO overflow (no TX-full status in the Becker protocol) | 1 KB FIFOs cover the largest DW transfer (OP_WRITE 262 bytes); CTS/RTS to the Pi; at turbo the FPGA side out-runs a UART only in bursts that fit |
| Python 2 on NextPi | P0 checks; fall back to the Java server or our C server |
| NextPi owns the UART | stop its service while our core runs (P0); P7 frees the UART |
| original OS-9 direct-page clash, dwio patch | proved in XRoar before any sim work (P4) |
| XRoar Becker timing is wall-clock | compare byte streams and disk contents, not bus cycles; deterministic sim server for gates |
| Pi has no network | ask; USB adapter or ESP bridge |
| licence | we ship RTL, our C server, our utilities and recipes (GPLv3); NitrOS-9 modules built by the user's script; no HDB-DOS, DOSPlus, extender or Microware files |

## 10. Questions for the user

1. Which Pi is in your KS3 (Zero, Zero W or Zero 2 W)? Does it have a
   network, or should we plan a USB adapter / the ESP bridge?
2. May we install software on NextPi (pyDriveWire or our server), and stop
   NextPi's UART service while the Dragon core runs?
3. Original OS-9: do you have Tandy OS-9 Level One for the CoCo, to test
   P4 there as well as Dragon OS-9 V1.2/V2.0?
4. Glenside IDE (P10): wanted for cycle-exact hard disks / Fuzix, or skip?
   The MPI (P1m) comes first either way; Tandy MPI only, or the RACE cage
   for the Dragons too?
5. Should the Dragon 32 machine get OS-9 at all (64K or the MMU option)?

## Sources

- XRoar 1.12.1 source and manual (local `/home/claude/ref/xroar-1.12.1`:
  `src/becker.c`, `idecart.c`, `dragondos.c`, `rsdos.c`, `xroar.c` cart
  profiles, `rom.c`, `mpi.c`, `doc/xroar.texi` "Glenside IDE controller", "NX32 and
  MOOH cartridges").
- NitrOS-9 source (local `/home/claude/ref/nitros9-src`): `level1/modules`
  `rbdw`, `dwio`, `dwread/dwread_becker`, `dwwrite/dwwrite_becker`,
  `scdwv`, `rbsuper`, `llide`; `defs/os9.d`, `defs/drivewire.d`;
  `level1/d64/bootlists`, `level1/coco1/bootlists/dw.bl`; `level1/cmds`.
- Dragon OS-9 V1.2/V2.0 disks (user's, `$D32_REF/os9`), read with ToolShed.
- [NextReg reference (KliveIDE book)](https://kliveide.net/en/book/app-B-nextreg-reference/)
- [System/Next 1.1 release notes](https://www.specnext.com/system-next-1-1-rtm/)
- [pisend](https://github.com/em00k/pisend), [PiTools](https://github.itlym.cn/StalePixels/PiTools)
- [Raspberry Pi configuration: UARTs](https://www.raspberrypi.com/documentation/computers/configuration.html)
- [MagPi: ZX Spectrum Next Accelerated review](https://magazine.raspberrypi.com/articles/zx-spectrum-next-accelerated-review)
- [pyDriveWire](https://github.com/n6il/pyDriveWire),
  [v0.6 announcement](https://pairlist5.pair.net/pipermail/coco/2023-February/179322.html)
- [DriveWireServer](https://github.com/DriveWire/DriveWireServer),
  [DriveWire client software](https://hathaway3.github.io/DriveWire/clients/coco),
  [DW4 OS-9 modules](https://sourceforge.net/p/drivewireserver/wiki/OS9_Modules),
  [DriveWire specification](https://github.com/boisy/DriveWire/wiki/DriveWire-Specification)
- World of Dragon: [HDB-DOS for Dragon](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=9260),
  [DOSPlus extender for DriveWire & CoCo-SDC](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13970)
- Earlier write-ups: m14-serial.md, m15-network.md, m17-nextdos.md,
  m18-harddisk.md, next-components.md.

**Answers (user, 17 Nov 20:45).**
1. Pi Zero (no Wi-Fi). Disks over the UART need no network. Network (P6)
   then needs a USB adapter on the Pi's OTG port (if reachable inside the
   KS3) or the ESP8266 bridge: P6 waits until P0 shows what the Pi can do.
2. Yes: install software on NextPi and stop its UART service while our core
   runs.
3. Tandy OS-9 Level One V1.00, V1.01, V2.00 and V2.01 (boot + modules disks)
   are in `$D32_REF/os9-tandy` (never committed): P4 covers CoCo as well.
4. No Glenside IDE (P10 dropped): DriveWire covers hard disks. The MPI
   (P1m) stays, for several cartridges at once. Tandy MPI only or the RACE
   cage too: not answered yet (default: both, as XRoar).
5. No deliberate OS-9 work for the Dragon 32 machine; if it works through
   the MMU option, fine.

## As built: P0, P1, P2 (17 Nov, agent becker)

**P1 Becker port** (`rtl/dragon_core.v` "Becker port", input `becker`, ports
`bk_tx_*`/`bk_rx_*`; `rtl/wd2797.v` input `becker`). Decode exactly as
XRoar 1.12.1 `dragondos.c`/`rsdos.c` with `becker_port`: DragonDOS A3 = 1
(A1..0 = 1 status, 2 data: $FF49/$FF4A and the mirrors $FF4D/E, $FF59/A,
$FF5D/E), RS-DOS A3 = 0 ($FF41/$FF42, $FF45/6, $FF51/2, $FF55/6); with the
port on, the latch takes only writes with A1..0 = 0 (XRoar). Status reads
$02 while a byte waits, else $00; a data read with nothing waiting gives
$00 (`becker.c`). Two 1 KiB queues (1023 bytes usable each) in one 2048 x 8
true dual-port RAM: one RAMB18. A byte the Dragon sends with its queue full
is dropped (XRoar drops beyond its 16-byte buffer the same way; never seen:
the largest DW transfer is 263 bytes). `becker` = 0 holds both queues empty
and leaves every decode as before, so all existing gates are unchanged.
Menu: a row "Becker: off / Pi" before "Power cycle" (`fw/menu.c`, helper
register BECKER 0x50 [0], saved as `becker=`, any time, no reset). On the CoCo the list then reaches row 20,
so the ROM warning bar ("No BASIC ROM in", "No machines/... on SD") moved from
row 20 to row 2, above the list. Helper RAM (rebased on hwfix, which left
3079 bytes of stack against the 3072-byte assert): the row and setting cost
88 bytes; two static buffers are now shared to make room (media.c `path`:
the settings file name and media_roms' ROM path; `scratch`: media_init's
line, boot only, and menu.c enter()'s path), leaving 3200 bytes of stack.
The register is BECKER 0x50 (hwfix took 0x48/0x4C for the XADC).

**P2 Pi UART** (`rtl/board/ks3_board.v` "Pi UART", `ks3_top.v`): 8N1 between
the core's queues and the Pi's PL011 on GPIO 14 (Pi TXD, in) / 15 (Pi RXD,
out), RTS out on GPIO 16 (the Pi's CTS: high while < 16 bytes are free) and
CTS in on GPIO 17 (the Pi's RTS; undriven it reads low = go, the Pi's
default pull-down). Pins are driven only while the port is on. Rate:
BECKER [3:1] = 115200, 230400, 460800, 921600, 1M, 1.5M, 2M; the firmware
sets 921600 (no menu choice yet). Bit timing from a 24-bit fractional
accumulator per direction (u_inc = rate / clk_sys x 2^24, per machine
clock), receiver sampling at bit middles, framing errors dropped. A Pi
PL011 at 48 MHz set to 921600 really sends 923077 baud (+0.16 %), which the
board test uses.

**Tests.** `sim/system make becker` (tools/dw/gate.sh, in the area table):
`dec`/`cdec` = the decode on the Dragon 32 and CoCo, bus trace + frames =
XRoar's; `d64`/`coco` = NitrOS-9 L1 booted over DriveWire, COPY + CMP +
DIR, the DriveWire transactions (dwio's serial polls and clock2_dw's TIME
aside: both clock-driven, so they shift with XRoar's wall-clock replies)
and the x0 image afterwards equal XRoar's. `sim/board make becker`: the same
D64 boot through the menu-saved setting, the UART at 921600 and the
testbench server, COPY written to x0. The server is ours
(`tools/dw/dwserver.h`, also `tools/dw/dwsrv` on TCP for XRoar): there is
no Python 2 in this container (pyDriveWire 0.6 is Python 2 only and has no
licence file in its repository), so pyDriveWire was not run here.
NitrOS-9 images: `tools/dw/build.sh d64|coco` (a recipe generated over the
read-only checkout: kernel track rel krn krnp2 init boot_dw on a floppy,
OS9Boot with rbdw + Becker dwio + ddx0/x1, clock2_dw, on a 2.3 MB x0; Becker
base $FF49 / $FF41). The other agent's OS-9 DriveWire recipes (P3) may
replace it.

**Resources** (yosys synth_xilinx of ks3_top, master 6b2e97d -> this branch,
sim/gates/becker_synth.sh): Dragon +97 LUT, +144 FF, +29 CARRY4, +1 RAMB18
(7 -> 8); CoCo +250 LUT, +144 FF, +30 CARRY4, +1 RAMB18 (the same RTL:
the CoCo figure includes yosys mapping the rest differently, LUT4 -131,
LUT5 +176). Budget P1+P2: ~250 LUT + 1 RAMB18. No Vivado build yet (planned after P2 in section 9).

**P0.** `tools/pi/pi-check.sh` (POSIX sh, busybox ash, read-only): model,
OS (NextPi/DietPi or AlpineNext: `/etc/alpine-release`), apk/apt, init
(systemd or OpenRC/inittab), free space, who holds `/dev/serial0`/
`ttyAMA0`/`ttyS0` (process scan, inittab, systemd units, `console=` in
cmdline.txt) and how to free it, SPI (`/dev/spidev*`), Python 2/3,
pyserial, Java, compilers, and pyDriveWire if present. Instructions in
GUIDE "DriveWire".

**Pi server (update, 17 Nov).** New KS3s are likely to run AlpineNext
(Alpine Linux for the Next's Pi Zero / Zero W, v0.5.8 of 9 Nov 2026, M. Ware
and P. Dokos; "adds SPI mode"), which has no Python 2, so pyDriveWire may
not run on the Pi at all. A small C server is then the Pi-side choice:
**planned base: Boisy Pitre's C DriveWire server** (his DriveWire
repository's `c/`; he granted us use of his DriveWire code, see
docs/investigations/drivewire-permission.md on master), adapted for
AlpineNext/musl as a static build, instead of writing `d32wire` from
scratch. Not started (a later stage). Other references:
VCC Plus (B. Holman, GPL-3.0-or-later,
https://vccplus-git.brianholman.com/VCCPlus/VCCPlusOSS: `src/devices/
DriveWireDevice.cpp`, an emulated DriveWire/Becker device; usable as code
with credit); B. Pitre's DriveWire repository
(https://github.com/DrPitre/DriveWire: the DriveWire 4 specification and a
C server; no licence file, but usable with credit by the author's
permission, 17 Nov). The testbench server `tools/dw/dwserver.h` (C++, in the
sim's process, deterministic) stays the sim's; the other branch's
`tools/os9dw/dwserver.py` is the host server for XRoar runs.
