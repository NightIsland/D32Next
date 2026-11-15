# Investigation: M17 NextDOS and disk images streamed from the SD card

15 Nov 2026 (research thread; user requests of 7 Nov and 15 Nov). Docs only:
nothing here was simulated.

Short answer:
- **Streaming is the cheaper and more useful half: ~45-60 h.** Keep a window
  of cylinders per drive in SRAM, let the helper fetch ahead on head steps,
  write back dirty sectors on eviction, and pause the machine (time stops for
  the Dragon) on the rare miss. Four drives then fit next to the 2 MB MMU.
  The WD2797 model and its XRoar-exact timing stay as they are.
- **A clean-room NextDOS is a large 6809 project: ~130-190 h.** It is worth
  it only for one reason: a DOS we can ship, so users need no DragonDOS dump.
  Speed is no reason (M10.3 fast disk already removes the rotational wait).
- **The SD-native features need no new hardware model.** Use the Becker
  port, which XRoar already has on the DragonDOS cartridge ($FF49/$FF4A), with
  the helper as a DriveWire server. The same port serves M15 and M18, and the
  features can be tested in XRoar against pyDriveWire.
- **Recommendation:** do streaming first (it unblocks M18 too). Do the Becker
  port + helper DriveWire server next (shared with M15/M18). Start NextDOS
  only if the user wants a DOS-free release badly enough to fund ~150 h; then
  write the clean-room spec first and implement from it.

## 1. Where we are

- The DragonDOS cartridge is modelled exactly: `rtl/wd2797.v` is a port of
  XRoar 1.12.1 `wd279x.c`/`vdrive.c`/`vdisk.c`/`dragondos.c`. The DOS ROM is
  the user's own file in page 13 (8 KiB, mirrored), docs/BOARD.md.
- Each drive is a whole image in SRAM: 46 pages (736 KiB) per drive from
  page 72 (`fw/media.c` `SLOT_DRV`, `DRV_MAX` = 0xB8000). The helper loads it
  on mount and writes back dirty 256-byte sectors 2 s after the last write
  (`flush`, dirty bitmap in the core).
- The KS3 has **4 MB** SRAM (pages 0-255). The i-MMU-nity's 2 MB takes pages
  128-255, which leaves pages 72-127 (56 pages) for disks: one drive
  (`M_DRIVES` = 1). With 512K, three drives. That is the trade-off the user
  wants gone.
- The FDC reads the image through the media port, one byte per request, with
  the byte needed before its event, >= 458 ticks (one byte time, 32 us)
  after the request (wd2797.v "Disk port").
- Turbo never shortens disk deadlines: the core drops to 1x while the FDC is
  busy (BOARD.md "CPU turbo"). Fast disk (M10.3) removes the rotational wait
  in turbo, so a sector's data is needed sooner after a search starts.

## 2. Disk images streamed from the SD card

### 2.1 Deadlines (from our WD2797 model)

| event | time in the model |
|---|---|
| step (type I, per cylinder) | 6, 12, 20 or 30 ms (r1r0; wd2797.v line 534) |
| head settle (E flag / verify) | 30 ms (MS30) |
| first image byte after a sector search starts | ~44 byte times = 1.4 ms after the IDAM; at 1x the IDAM comes 0-200 ms later, with fast disk 2 bytes later |
| one track (18 x 256 B) | 4.6 KiB; a double-sided cylinder 9 KiB |

Worst case: a one-cylinder step at 6 ms with no settle, then read sector with
fast disk: the first data byte of the new cylinder is due about 7.5 ms after
the step command. Longer seeks give 6 ms more per cylinder.

Helper side: SD SPI at 7.1 MHz (`SD_DIV_FAST` = 1; 14.2 MHz possible),
polled byte by byte, so roughly 0.4-0.8 MB/s: a 9 KiB cylinder in about
12-25 ms plus FatFs overhead. FatFs fast seek (cluster link map) keeps the
seek cost per access constant.

So one-cylinder steps can't be fetched on demand in time. They must already
be resident. A window of +-3 cylinders around the head, refilled on every
step, covers any seek: a target outside the window is >= 4 cylinders away and
the seek itself gives >= 24 ms.

### 2.2 Design

- **Core (`wd2797.v`, `dragon_core`):** replace the linear image address
  (`trk_off` = base + track x 4608) with a per-drive cylinder map: a small
  table (4 drives x 128 cylinders x 2 sides) giving an SRAM slot index and a
  "resident" bit, written by the helper. A media-port read or write of a
  non-resident track raises `miss` with the drive and track.
- **Miss = pause.** The board raises the existing `pause` (ce gated in the
  whole machine) until the helper has loaded the track. From the Dragon's
  view no time passes, so every machine-tick trace stays identical to XRoar.
  This is the safety net, not the normal path. The visible cost: the
  board's pause logic resumes only on a frame boundary, so a miss costs at
  least one frame, and today's pause shows the border colour in the active
  area (BOARD.md "Pause"). For misses that may need a "hold last frame"
  mode (frame-buffer builds have it for free).
- **Helper (`fw/media.c`):** per drive a window of slots (e.g. 12 pages =
  20 double-sided cylinders), LRU. On every head move (a new register in the
  core: cylinder, side, busy), it fetches the cylinders around the new
  position, nearest first. Before it evicts a cylinder, it writes back that
  cylinder's dirty sectors (existing dirty bitmap, now per slot). The idle
  write-back, eject and reboot flushes stay as they are.
- **Images that fit stay whole.** A 180K single-sided 40-track image (the
  common Dragon disk) is 12 pages. Only 720K images and anything larger
  stream. Write track's "grow" path (M5e) needs a free slot for the new
  cylinder, which the helper zero-fills.
- **SRAM:** 4 drives x 12 pages = 48 pages fit in the 56 left by the 2 MB
  MMU. Without the MMU, windows can be larger or whole.

### 2.3 Risks

| risk | handling |
|---|---|
| cycle-exact WD2797 timing at 1x | unchanged: the FDC's timing never waits for the helper; a miss stops the whole machine, not the FDC |
| turbo / fast disk | deadlines are in machine time (FDC at 1x); fast disk only removes rotational latency, covered by the +-3 window |
| SD latency spikes (card GC, FAT updates during write-back) | a pause, never a wrong byte; count misses on the diagnostics page |
| helper busy (menu, tape recording drain, monitor) | prefetch runs from the main poll loop; the menu already pauses the machine |
| write-back on eviction while the disk is busy | evict clean cylinders first; a dirty eviction is a short SD write, worst case another pause |
| hard-disk-sized images | not through the WD2797 (128 cylinders max); they go to M18 interfaces, which reuse the same slot cache |

Gates: a sim/system test with a deliberately tiny window (2 cylinders) so
that misses happen. It must give bus and frame traces identical to XRoar
(pauses are invisible in machine ticks). Then the existing dos/d64/os9/
fastdisk gates with the normal window.

### 2.4 Effort

| phase | hours |
|---|---|
| S1 core: cylinder map, miss/pause, head-position register | 10-14 |
| S2 helper: slot cache, prefetch, eviction write-back, grow | 15-20 |
| S3 sims: tiny-window gate, existing disk gates, os9fast | 10-14 |
| S4 hardware: SD timing, miss counter, real cards | 5-8 |
| docs (BOARD, MEDIA, GUIDE) | 3-4 |
| **total** | **~45-60** |

## 3. NextDOS: a clean-room DragonDOS-compatible DOS

### 3.1 Why, and why not

For: shipped freely under GPLv3 with the core, so disks work out of the box
(today the user supplies `ddos10.rom`), and room for SD-native commands.
Against: DragonDOS-compatible means more than the command set. Much Dragon
software calls DragonDOS ROM routines directly, by address. A DOS that matches
only the BASIC syntax breaks those programs. Exact entry-point compatibility
means studying the original's interface closely, and that is where a clean
room needs care. The FDC stays either way: OS-9, other DOSes (SuperDOS,
DOSPlus, Delta) and games with their own loaders talk to the WD2797 directly.

### 3.2 What it must cover

- **Disk format:** 18 x 256-byte sectors per track, 40/80 tracks, 1/2 sides
  (as `vdisk.c`); directory on track 20 with a backup 4 tracks lower;
  2 bitmap sectors then directory sectors of 10 x 25-byte entries, files
  as extents, continuation entries. These facts are in ToolShed's
  independently written C library
  ([libdragondos](https://github.com/nitros9project/toolshed), `libdragondosint.h`).
  A file format is not copyrightable, so this is a safe source.
- **BASIC commands:** DIR, LOAD/SAVE/RUN/CHAIN/MERGE (BASIC and binary,
  ASCII), KILL, RENAME, COPY, BACKUP, DSKINIT, VERIFY, DRIVE, FREE, PROTECT,
  BOOT, sequential and random files (OPEN, CLOSE, INPUT#, PRINT#, FREAD,
  FWRITE, LOF, EOF), DSKI$/DSKO$ and the error codes. Source: the DragonDOS
  user manual (syntax and behaviour), black-box tests in XRoar.
- **BASIC hooks:** the RAM hook vectors that Dragon BASIC offers a cartridge
  DOS, taken from our own reading of the BASIC ROM's behaviour, not from any
  DOS disassembly.
- **Machine-code interface:** the published DragonDOS entry points and
  low-level sector call, at the same addresses, so that programs which use
  them run. This is the hard part (see 3.4).
- **Boot:** BOOT loads track 0 (OS-9's `stage0_d64` path must keep working).
- **Size:** DragonDOS is 8 KiB at $C000. NextDOS may use 16 KiB ($C000-$FEFF):
  the board change is small (page 13 is read as an 8 KiB mirror today).

### 3.3 SD-native features

Done through the **Becker port** ($FF49 status, $FF4A data on the DragonDOS
cartridge, exactly as XRoar 1.12.1 `dragondos.c` decodes it; status bit 1 =
byte waiting), with the helper speaking the
[DriveWire 4 protocol](https://github.com/boisy/DriveWire/wiki/DriveWire-Specification)
(256-byte sectors, 24-bit LSN, drives 0-255, named-object mount, virtual
channels):

- `DIR "SD:/GAMES"`: card directory listings, long names shown truncated or
  scrolled.
- `MOUNT 1,"Chuckie Egg.vdk"` / `EJECT 1`: mount an image on a floppy drive
  (through the helper, as the F11 menu does) or as a DriveWire drive.
- `LOAD "SD:/basic/prog.bas"`: load files straight from FAT (ASCII BASIC,
  binaries).
- Volumes on one large image (HDB-DOS style, 256 x 160K): see M18.

Why Becker and not a new register set: XRoar supports it (`-becker`, with
pyDriveWire or DriveWire 4 on port 65504), so NextDOS's SD features can be
run in XRoar too; M15 (network) and M18 (DriveWire hard disks) use the same
port; it is a byte FIFO, a few dozen LUTs. The helper's replies arrive in
real time, as in XRoar (TCP), so programs must poll, as all DriveWire code
does. Optionally a reply can be made "instant" in machine time by pausing
until it is ready (deterministic tests).

### 3.4 Clean room

Precedents: [HDB-DOS](https://hathaway3.github.io/toolshed/firmware/hdbdos.html)
and SDC-DOS are not clean-room. Both are patched or reassembled Microsoft
Disk BASIC (ToolShed `hdbdos.asm` contains Disk BASIC's own code and
builds against the `cocoroms` equates). SuperDOS in ToolShed is a
disassembly of the 1986 Grosvenor ROM. None of them can be the basis of a
GPLv3 DOS. They show only that the approach works.

Process (two roles, kept apart):
1. **Spec writer** (may read the DragonDOS manual, run DragonDOS in XRoar,
   trace its ROM calls with our debug monitor): writes a functional spec,
   with commands, errors, file formats, the RAM it uses, entry-point
   addresses with their register contract, and timing-free behaviour. No
   code, no instruction sequences.
2. **Implementer** (never sees a DragonDOS, SuperDOS or DOSPlus disassembly
   or listing): writes NextDOS from the spec and the WD2797 datasheet.
3. **Test suite** (shared): BASIC programs and disks run in XRoar on both
   DragonDOS and NextDOS, comparing screen output and disk contents.

Record the process in the repo (spec, test logs, who saw what). Two agent
threads with separate briefs can do this. The entry-point list is the
grey zone: addresses and register contracts are an interface, but keep
them to what the manual publishes or what black-box tracing shows.

### 3.5 Effort

| phase | hours |
|---|---|
| N0 clean-room spec + test programs/disks (XRoar, headless) | 15-20 |
| N1 core DOS in 6809 asm: format, DIR/LOAD/SAVE/KILL/RENAME/FREE/DRIVE/DSKINIT/BACKUP/COPY/VERIFY/PROTECT/BOOT, error handling | 50-70 |
| N2 files: sequential + random, DSKI$/DSKO$ | 20-30 |
| N3 machine-code entry points + compatibility runs (games, utilities, OS-9 boot) | 20-30 |
| N4 SD features over Becker (DOS side; helper DriveWire server counted in M15) | 10-15 |
| N5 CoCo variant (RS-DOS-compatible? a second DOS, not costed) | — |
| packaging, docs, menu default | 5-8 |
| **total (Dragon)** | **~130-190** |

The helper DriveWire server (~15-25 h) is shared with M15/M18 and is
counted there.

## 4. Recommendation (opinion)

1. **Streaming first** (~45-60 h, after v1.0): it removes the MMU/drive
   trade-off with no change to FDC timing, and it is the base for M18's
   hard-disk images.
2. **Becker port + helper DriveWire server next** (in M15/M18): small,
   XRoar-supported, and it gives NitrOS-9 and HDB-DOS-style hard disks and
   networking at once.
3. **NextDOS only as its own decision.** The licence benefit is real, but
   ~150 h of 6809 work plus a clean-room process is more than every other
   item here. If wanted, start with N0 (the spec and tests, ~15-20 h): it
   shows how many programs depend on DragonDOS entry points before we commit
   to the rest.
