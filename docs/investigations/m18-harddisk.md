# Investigation: M18 hard disks (OS-9 and the Dragons under BASIC)

15 Nov 2026 (research thread; user question 15 Nov). Docs only: nothing here
was simulated.

Short answer:
- **The "Super Extended Basic Unravelled II" hard disk is an emulator's.**
  In the 1999 edition's foreword Walter K. Zydhek writes about the PC CoCo
  emulators he used: Jeff Vavasour's CoCo 3 emulator "would not use Double
  Sided Disks [...] Although it did have a Virtual Hard Drive for use in
  OS-9" ([SEBU II PDF](https://www.computerarcheology.com/CoCo/super-extended-basic-unravelled.pdf),
  foreword p. 2; nothing else in the book mentions hard disks). That is the
  emulator-only "VHD" device: OS-9 driver **EmuDisk** (Alan DeKok, 1996), in
  NitrOS-9 as `level1/modules/emudsk.asm`. It is not a real interface.
- **Best route: DriveWire virtual hard disks over the Becker port**, served
  by the helper from image files on the SD card. It comes almost free with
  M15 (Becker port + helper DriveWire server). XRoar supports it, and NitrOS-9
  has the driver (`rbdw`). OS-9 on both Dragons and the CoCo: yes.
- **Second route, if wanted: the Glenside IDE cartridge**, which XRoar
  emulates (`ide`, `ide-dragon`, `-load-hd0`, zero-time commands) and
  NitrOS-9 drives (`rbsuper` + `llide`, base $FF50). ~35-45 h.
- **Under BASIC on the Dragons** a hard disk needs a DOS that knows one:
  HDB-DOS (Dragon builds exist, but it is Microsoft-derived: user-supplied
  only) or our own NextDOS (M17) with HDB-DOS-style volumes.
- **M17 dependence:** DriveWire needs no streaming (the helper reads the SD
  card per request). IDE and large images want M17's slot cache (read-ahead),
  or every command costs a pause.
- **Recommendation:** DriveWire hard disks as part of M15 A (+6-10 h on top);
  IDE later and only on demand; skip SCSI, XT/MFM, the Tandy controller,
  CoCo SDC and the emulator VHD.

## 1. Known hard-disk interfaces (CoCo and Dragon)

| interface | what it is | OS-9 driver | other software | XRoar | as an SD image? |
|---|---|---|---|---|---|
| Tandy Hard Disk Controller 26-3145 (1985) | Multi-Pak slot 3, cable to a "Tandy Primary Hard Disk"; needs OS-9 2.0+ ([manual](https://colorcomputerarchive.com/repo/Documents/Manuals/Hardware/Color%20Computer%20Hard%20Disk%20Controller%20(Tandy).pdf)) | Tandy's (not in NitrOS-9) | — | no | no (undocumented register set) |
| Burke & Burke CoCo XT / XT-RTC | adapter for a PC/XT 8-bit MFM controller card + MFM drive ([manual](https://colorcomputerarchive.com/repo/Documents/Manuals/Hardware/CoCo%20XT%20Hard%20Disk%20Interface%20v2.4%20(Burke%20%26%20Burke).pdf)) | B&B's own | — | no | possible, but no reference |
| Disto HD-II / 4-N-1 (on the Super Controller II) | SCSI | NitrOS-9 `llscsi` (D4N1, HDII) | HDB-DOS `hdbd4n1`, `hdbdhdii` | no | no |
| Ken-Ton / LR-Tech SCSI | SCSI at $FF74 | `llscsi` (KTLR) | HDB-DOS `hdbkenton`, `hdblrtech` | no | no |
| Cloud-9 TC^3 | SCSI | `llscsi` (TC3) | HDB-DOS `hdbtc3` | no | no |
| Glenside IDE | 8-bit IDE with a latch for the high byte, $FF50 | `rbsuper` + `llide` (`defs/ide.d` SDAddr $FF50) | HDB-DOS `hdblba`/`hdbchs`; Fuzix | **yes** (`ide`, `ide-dragon`) | **yes** |
| Cloud-9 SuperIDE | IDE + CF, Glenside-like | `rbsuper` + `llide` | HDB-DOS | no (not checked against Glenside) | via the Glenside model, if compatible |
| CoCo SDC (Darren Atkinson) | FPGA cartridge: WD1793 emulation + block interface ($FF48-$FF4B) | `rbsuper` + `llcocosdc` | SDC-DOS; Pere's DOSPlus extender on the Dragon ([thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13970)) | **no** (NitrOS-9 immunity recipe: "XRoar has no CoCo SDC emulation") | yes, but no reference |
| MOOH (Tormod Volden) | SPI SD card + CoCo 3-like MMU + boot ROM | NitrOS-9 L2 MOOH builds, Dragon and CoCo on one card ([images](https://nitros9.sourceforge.io/mooh)) | Fuzix | **yes** (`mooh`) | yes (overlaps the i-MMU-nity) |
| NX32 (Tormod Volden) | SPI SD + bank switching | — | — | **yes** (`nx32`) | yes |
| DragonMMC (with Phill Harvey-Smith, BetaGamma) | SD/MMC cartridge with its own firmware DOS ([announcement](https://videogameperfection.com/2019/10/07/introducing-dragonmmc)) | none known | its own | no | no |
| DriveWire | virtual disks on a server, over serial or the Becker port | `rbdw` + `dwio` (`dwread_becker`, `dwread_sy6551`, bit-banger) | HDB-DOS DW flavours; DWDOS boot | **yes** (Becker) | **yes**: the helper is the server |
| Vavasour emulator VHD | emulator-only: LSN at $FF80-$FF82, command $FF83, 6809 buffer address $FF84-$FF85, drive $FF86; the emulator copies 256 bytes into 6809 RAM | EmuDisk (`emudsk.asm`, "personal use only" licence) | — | no device (XRoar reads `.vhd` image files for IDE/MOOH/NX32) | possible, but DMA into Dragon RAM and no XRoar reference |

The SCSI list follows ToolShed's HDB-DOS Makefile and NitrOS-9 `defs/scsi.d`;
CoCopedia's [hardware list](https://www.cocopedia.com/wiki/Hardware) also
names Owl-Ware (type not checked).

## 2. NitrOS-9 on the Dragons

- The current NitrOS-9 tree builds Dragon 64 Level 1 with `ddisk` (DragonDOS
  controller) or `rb1773` only (`level1/d64/bootlists`). The Level 2
  i-MMU-nity recipe (`recipes/immunity`) has MEDIA = floppy, dragon or sdc
  (CoCo SDC).
- `rbsuper`/`llide`, `rbdw`/`dwio` are plain 6809 RBF drivers. A Dragon
  build is a recipe and descriptor change (Dragon defs; Becker base $FF49
  through `BECKBASE`), not new code. D64 DriveWire builds were made in the
  community (World of Dragon, [thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=13100)).
- DriveWire LSNs are 24-bit: up to 4 GB of 256-byte sectors per drive, and
  up to 256 drives.

## 3. HDB-DOS-style volumes for BASIC

[HDB-DOS](https://hathaway3.github.io/toolshed/firmware/hdbdos.html) splits a
hard disk (or a DriveWire drive) into numbered floppy-sized volumes: DRIVE 0-3
pick the image, and DRIVE n selects one of up to 255 floppies inside it
(Dragon users describe this in the
[HDB-DOS for Dragon thread](https://archive.worldofdragon.org/phpBB3/viewtopic.php?p=10774)).
HDB-DOS itself assembles Microsoft's Disk BASIC (ToolShed `hdbdos.asm`, built
against `cocoroms`), so we can't ship it. Users can bring their own Dragon
build; with the Becker port it will run on our core as it does in XRoar.

As a NextDOS option (M17): volume n of a large image = sectors
n x 720 .. n x 720 + 719 (one 40-track single-sided Dragon disk), read over
DriveWire. On an SD card with thousands of `.vdk` files and a MOUNT
command, volumes add little except compatibility with existing HDB-DOS
images. Cost inside NextDOS: ~6-10 h.

## 4. How each candidate would be built here

### DriveWire virtual hard disk (recommended)
- Core: the Becker port (M15 A, 4-6 h). Nothing else.
- Helper: the DriveWire server opens an image file of any size as drive n
  and reads/writes 256-byte sectors on request (FatFs fast seek; a small
  read-ahead buffer). Replies arrive in real time and the driver polls, as
  with XRoar's TCP server, so no pause and no M17 cache are needed.
  Large-image support on top of M15's server: **3-5 h**.
- NitrOS-9: Dragon recipe with `rbdw` hard-disk descriptors (`/X0`...),
  booting from floppy or DWDOS: **3-5 h**, tested in XRoar with pyDriveWire.

### Glenside IDE (optional)
- Core: port XRoar's `idecart.c`/`ide.c` register model (task file at
  $FF50-$FF57, high-byte latch at $FF58, 512-byte sectors, LBA/CHS,
  `.ide`/`.img`/`.vhd` images). XRoar completes every command at once, in
  zero machine time. We get the same by pausing the machine until the helper
  has the sector, so bus traces match XRoar.
- Pause cost: the board resumes only on a frame boundary (BOARD.md
  "Pause"), so an uncached command costs up to 20 ms of wall time. That
  makes M17's slot cache with read-ahead (or a faster resume for short
  pauses) a requirement for usable speed.
- Slot: XRoar's `ide-dragon` profile replaces DragonDOS; with both, XRoar
  uses an MPI whose $FF7F register routes P2 to one cartridge
  (`mpi.c` `p2_route`). To stay exact, model that register too (4-6 h).
  Decoding both at once would be simpler, but it is a deviation.
- Effort: RTL 8-12, helper + cache use 8-12, MPI 4-6, gates against XRoar
  (Fuzix or a NitrOS-9 `llide` image) 8-12, recipe 4-6: **~35-45 h**
  (after M17 S2).

### Not recommended
- **SCSI, XT/MFM, Tandy 26-3145:** no XRoar reference, complex controller
  state, and DriveWire/IDE give the same OS-9 result.
- **CoCo SDC:** good OS-9 support, but no XRoar emulation; its WD1793 side
  duplicates our FDC.
- **MOOH:** XRoar has it, but it brings its own MMU next to the i-MMU-nity
  and a boot ROM; only if MOOH software itself is wanted.
- **Emulator VHD (the SEBU II one):** emulator-only, a DMA into 6809 memory,
  a non-free driver, no XRoar device.

## 5. Viability

| | OS-9 | Dragon under BASIC | CoCo under BASIC |
|---|---|---|---|
| DriveWire (Becker) | yes: `rbdw`, Dragon recipe needed | with HDB-DOS (user's own) or NextDOS (M17) | HDB-DOS `hdbdw3bck` (user's own) |
| Glenside IDE | yes: `llide` | with HDB-DOS (user's own) or NextDOS | HDB-DOS `hdblba` (user's own) |

## 6. Effort summary

| item | hours | depends on |
|---|---|---|
| DriveWire hard disks (helper large images + NitrOS-9 recipe) | 6-10 | M15 A (Becker + DriveWire server) |
| HDB-DOS-style volumes in NextDOS | 6-10 | M17 NextDOS |
| Glenside IDE (+ MPI register) | 35-45 | M17 S2 slot cache |

## 7. Recommendation (opinion)

1. **DriveWire hard disks with M15 A** (+6-10 h): OS-9 hard disks on both
   Dragons and the CoCo, images on the SD card, XRoar-testable.
2. **Glenside IDE only on demand** (~35-45 h, after M17 streaming): for
   Fuzix and existing IDE images.
3. **BASIC hard disks** come with NextDOS (M17) or the user's own HDB-DOS;
   no work of ours beyond the Becker port.
4. Answer to the user's question: the SEBU II driver is EmuDisk for Jeff
   Vavasour's emulator; modelling it isn't worth it.
