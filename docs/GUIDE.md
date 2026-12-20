# D32Next user guide

D32Next turns a ZX Spectrum Next (KS3) into a Dragon 32, a Dragon 64 or a
Tandy Colour Computer (CoCo) 2. It is an FPGA core: the Next's chip is
rewired to behave like the original machine's chips, cycle by cycle, rather
than running an emulator program. It was built and checked against the
XRoar emulator, which is the reference for how a Dragon or CoCo behaves.

This guide is for people who know the Dragon, the CoCo or the Next. You do
not need to know anything about FPGAs.

A note on hardware testing: the core has been tested very thoroughly in
simulation and by testers on real KS3 machines. The few points not yet
seen working on a real KS3 are marked "(to be confirmed on hardware)".

Contents

1. What you get
2. ROM files you need to supply
3. Installing on the Next
4. First start
5. Keys and hotkeys
6. The media menu (F11)
7. Disks
8. Tapes
9. Cartridges
10. Choosing ROMs, including other ROMs
11. Machine, turbo, fast disk, MMU and artefact colours
12. Video and sound
13. Joysticks
14. Settings file (d32next.cfg)
15. CPU debug monitor (F9)
16. Troubleshooting
17. Known limitations
18. DriveWire through the Pi (in development)

---

## 1. What you get

There are two cores, each in its own folder:

| folder             | core           | machines                                                      |
|--------------------|----------------|---------------------------------------------------------------|
| `machines/dragon/` | Dragon 32/64   | Dragon 32 and Dragon 64 (switch in the menu), DragonDOS       |
| `machines/coco/`   | Tandy CoCo 1/2 | a 64K Tandy CoCo 2 (NTSC), RS-DOS; runs CoCo 1 and 2 software |

Each folder contains:

* `core3.bit`: the core itself, for System/Next 26.11 firmware on a KS3;
* `core.cfg`: tells the Next firmware how to start the core;
* `core.nxi`: the picture shown by the 26.11 core browser;
* `d32mon.bin`: the CPU debug monitor (F9);
* `README.txt`: a short summary of the keys;
* `carts/`, `disks/`, `tapes/`: small test files made by us (section 4).

There are two zips, `D32Next-<version>-Dragon.zip` and
`D32Next-<version>-CoCo.zip`, each with its core's folder. Beside them
comes `INSTALL.NEX`, the installer (section 3); it is never inside a zip.
Each core folder also holds `VERSION.TXT` (the version) and
`MANIFEST.TXT` (every file with its size and CRC-32, which the installer
checks). Each zip also has `FIXCAS.DOT`, a tape fixer that `INSTALL.NEX` puts in `C:/dot` (section 8).

**Not included:** no ROMs and no disk images. The Dragon and CoCo BASIC
ROMs and the disk operating systems (DragonDOS, RS-DOS) are still under
copyright, so you need your own copies (section 2). The core will not
start BASIC without them.

The core is free software under the GNU General Public License version 3
(GPLv3).

## 2. ROM files you need to supply

Copy your ROM files into the core's folder on the Next's boot card (C:;
`INSTALL.NEX` can do it, section 3):

* Dragon: `machines/dragon/`
* CoCo: `machines/coco/`

The core reads them from there each time it starts, always from the card
the Next boots from. The menu calls that card **C: boot card** and the
other one **D: other card**, as NextZXOS does. The core never looks for its
files on D: by itself: a ROM comes from D: only if you choose it there on
the ROM page (section 10). Inside the core the cards are drives `0:` (C:)
and `1:` (D:).

The core finds the boot card by itself each time it starts. Which of the
Next's two SD slots that is (SD chip select 0 or 1) depends on the Next's
own core version, so the core looks: the card whose `machines/dragon/`
(or `machines/coco/`) holds the `d32next.cfg` the Next firmware has just
passed to it is C:; failing that, the card with the core's folder and
`core3.bit`; failing that, chip select 1. D32Next is tested on Next core
3.03.03 (System/Next 26.11); Next core 3.02.04, where the boot card is on
the other chip select, is handled the same way. Updating the Next to
3.03.03 or later is still recommended.

**One card for everything.** Keep the core folders, your ROMs and the
settings on C:. A setup that needs both cards to be in place is easy to
break by swapping or removing a card, so the core does not depend on D:
unless you have chosen something there.

The core starts with no ROMs chosen (the package cannot include them). The
installer (section 3) copies the ROM files it finds to C: and names them in the
settings file, so the core starts at once; otherwise, the first time it
starts it opens its ROM page and asks you to choose your ROM files
(section 10).

These are the standard file names. The installer and the ROM page work
with any names; upper or lower case does not matter on the SD card, and
the size must be exact.

**Dragon core** (`machines/dragon/`)

| file         | what                             | size                 | CRC-32                         | needed?              |
|--------------|----------------------------------|----------------------|--------------------------------|----------------------|
| `d32.rom`    | Dragon 32 BASIC                  | 16 KiB (16384 bytes) | E3879310                       | yes, for a Dragon 32 |
| `ddos10.rom` | DragonDOS 1.0                    | 8 KiB (8192 bytes)   | B44536F6                       | for disks            |
| `d64_1.rom`  | Dragon 64 BASIC, IC17 (32K mode) | 16 KiB               | 84F68BF9, 60A4634C or EE33AE92 | for a Dragon 64      |
| `d64_2.rom`  | Dragon 64 BASIC, IC18 (64K mode) | 16 KiB               | 17893A42 or 1660AE35           | for a Dragon 64      |

DragonDOS 1.2a (CRC-32 D4041F0A) and several other 8 KiB DOS ROMs are
also recognised; choose them on the ROM page (section 10).

**CoCo core** (`machines/coco/`)

| file           | what                                    | size  | CRC-32   | needed?   |
|----------------|-----------------------------------------|-------|----------|-----------|
| `bas13.rom`    | Colour BASIC 1.3                        | 8 KiB | D8F4D15E | yes       |
| `extbas11.rom` | Extended Colour BASIC 1.1               | 8 KiB | A82A6254 | yes       |
| `disk11.rom`   | RS-DOS (Disk Extended Colour BASIC 1.1) | 8 KiB | 0B9C5415 | for disks |

You can use other ROM files too, with any 8.3 file name (section 10). The
core checks each ROM's CRC-32 against a list of known ROMs. An unknown ROM
is still used; the menu just shows a warning.

## 3. Installing on the Next

**One card for the cores: the boot card (C:).** The Next loads the cores
from the card it boots from, which NextZXOS calls C:. Each core then reads
its ROM files, its settings file `d32next.cfg` and `d32mon.bin` from its
folder on that same card, and nowhere else. So keep `machines/dragon/` and
`machines/coco/` on C:. A copy on the other card
(D:) is never used, and it is easy to put your ROMs or settings there by
mistake and wonder why they are not used. NextZXOS's Browser cannot copy
files from one card to the other, so D32Next has an installer,
`INSTALL.NEX`, that does it.

### With the installer (recommended)

`INSTALL.NEX` needs NextZXOS 2.07 or later and a `machines` folder on the
boot card (C:). It only ever writes to C:.

1. Put `INSTALL.NEX` and the zips you want (Dragon, CoCo or both) in one
   folder on either card, for example `D:/D32Next/`. Do not unzip them.
   The zips must be the ones released with this `INSTALL.NEX` (it knows
   their exact size and checksum).
2. On the Next, open the Browser, go to that folder and press Enter on
   `INSTALL.NEX`. Every screen is 32 columns wide and says which keys
   work: the cursor keys move the highlight, ENTER chooses (or type the
   item's number), DELETE goes back one screen, BREAK quits (it asks
   first).
3. **The checks.** Before it asks anything, the installer looks at
   everything: the NextZXOS version, the zips (a damaged or wrong-version
   zip is named and not used), what is installed now (*No previous
   install*, *v1.1 is already installed*, *v1.2 is installed: repair*),
   the free space on C:, and which ROM files it can find by itself (in its
   own folder, in a zip of ROMs there, or already in the core's folder).
   If something stops the install, it says what to do. Press ENTER to go on.
4. **The choices.** It asks only what it cannot work out: *which core*
   (Dragon, CoCo or both) when two are possible; *replace it with 1.2?*
   when a newer version is installed; and your **ROM files** when it has
   not found enough. A ROM screen lists what each core needs (Dragon: a
   Dragon 32 BASIC ROM, or both Dragon 64 ROMs, and DragonDOS if you want
   disks; CoCo: Color BASIC, then Extended BASIC and Disk BASIC, both
   optional). Choose a row to open the **file chooser**: it lists folders
   and `.ROM`, `.BIN` and `.ZIP` files, starting in the folder the
   installer is in; its first item switches between the two cards, and
   **Use this folder** tests every ROM in that folder and its zips and
   sets the ones it knows. A file is recognised by its CRC-32 (the ROM
   list of the XRoar emulator) or, for an unknown version, by its
   contents. If it does not recognise a file you can still use it (Yes or
   No). ROMs your settings already name are kept and not asked again.
5. **The work.** One screen with a line for each step: unpacking (with a
   percentage), installing the core, setting up the ROM files and tidying
   up. The new core goes to `C:/machines/dragon` or `C:/machines/coco`.
   BREAK during the work asks "Stop, and put the old core back?": Yes
   undoes everything done so far. If the power fails or the card is
   removed, the next start of `INSTALL.NEX` puts the old core back.
6. **Done.** A summary of what was installed and which ROM files are set,
   then the next step ("Open the Cores menu and choose Dragon 32/64"). If
   the core was flashed to a slot, the Next asks once to update it. Press
   any key to leave.

What is replaced and what is kept: the core files (`core3.bit`,
`core.cfg`, `d32mon.bin`, `fastfp.pat`, `core.nxi`, `README.txt`,
`VERSION.TXT`, `MANIFEST.TXT`) are always replaced together. Your settings
(`d32next.cfg`), disks, tapes, cartridges, snapshots and ROM files are
kept; the package's own `d32next.cfg` and test files are added only where
you have none. ROM files are copied into the core's folder under their
standard names (`d32.rom`, `ddos10.rom`, `d64_1.rom`, `bas13.rom`, ...) and
named in `d32next.cfg`; your other settings stay. It unpacks into
`C:/tmp/d32next`, which it removes at the end. Running the installer
again is always safe: with the same version already installed and
complete it says there is nothing to do (it sets up ROMs only if a machine
has none yet), and a damaged core folder is repaired.

`INSTALL.NEX` also puts `FIXCAS.DOT` in `C:/dot` as `FIXCAS` (section 8),
replacing an older one there; a run that only sets up ROMs leaves it alone.

Instead of copying your ROMs, you can leave them on the other card and
choose them in the core's ROM page (section 10). Copying them is better:
everything the core needs is then on one card, and the core still starts
if D: is taken out.

### By hand

1. Unzip the package and copy its `machines` folder onto the root of the boot
   card (C:). It merges with the `machines` folder that is already there.
   Keep your own `d32next.cfg` if you have one.
2. Copy your ROM files into `machines/dragon/` and `machines/coco/`
   (section 2).
3. Start the core: its ROM page opens; choose your ROM files there
   (section 10). Or name them in `d32next.cfg` first (section 14).

### Starting the core

Start the core from the Next:
   * **System/Next 26.11 firmware:** the cores appear in the core browser
     as "Dragon 32/64" (maker Dragon Data, 1982) and "Tandy CoCo 1/2"
     (maker Tandy, 1980), with their details, in both the list and the
     card view, with their picture (`core.nxi`). The firmware loads
     `core3.bit` on a KS3.
   * **Older firmware** is not supported: it looks for `core.bit`, which
     the package does not include, so that a board other than the KS3 is
     never offered a KS3 bitstream. Update the Next to System/Next 26.11
     first. In the 26.11 extra cores menu (hold **C** during a hard reset)
     you can also pick a free slot (8 to 31), press SPACE to choose the
     core and flash it, then ENTER to run it. Once a core is flashed,
     NextBASIC's `.CORE` command can start it (for example `.CORE DRAGON`).

   The firmware knows a flashed core by the name inside its bitstream:
   `d32_dragon` and `d32_coco` (one per folder, so both can be flashed
   side by side).

   **Firmware 1.48 and later** (TBBLUE.FW) also reads the version in the core
   file (1.02.01 for release 1.2.1), so it shows whether a core file is an
   update to the one flashed, and a flashed core no longer needs its
   `core3.bit` on the card.

**Updating from 1.0-RC1.** The RC1 bitstreams had a long header that the
Next firmware does not accept, and all four were called `ks3_top`, so they
did not survive flashing. Copy the new `machines` folders over the old ones
(the old `core.bit` files are no longer used and can be deleted),
then flash each core again into its slot (in the cores menu: the slot,
SPACE, the core, flash) instead of starting the old slot: the core's name
has changed, so the firmware sees it as a new core. A slot that still
shows `ks3_top` can be overwritten.

The Next firmware passes your video settings from the Next's own
configuration (VGA scandoubler on or off, scanlines, HDMI sound) to the
core when it starts it. Without them the core uses VGA 31 kHz, no
scanlines and HDMI sound on.

**About `core.cfg`.** `core.cfg` has the line `resource=d32next.cfg,15`:
the Next firmware loads the core's settings file into the core's memory as
it starts it, so the core does not have to look for it. The firmware stops
with `ERROR` if `d32next.cfg` is missing, so do not delete it (the package
has one with no ROMs chosen).
Do not change the `config=14,0` line. The core loads its ROMs itself.

## 4. First start

When the core starts, it reads `d32next.cfg` (its settings file, section
14), loads the ROMs you chose, puts back the disks, tape and cartridge you
had last time, and starts the machine. You should see the normal start-up
screen within a few seconds:

* Dragon 32: `(C) 1982 DRAGON DATA LTD`, `16K BASIC INTERPRETER 1.0`,
  `(C) 1982 BY MICROSOFT`, then `OK`. DragonDOS is in the cartridge slot by
  default.
* CoCo: the Extended Colour BASIC banner, plus Disk Extended Colour BASIC
  if `disk11.rom` is there.

If no BASIC ROM is chosen yet (the first start after installing by hand),
or the chosen file is missing, the media menu opens by itself on the ROM
page with **Choose your ROM files** (section 10).

**Test files.** The package's `carts`, `disks` and `tapes` folders hold
small test files we made ourselves:

| file                      | try                                                              |
|---------------------------|------------------------------------------------------------------|
| `carts/TESTAUTO.ROM`      | load as a cartridge: it starts by itself                         |
| `carts/TESTEXEC.ROM`      | load as a cartridge, then `EXEC 49152`                           |
| `disks/TEST.DSK` (Dragon) | `DIR`, `LOAD"HELLO"`, `RUN`: prints `LOADED OK 42`               |
| `tapes/TEST.CAS` (Dragon) | `CLOAD"HELLO"`, `RUN`: prints `TAPE OK 42`; also `CLOADM"BYTES"` |
| `tapes/TESTMC.CAS` (CoCo) | `CLOADM`, then `EXEC`: prints `MC LOADED OK`                     |

They are on the boot card (C:) under the core's folder.

## 5. Keys and hotkeys

### Hotkeys

| PS/2 keyboard     | Next membrane                       | what it does                                                       |
|-------------------|-------------------------------------|--------------------------------------------------------------------|
| **F11**           | NMI + M                             | open or close the media menu (the machine pauses)                  |
| **F9**            | NMI + 9                             | stop the machine and open the CPU debug monitor; again to carry on |
| **F5**            | NMI + 5                             | quick save: a new snapshot in snaps/quick (section 6)             |
| **F6**            | NMI + 6                             | quick load: the newest quick save, after Enter (section 6)       |
| **F4** or **F12** | NMI + 4, or RESET pressed briefly   | press the machine's RESET button (see below)                       |
| **F1**            | NMI + 1, or RESET held for 1 second | leave the core and go back to the Next                             |
| **F2**            | NMI + 2                             | VGA: switch between 31 kHz and 15 kHz RGB                          |
| **F7**            | NMI + 7                             | scanlines: change the strength                                     |
| **F10**           | NMI + D                             | diagnostics screen on or off                                       |

"NMI + key" means hold the NMI button on the side of the Next and press
the key. The key itself is not passed to the machine. Holding NMI while
the core starts (in the first 2 seconds) also opens the diagnostics
screen. The diagnostics screen is a check page for the board (clocks,
ROM checksums, raw keyboard and joystick inputs). The machine keeps
running behind it, but gets no keys.

Before going back to the Next (F1), the core saves any disk or tape
changes that are still waiting to be written to the card.

F4, F12, NMI + 4 and a short press of RESET all do what the Dragon's or
CoCo's own RESET button does. Memory is kept, and BASIC decides what
happens next: if memory location &H71 holds &H55, BASIC does a warm start
and your program is kept; otherwise it starts afresh, as at switch-on. So
`POKE &H71,0` followed by RESET clears BASIC, as on the real machine.

For a true switch-off and switch-on (memory cleared, every chip reset),
choose **Power cycle** at the bottom of the media menu. The machine also
gets this cold reset when you change a ROM, the machine type, the MMU, or
the cartridge.

### Keyboard

Both the Next's own keyboard and a PS/2 keyboard work. The keys follow
their printed legends: press `"` and you get `"`, even though the Dragon
has that symbol in another place. The PS/2 keyboard uses the UK layout.

| PS/2 key        | Next key             | Dragon / CoCo key                       |
|-----------------|----------------------|-----------------------------------------|
| Esc             | BREAK                | **BREAK**                               |
| Home            | EDIT                 | **CLEAR**                               |
| cursor keys     | cursor keys          | arrow keys                              |
| Backspace       | DELETE               | left arrow                              |
| Caps Lock       | CAPS LOCK            | SHIFT + 0 (upper / lower case)          |
| Shift           | CAPS SHIFT           | SHIFT                                   |
| `^` (Shift + 6) | SYMBOL SHIFT + H     | up arrow                                |
| `[` and `]`     | SYMBOL SHIFT + F / G | SHIFT + down / SHIFT + right (as XRoar) |
| `\`             | SYMBOL SHIFT + D     | SHIFT + CLEAR                           |
| keypad          |                      | the same characters                     |

On the Next's keyboard, SYMBOL SHIFT plus a key gives that key's red
symbol, where the Dragon has it. GRAPH, TRUE VIDEO, INV VIDEO and
the DRIVE button are not used. The CoCo uses the same keys as the Dragon.

The PS/2 keyboard's lights (Caps Lock and so on) are not controlled.

## 6. The media menu (F11)

Press **F11** (or NMI + M) to open the menu. The machine pauses while the
menu is open, so a game or program carries on where it was when you close
the menu again. Press **Esc** or **F11** to close it.

### Menu keys

| PS/2 keyboard                         | Next membrane         | action                            |
|---------------------------------------|-----------------------|-----------------------------------|
| Up / Down (or keypad 8 / 2)           | cursor up / down      | move                              |
| Page Up / Page Down (or keypad 9 / 3) |                       | a page at a time in file lists    |
| Enter or Right                        | ENTER or cursor right | choose / open                     |
| Backspace, Delete or Left             | DELETE or cursor left | eject (main screen), or go back   |
| Esc                                   | BREAK                 | close the menu                    |
| Tab                                   | EXTEND                | file browser: the other card      |
| A-Z, 0-9                              | letters, digits       | type a name (New disk / New tape) |

The bottom line of the screen always shows the keys you can use, with
the PS/2 name and the Next key name where they differ (`Bksp/DELETE`,
`Esc/BREAK`, `Tab/EXTEND`). Messages
(such as "Disk inserted") appear just above it.

### Main screen

| row                        | shows                                                 | Enter                                             | Backspace               |
|----------------------------|-------------------------------------------------------|---------------------------------------------------|-------------------------|
| **Snapshots** (top row)    | NMI+5 save  NMI+6 load                                | open the Snapshots page (below)                   |                         |
| **Drive 1** to **Drive 4** | the disk in each drive, or `-`; `RO` = read-only      | choose a disk image                               | eject it                |
| **Tape**                   | the tape to play; at the right, how far it has played (e.g. `37%`) | choose a `.CAS` file                 | eject it                |
| **Cart**                   | the cartridge                                         | choose a ROM cartridge file                       | remove it               |
| **Rewind tape**            |                                                       | rewind the tape to the start                      |                         |
| **New disk**               |                                                       | make a blank disk (section 7)                     |                         |
| **Record**                 | the tape file being recorded to                       | choose a `.CAS` file to record to                 | stop recording and save |
| **New tape**               |                                                       | make a new tape file and record to it (section 8) |                         |
| **ROMs**                   | the BASIC and DOS ROM files in use                    | open the ROM page (section 10)                    |                         |
| **Machine**                | Dragon 32, Dragon 64, or Tandy CoCo 2, 64K (NTSC/PAL) | Dragon: switch between Dragon 32 and 64           |                         |
| **Artefacts** (CoCo only)  | off / on, blue/red (KBRW) / on, red/blue (KRBW)       | next setting                                      |                         |
| **Turbo**                  | 1x (0.9 MHz) to 16x (14.2 MHz)                        | next speed                                        |                         |
| **MMU**                    | off / i-MMU-nity, 512K / i-MMU-nity, 2 MB             | next setting                                      |                         |
| **Fast disk**              | off / on                                              | switch                                            |                         |
| **Fast tape**              | off / on                                              | switch (section 8)                                |                         |
| **Becker**                 | off / Pi                                              | switch (section 18; in development)               |                         |
| **Power cycle**            |                                                       | switch off and on (a cold reset, memory cleared)  |                         |

Section 11 explains Machine, Artefacts, Turbo, MMU and Fast disk.

### Snapshots

A snapshot saves the whole running machine (memory, CPU and chips, the
settings, which disks and tape are in and where the tape is) to a file, so
you can come back to exactly that moment later. Loading one continues the
program from that point, cycle for cycle.

* **F5** (NMI + 5) saves a new snapshot at once, with no questions, as
  `SNAP0001`, `SNAP0002` and so on; the screen says "Saved SNAP0007". After
  `SNAP9999` it says "Snapshot folder full".
* **F6** (NMI + 6) loads the newest quick save after asking: Enter loads,
  Delete cancels. With none it says "No quick saves".
* The **Snapshots** row (the top row of the menu: press Up on Drive 1)
  opens a page with two lines. **Save snapshot**: type a name (A-Z and 0-9,
  up to 8 characters; it starts as the name of the cartridge, else Drive 1's
  disk, else the tape) and press Enter. If `NAME.D32S` exists you are asked
  "Replace NAME?": Enter replaces, Delete goes back to the name.
  **Load snapshot** opens a list: **Undo last load**, **Quick saves (n)**
  (Enter opens the list of them, newest first; Delete goes back), then your
  named snapshots in alphabetical order.

The files are on the boot card, in the core's folder
(`/machines/dragon/` or `/machines/coco/`) under `snaps/`: your named ones
and `UNDO.D32S`, and the quick saves in `snaps/quick/`. The core makes the
folders when a save needs them. Every load first saves the machine as it
was to `snaps/UNDO.D32S`, so **Undo last load** takes you back.

Disks, tapes and cartridges are not copied into the snapshot: it names the
files, with their size and checksum. When you load, they are put back in.
If a file is missing or has changed since the snapshot, you are asked:
Enter continues anyway (a missing disk leaves that drive empty), Esc
cancels. For the tape you choose: **1** no tape, **2** keep the tape that is
in now, where it is, **3** keep it, rewound. A tape being recorded goes on
recording at the end of its file.

A snapshot is taken at a quiet moment. The tape motor may be on (a game
that loads from tape and leaves the motor running is fine, and the tape
carries on from the same place after a load), but a snapshot cannot be
taken while a disk is working or a tape is being read. After 2 seconds you
see "Busy: disk or tape active, try again", or, with the tape motor on,
"The tape is being read. Try again when it stops". The picture rolls once after a load while the video locks to
the restored machine. A Dragon snapshot needs the Dragon core and a CoCo
one the CoCo core. Snapshots need `d32mon.bin` in the core's folder.

The line above the rows shows the FPGA's own sensor readings, for example
`FPGA 43.2 C, VCCINT 1.00 V, AUX 1.80 V`: the chip's temperature and its
core (1.0 V) and auxiliary (1.8 V) supplies, read by the FPGA's built-in
XADC and updated each time the menu is drawn. The Artix-7 is specified to
85 C (commercial grade; 100 C industrial); a reading far above 60 C on a desk, or supplies
more than about 5 % off, is worth reporting. The debug monitor's `io` page
shows the same line.

### Choosing a file

Enter on Drive, Tape, Cart or Record opens the file browser. The first
time, it opens the root of the other card (**D:**), or of the boot card
(**C:**) if there is only one. After that it opens where you were last time.

* Folders are listed first (with a `/` after the name), then files, in
  name order, with their sizes.
* Enter on a folder opens it; `..` or Backspace goes up a level.
* Backspace at the top of a card shows the list of cards ("C: boot card",
  "D: other card"); Backspace there goes back to the main screen.
* Enter on a file loads it into the slot and returns to the main screen.

Any folder on either card works. Only cards that are present and readable
are listed. Folders can be up to 8 levels deep. Long file names are shown
(cut to 31 characters). A folder with more than 96 entries shows the first
96 and the note "(more files not shown)".

The cards must be formatted FAT12, FAT16 or FAT32. exFAT is not supported.

## 7. Disks

### Drives and formats

There are four drives. A disk image is loaded whole into the Next's
memory, so the drive runs at real speed with no card delays.

* **Dragon (DragonDOS):** VDK images, and raw images (`.DSK` and similar)
  of 180, 360 or 720 KiB: 40 or 80 tracks, single or double sided, 18
  sectors of 256 bytes.
* **CoCo (RS-DOS):** JVC / `.DSK` images (35, 40 or 80 tracks, with or
  without the small JVC header) and VDK images.

The largest image is 720 KiB plus its header. Other sizes are refused with
"Unknown disk image size" or "Disk image too large".

Drive 1 in the menu is DragonDOS's drive 1 (and RS-DOS's drive 0).

### Saving changes

Anything the machine writes to a disk is saved back to the image file on
the SD card:

* about 2 seconds after the last write;
* when you eject or change the disk;
* before you go back to the Next (F1).

A read-only file, or a VDK image with its write-protect flag set, is never
written. The menu shows `RO` next to it, and the machine sees the disk as
write-protected.

### New disk

**New disk** makes a blank disk on the other card (D:; the boot card C:
if there is only one) and puts it in a
drive:

1. Type a name: up to 8 letters or digits (Backspace deletes). Press Enter.
2. **Tracks:** Enter changes it. Dragon: 40 / 80. CoCo: 40 / 80 / 35.
3. **Sides:** 1 / 2.
4. **Drive:** 1 to 4.
5. Move to **Create** and press Enter.

The Dragon core makes `<NAME>.VDK`, the CoCo core `<NAME>.DSK`, in the
root folder of that card. The disk is blank: format it before use
with `DSKINIT` (DragonDOS) or `DSKINI0` (RS-DOS; the drive number to
suit). If a file of that name already exists, the menu says "File exists"
and nothing is changed.

A disk can also be formatted to a larger size than its file: the image
grows, and the whole file is saved with the new size.

If the DOS ROM is set to `none`, a disk can still be put in a drive ("Disk
set (no DragonDOS)"), but the machine cannot use it.

## 8. Tapes

### Playing a tape

Choose a `.CAS` file on the **Tape** row, then type `CLOAD`, `CLOADM`
or `SKIPF` as usual. The tape runs only while the machine's cassette motor
is on, just like a real recorder, and plays at the real speed. Tapes with
XRoar's timing information (a "CUE" section at the end of the file) play
with their original gaps and timing.

* **Rewind tape** puts the tape back to the start.
* Tape files can be up to 400 KiB.
* Only `.CAS` files are supported (no `.WAV`).
* The tape position is not remembered: after a restart the tape is back
  at the start.

### Fast tape loading

The **Fast tape** row (off by default) loads tapes almost at once, as
XRoar's "fast" tape option does. Real-time loading stays the normal way:
with Fast tape off the tape plays at real speed, exactly as on a real
machine.

* With Fast tape on, when BASIC's own tape routines read the tape (`CLOAD`,
  `CLOADM`, `SKIPF`, `OPEN "I",#-1` and data files, and programs that call
  those routines), the core works out what they would read straight from
  the `.CAS` file. A program of a few kilobytes loads in a second or two;
  the tape counter moves on just as if it had played.
* Tapes with short leaders (many archived TOSEC files) load as they are,
  without `FIXCAS.DOT`.
* Programs with their own loaders (most commercial games after their first
  part, turbo loaders, copy protection) do not use BASIC's routines; they
  still load at real speed.
* It needs a known BASIC ROM: Dragon 32, Dragon 64 (both its 32K and its
  64K mode) or Colour BASIC 1.0-1.3. With any other ROM, tapes load at
  real speed.
* In the Dragon 64's 64K mode BASIC runs from RAM, so a program can
  change or replace it. The core checks BASIC is really there before it
  takes a load over; if it is not, the tape loads at real speed.
* While a tape loads fast the machine is not exactly accurate (BASIC's
  timing differs); the loaded data is the same. The setting is saved
  (`fasttape=`).

### Tape images that will not load (FIXCAS.DOT)

Many `.CAS` files from archives (TOSEC, for example) were made for
emulators that load tapes instantly (Fast tape on loads them as they are).
Played at real speed, as on a real
machine, they give `?IO ERROR` straight away or never finish loading,
because two things a real recording has are missing:

* the leader (the run of sync bytes before the first blocks) is too short,
  so it runs out while the computer is still starting the motor;
* there is no byte after the last block, which the computer needs to
  finish reading it.

`FIXCAS.DOT`, in the root of each zip, makes a copy that loads. Open it
in the Browser: the Browser's file list appears; choose the tape and press
Enter (Space cancels). Or, once `INSTALL.NEX` has put it in `C:/dot` as `FIXCAS`
(no extension), type `.fixcas GAME.CAS` in the folder holding the tape. It
writes `GAME-fix.cas` next to the original, which it leaves alone: leaders shorter than 256 sync bytes are lengthened
to 256 (a real `CSAVE` writes about 230), an end byte is added, and every
block is copied unchanged. A tape that needs nothing gets "Nothing to fix".
It works for Dragon and CoCo tapes alike (tested on a KS3 with two
archived CoCo tapes that failed before).

### Recording (CSAVE)

The core can record the machine's cassette output (`CSAVE`, `CSAVEM`, or
a program's own tape saver) into a `.CAS` file:

* **New tape:** type a name (up to 8 letters or digits) and choose
  **Create**. This makes an empty `<NAME>.CAS` in the root of the other
  card (as New disk) and gets it ready to record. Then type `CSAVE"NAME"` (or similar).
* **Record:** choose an existing `.CAS` file to record to. Note XRoar's
  rule: a file made by the core or by XRoar (with a CUE section) is
  **added to**; any other `.CAS` file is **overwritten** from the start
  when recording begins.

The recording is saved to the card about 2 seconds after the cassette
motor stops, when you press Backspace on **Record** (which stops
recording), and before you go back to the Next. A recording can be up to
128 KiB; beyond that the menu says "Recording: data lost".

The same file cannot be on the Tape and Record rows at once. To load what
you recorded, stop recording (Backspace on Record) and choose the file on
the Tape row.

### Real cassettes (EAR and MIC)

You can also use the Next's EAR socket to load from a real cassette player
(or a phone or computer playing a tape recording), and the MIC socket to
save to one. Both work on a KS3: original tapes load through EAR, and
programs saved through MIC (to a cassette recorder, or recorded on a PC)
load back.

## 9. Cartridges

Choose a ROM cartridge file of up to 16 KiB (4, 8 and 16 KiB are the usual
sizes) on the **Cart** row. A smaller image repeats through the cartridge
area ($C000-$FEFF), as a smaller ROM chip does on a real cartridge. The
machine restarts with the cartridge in place (a cold reset, so memory is
cleared), and a cartridge that starts itself does so.

Backspace on **Cart** removes the cartridge and restarts the machine.
With no cartridge loaded, the disk controller with its DOS ROM sits in the
cartridge slot, as on a real machine with a disk interface plugged in.

Only plain ROM cartridges are supported.

## 10. Choosing ROMs, including other ROMs

### The ROM page

Select **ROMs** on the main screen and press Enter. The ROM page shows one
machine and only that machine's ROM sockets, each with the file in use:

| Dragon core                                   | CoCo core                  |
|-----------------------------------------------|----------------------------|
| **Machine**: Dragon 32 or Dragon 64           | **Machine**: the CoCo (fixed) |
| **BASIC ROM**: 16 KiB (Dragon 64: **BASIC ROMs**, IC17 + IC18, 16 KiB each) | **Color BASIC**: 8 KiB |
| **DOS ROM**: 8 KiB                            | **Ext. BASIC**: 8 KiB      |
|                                               | **DOS ROM**: 8 KiB         |

The page is titled **Choose your ROM files**; the footer reads
`ENTER: choose  DELETE: go back`, and the title bar shows `NMI+M/F11 close`
(the screens show the NMI key first: the Next's membrane keyboard has no
function keys). A line with no file says `not set` and what it means:
`needed to start` (the BASIC ROM; a Dragon 64 says `two files needed`) or
`optional` (the DOS ROM, and on the CoCo Ext. BASIC; the CoCo's DOS ROM says
it needs Ext. BASIC). A note says you only need ROMs for this machine.

On the Dragon, Enter on the **Machine** line switches between Dragon 32 and
Dragon 64, as the **Machine** row of the main screen does (saved, ROMs
loaded, cold reset), and the page then shows the other machine's ROM lines.
If that machine has no BASIC ROM yet, the page stays open and says `not set`.
Each Dragon keeps its own BASIC ROM setting.

Enter on a line lists:

* `none` (DOS ROM line only): no DOS at all;
* the folders, and every file of the right size, in the core's folder
  (`machines/dragon/` or `machines/coco/`).

Enter on a file chooses it. The core saves the choice, loads the ROMs and
restarts the machine with a cold reset (memory is cleared), then shows the
ROM page again.

**ROMs from another folder or card.** Enter on a folder opens it.
Backspace goes up a folder; from the core's folder it goes to the list of
cards (C: and D:), and from there back to the ROM page. So you can take a
ROM from any folder on either card. A ROM outside the core's folder is
saved with its path (`/ROMS/D32.ROM` elsewhere on C:, `1:/ROMS/D32.ROM` on
D:; up to 39 characters); the page shows its file name, with `D:` in front
for a ROM on the other card (for example `D:D32.ROM`). A ROM on D: is
used only because you chose it there, and only while that card is in:
copying it to the core's folder on C: is better (section 3).

**Dragon 64 pairs.** A Dragon 64 needs two ROMs. You choose the IC17 file;
the core finds the IC18 file by name: the IC17 name with its last `1`
changed to `2`. For example `d64_1.rom` goes with `d64_2.rom`, and
`BAS64_1.ROM` with `BAS64_2.ROM`. If there is no such file, the machine
stays a Dragon 32 and the menu says so. You can name a different pair by
hand in `d32next.cfg` (`d64rom1=` and `d64rom2=`, section 14).

After a choice, the page shows the card's short (8.3) file name, which is
what is saved (with the card and folders when it is not in the core's
folder). The Dragon 64's IC18 file is looked for in the same folder.

There are no built-in default names: to go back to the standard ROMs,
choose them (for example `d32.rom`) from the list.

### Other ROMs

Other BASIC or DOS ROMs, such as an enhanced or patched Dragon 32/64 BASIC
or another ROM revision, work with D32Next as your own files. They are not
part of D32Next and are not included in the package. To use one:

1. Copy the ROM files into `machines/dragon/` on the boot card (C:). For
   the Dragon 64 version, make sure the two files are named as a pair
   (the IC18 name is the IC17 name with its last `1` changed to `2`).
2. Press F11, select **ROMs**, press Enter.
3. Choose the Dragon 32 file on the **Dragon 32** line, or the IC17 file
   on the **Dragon 64** line.

The menu will show "unknown CRC" for these files. That is only a note that
the file is not one of the standard ROMs; it is used normally.

## 11. Machine, turbo, fast disk, MMU and artefact colours

### Machine (Dragon core)

Enter on **Machine** switches between Dragon 32 and Dragon 64. The core
saves the choice, loads the ROMs and restarts the machine with a cold
reset. The machine's clock also changes (the two machines had slightly
different crystals), so your screen may blank for a moment while it
re-syncs. A Dragon 64 needs both of its ROMs (section 2); without them it
stays a Dragon 32 and the menu says why. On the Dragon 64, `EXEC` (with no
address) starts its 64K mode.

The CoCo core is always a 64K CoCo 2. Switching between the Dragon and the
CoCo means starting the other core from the Next.

### Turbo

**Turbo** speeds up only the CPU: 1x (0.9 MHz, normal), 2x, 4x, 8x or 16x
(14.2 MHz). Each Enter moves to the next speed; the setting is saved, and
it changes at once, without a reset.

* The picture, the 50/60 Hz interrupt, `TIMER`, and disk and tape timing
  stay at normal speed.
* The core drops back to 1x by itself while the cassette motor runs, while
  the disk controller is busy, and during a reset, so loading and saving
  work at any turbo setting.
* Anything that counts time with a CPU loop runs faster: `SOUND`, `PLAY`,
  some games and timed loaders. Use 1x for those.
* At 1x the machine is exactly as accurate as without turbo.
* Fast FP: above 1x, BASIC's floating-point multiply uses a faster routine
  of ours (BASIC with `SIN`, `SQR`, `*` runs about 1.6 times faster on top of
  the turbo). The results are exactly the same. The Turbo row then shows
  "+FP". It needs `fastfp.pat` and `d32mon.bin` from the package in the
  machine folder and a standard ROM (Dragon 32 BASIC, Dragon 64 32K mode,
  CoCo Colour BASIC 1.3); with another ROM it is simply not used. It takes
  effect at the next BASIC statement.

### Fast disk

**Fast disk** removes the wait for the disk to turn to the right sector,
so disk work is much quicker: copying a long DragonDOS file takes under
half as long at 1x. It works at every Turbo setting, 1x included, and is
off by default.

* The data is the same; only the waiting is gone. The disk still sends
  its index pulses, so DOS commands and OS-9 work as usual.
* While Fast disk is on, disk timing is not that of a real drive, so the
  machine is no longer exactly accurate at 1x. Software that times the
  disk itself (some copy-protected loaders) may need it off.
* With Fast disk off, 1x is exactly as accurate as a real machine.

### MMU (i-MMU-nity)

**MMU** adds an i-MMU-nity style memory expansion: 512K or 2 MB of RAM in
8K pages. It is meant for NitrOS-9 Level 2 on the Dragon 64. Ordinary
BASIC software does not need it; leave it off.

The extra memory comes from the space the disk drives use:

* 512K: drives 1 to 3 remain;
* 2 MB: only drive 1 remains.

Changing the MMU ejects (and saves) the disks in drives that are no longer
available, then restarts the machine with a cold reset. Choosing a disk for
an unavailable drive gives "Drive off: SRAM used by the MMU".

### Artefacts (CoCo core)

Many CoCo games use "artefact colours": on an NTSC television, the fine
black-and-white patterns of PMODE 4 show as blue and orange. The
**Artefacts** row sets this:

* **off**: plain black and white;
* **on, blue/red (KBRW)**: the usual setting (the default on the NTSC CoCo);
* **on, red/blue (KRBW)**: the colours swapped. A real CoCo could start
  with either; if a game's colours look wrong, try this one.

## 12. Video and sound

### HDMI

| core        | HDMI picture     |
|-------------|------------------|
| Dragon      | 720 x 576, 50 Hz |
| CoCo (NTSC) | 720 x 480, 60 Hz |

The picture is locked to the machine's own timing, so every frame is shown
once, with no stutter and almost no delay. To do this the signal is very
slightly non-standard (624 lines instead of 625 for the Dragon, 524
instead of 525 for the CoCo). Every tester's screen has accepted it, on
many different monitors, but a very strict one might not.

If your screen shows "no signal", "unsupported" or a rolling picture with
the core, please report it (the display's make and model): a fallback
version with a fully standard signal exists in the source code, but it has
known faults and is not in the package (section 16).

### VGA and RGB

The VGA output carries a 31 kHz picture by default. Press **F2** (or NMI +
2) to switch to 15 kHz RGB for a TV or monitor that needs it, and again to
go back. The starting setting comes from the Next's own scandoubler
setting. HDMI is unaffected. (15 kHz is to be confirmed on hardware.)

The 31 kHz picture is the standard 720 x 576 at 50 Hz for the Dragon (and
a PAL CoCo) and 720 x 480 at 60 Hz for the NTSC CoCo. Some cheap PC
monitors have no preset for the 50 Hz mode and show the Dragon's picture
shifted to the right or cut off (section 16).

### Scanlines

**F7** (or NMI + 7) changes the strength of the scanline effect on HDMI
and 31 kHz VGA: every second line is dimmed a little, more, or most, or
not at all. The starting setting comes from the Next's own configuration.

### Colours

The colours are XRoar's default palette for each machine.

### Sound

Sound goes to the Next's audio jack and internal speaker, and over HDMI
(if HDMI sound is on in the Next's settings). On the Dragon 32 core the
HDMI sound rate is 48.3 kHz instead of 48 kHz, because the sound is locked
to the machine's clock; screens normally do not mind.

## 13. Joysticks

Atari-style joysticks and Mega Drive pads work in both joystick ports.

| Next port | machine                                     |
|-----------|---------------------------------------------|
| left      | **right** joystick (the one most games use) |
| right     | left joystick                               |

The fire button is A, B or C. The joysticks are digital, so the machine
sees each direction as fully over to one side, or centred.

## 14. Settings file (d32next.cfg)

The core keeps its settings in a plain text file on the boot card (C:):

* Dragon core: `machines/dragon/d32next.cfg`
* CoCo core: `machines/coco/d32next.cfg`

The menu writes it each time you change something; you do not need to edit
it. The Next firmware loads it for the core as it starts it (`core.cfg`,
section 3), so it must be there: the package and the installer put one in
place, with no ROMs chosen.

You can edit it by hand on a computer. One setting per line:

| key                                                  | values                                                                        | menu              |                |
|------------------------------------------------------|-------------------------------------------------------------------------------|-------------------|----------------|
| `machine=`                                           | `d32`, `d64` (Dragon core) or `coco`                                          | Machine           |                |
| `rom=`                                               | Dragon 32 BASIC, or the CoCo's Colour BASIC (e.g. `d32.rom` / `bas13.rom`)    | ROM page          |                |
| `d64rom1=`, `d64rom2=`                               | Dragon 64 IC17 and IC18 (e.g. `d64_1.rom`, `d64_2.rom`)                       | ROM page          |                |
| `ext=`                                               | CoCo Extended Colour BASIC (e.g. `extbas11.rom`)                              | ROM page          |                |
| `dos=`                                               | the DOS ROM (e.g. `ddos10.rom` / `disk11.rom`), or `none`                     | ROM page          |                |
| `artefact=`                                          | CoCo: `0` off, `1` KBRW, `2` KRBW                                             | Artefacts         |                |
| `turbo=`                                             | `0` to `4` (1x, 2x, 4x, 8x, 16x)                                              | Turbo             |                |
| `fastdisk=`                                          | `0` off, `1` on                                                               | Fast disk         |                |
| `fasttape=`                                          | `0` off, `1` on                                                               | Fast tape         |                |
| `mmu=`                                               | `0` off, `1` 512K, `2` 2 MB                                                   | MMU               |                |
| `becker=`                                            | `0` off, `1` Pi (section 18)                                                  | Becker            |                |
| `drive1=` ... `drive4=`, `tape=`, `cart=`, `record=` | `<path>                                                                       | <name>`, or empty | the media rows |

ROM names are the files' short 8.3 names (up to 12 characters) in the
core's folder, a path such as `/ROMS/D32.ROM` elsewhere on C:, or
`1:/ROMS/D32.ROM` on D: (up to 39 characters). Empty (`rom=`): not chosen
yet. If the same key is there twice, the last one counts. Media paths start
with `0:/` (C:) or `1:/` (D:), for example
`drive1=1:/GAMES/CHUCKIE.VDK|Chuckie.vdk`.

At start-up, every disk, tape and cartridge listed is loaded again. A
cartridge listed there restarts the machine once more after start-up.

## 15. CPU debug monitor (F9)

The core has a built-in machine-code monitor for looking inside a running
program. It works the same on the Dragon and the CoCo, at any turbo
setting.

Press **F9** (or NMI + 9): the whole machine stops at the end of the
current instruction and the monitor appears over the picture. Press F9
again (or type `g`) and the machine carries on as if nothing had happened.
The monitor also opens by itself when a breakpoint is reached.

The monitor needs the file `d32mon.bin` in the core's folder (it is in the
package). Without it, F9 does nothing.

### The screen

* a status line: why it stopped, the machine's tick count, and the cycles
  run since the last stop;
* the CPU registers;
* 11 lines of disassembly (`>` marks the PC, `*` a breakpoint);
* 5 lines of memory (8 bytes each, with their characters);
* the command line and a message line.

`cols 80` switches the monitor to **80 columns** (smaller characters):
the registers fit on one line, and 18 lines of disassembly sit beside 18
lines of memory. `cols 40` switches back. The choice is kept until the
Next is switched off.

### Commands

| command                                             | what it does                                                                    |
|-----------------------------------------------------|---------------------------------------------------------------------------------|
| `r`                                                 | show the registers                                                              |
| `r a=12 x=4000 ...`                                 | set registers (`a b d x y u s pc dp cc`; `cc=` as 8 letters `EFHINZVC` or dots) |
| `m addr`                                            | show memory at addr                                                             |
| `m addr = 12 34 "text"`                             | write bytes                                                                     |
| `e addr`                                            | full-screen memory editor (below)                                               |
| `f start end bytes...`                              | fill memory                                                                     |
| `mv start end dest`                                 | move (copy) memory                                                              |
| `fd start end bytes...`                             | find bytes                                                                      |
| `cmp start end dest`                                | compare two blocks                                                              |
| `d [addr]`                                          | disassemble (from the PC if no address)                                         |
| `a addr`                                            | assemble: type one instruction per line, an empty line ends (below)             |
| `b [addr]`                                          | list breakpoints, or set one (up to 8)                                          |
| `bc n`, `bc *`                                      | clear breakpoint n, or all                                                      |
| `bd n`, `be n`                                      | disable / enable breakpoint n                                                   |
| `w start [end] [r\|w\|rw]`                          | list watchpoints, or set one (up to 4): stop after a read / write in the range  |
| `wc n`, `wc *`                                      | clear watchpoint n, or all                                                      |
| `s [n]`                                             | step one instruction (or n)                                                     |
| `n`                                                 | step over a subroutine call (JSR, BSR, LBSR, SWI)                               |
| `u addr`                                            | run until addr                                                                  |
| `fin`                                               | run until the current subroutine returns                                        |
| `g [addr]`                                          | go (from addr if given)                                                         |
| `fr [n]`                                            | run one frame (or n)                                                            |
| `tk t`                                              | run to machine tick t                                                           |
| `hist [n]`                                          | the last n instructions run (default 20), with their cycles and interrupts      |
| `io`                                                | show the I/O chip registers (reading them here changes nothing) and the FPGA temperature and supplies |
| `scr`                                               | show the machine's text screen                                                  |
| `v`                                                 | hide the monitor to see the picture (any key returns)                           |
| `cols 40`, `cols 80`                                | 40 or 80 columns                                                                |
| `save "file" start end [exec] [raw\|bin\|s19\|cas]` | save memory to a file                                                           |
| `load "file" [addr]`                                | load a file into memory                                                         |
| `sym "file"`                                        | load symbols (`NAME EQU $1234` lines); `sym` alone shows how many               |
| `?`                                                 | help                                                                            |

Numbers are hexadecimal unless marked: `$` hex, `%` binary, `#` decimal.
You can use register names in addresses (`x`, `y`, `u`, `s`, `pc`, `dp`;
write `.a`, `.b`, `.d`, `.cc` for the ones that look like hex digits),
`[e]` for the word stored at e, and `+` and `-`. After `sym`, symbol
names work too (they win over hex: write `$beef` for the number), and `d`
shows them as labels and in place of addresses.

Pressing Enter on an empty line repeats `s`, `n`, `d` or `m`. Esc clears
the line, Up brings back the last command. F11 opens the media menu from
inside the monitor (for example to put in a disk before a `load`), and
returns to the monitor.

**save / load** write and read files on card `1:` (D:, the other card), or
on card `0:` (C:) if the name starts with `0:/`. Formats: `raw` (plain
bytes, the default), `bin` (a DragonDOS binary file; on the CoCo a Disk
BASIC binary), `s19` (Motorola S-records) or `cas` (a tape file that
`CLOADM` can load). The monitor saves to files on the SD card, not into a
disk image.

**Keys in the monitor:** a PS/2 keyboard uses the US layout here. On the
Next's keyboard, SYMBOL SHIFT gives the red symbols (`" : ; , . / ? = + -
* < >` and so on) and CAPS SHIFT + 0 deletes. When you type `g`, the
monitor waits until all keys are released, so the machine does not see
the Enter.

**The assembler** (`a addr`) takes one instruction per line, written as
for asm6809 or lwasm, and as `d` shows it: numbers are **decimal** unless
written `$hex` or `%binary` (`'A` is a character, `*` the current
address); `<` forces direct page (or an 8-bit offset), `>` extended (or a
16-bit offset); a plain address is extended. `fcb`, `fdb` and `fcc` put in
bytes, words and text; `;` starts a comment. The prompt shows the address,
the message line shows the bytes written; a line with a mistake stays on
the command line to be fixed. An empty line (or Esc) ends.

**Watchpoints** stop the machine after the instruction that read or wrote
the watched memory (checked on every bus cycle, as XRoar does); the
message line says which one, the address, the byte and the instruction's
address (`watch 0 W 0402=41 by 3002`).

**hist** shows the last instructions the machine ran (up to 512, oldest
first), each with the cycles it took; `-- IRQ` (or FIRQ, NMI, SWI...)
marks where an interrupt came in. Esc leaves the list.

**The memory editor** (`e addr`) fills the screen with memory from addr:
8 bytes a line (16 in 80 columns), in hex and as characters. The cursor
keys move the cursor, PgUp and PgDn move a whole screen (on the Next's
keyboard: TRUE VIDEO and INV VIDEO), and Tab (EXTEND) moves between the
hex and the character columns. In the hex column, typing hex digits
changes the byte under the cursor, one digit at a time; in the character
column, typing a character stores it. Every change is written at once.
Esc or Enter leaves the editor.

**v** hides the monitor so you can see the machine's screen. Only the
border colour shows, as the picture is not stored
(`scr` shows the text screen instead).

## 16. Troubleshooting

### Messages about ROMs

The ROM status appears near the bottom of the main menu screen and on the
ROM page.

| message                                                | meaning                                                             | what to do                                                                        |
|--------------------------------------------------------|---------------------------------------------------------------------|-----------------------------------------------------------------------------------|
| `Choose your ROM files` (the menu opens on the ROM page) | no usable BASIC ROM: none chosen yet, or the file is missing or unusable | choose your ROM files (section 10), or let `INSTALL.NEX` find and set them (section 3) |
| `BASIC: not chosen`, `DOS: not chosen, no DOS`, `D64 ROM: not chosen, D32` | nothing chosen on that line yet                     | choose a file on the ROM page (`none` for no DOS)                                 |
| `<file>: missing`                                      | the chosen file is not there (or its card, D:, is not in)           | check the name, or choose another file                                            |
| `<file>: wrong size`                                   | the file is not 16 KiB (Dragon BASIC) or 8 KiB (DOS, CoCo ROMs)     | use a correct ROM dump                                                            |
| `<file>: read error`                                   | the card could not be read                                          | check the card                                                                    |
| `..., loaded one kept` (after one of the above)        | the core keeps the known ROM it already had in memory               | fix the file when convenient                                                      |
| `..., no DOS`                                          | the DOS ROM could not be loaded; the machine runs without one       | as above                                                                          |
| `<file>: missing, D32`                                 | a Dragon 64 ROM is missing, so the machine stays a Dragon 32        | add both Dragon 64 ROM files                                                      |
| `<file>: unknown CRC 1234ABCD`                         | the ROM is not one the core knows; it is used anyway                | nothing, if it is the ROM you meant (for example another BASIC)                   |

### Messages about media

| message                                                                                                        | meaning                                                                                  |
|----------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------|
| `Disk inserted` / `Tape inserted` / `Cartridge loaded, reset` / `Ejected` / `Tape rewound` / `Recording armed` | done                                                                                     |
| Disk set (no DragonDOS)                                                                                        | the disk is in the drive, but no DOS is loaded                                           |
| Cannot open file                                                                                               | the file could not be opened                                                             |
| Unknown disk image size                                                                                        | not a disk image size the core knows                                                     |
| Disk image too large / Tape image too large / Tape file too large                                              | over 720 KiB (disk), 400 KiB (tape) or 128 KiB (record)                                  |
| Not a loadable disk image                                                                                      | the image header is not valid                                                            |
| Drive off: SRAM used by the MMU                                                                                | that drive is not available with the MMU setting (section 11)                            |
| Cartridge: 16 KiB at most                                                                                      | the file is larger than the cartridge area                                               |
| Read-only file                                                                                                 | a read-only file cannot be recorded to                                                   |
| File in the other tape slot                                                                                    | the same file cannot be on Tape and Record at once                                       |
| Empty file                                                                                                     | the file is empty                                                                        |
| Tape: CUE data too large                                                                                       | the tape's timing section is too big                                                     |
| Read error / Write error / Write-back failed                                                                   | the card could not be read or written; check the card and that the file is not read-only |
| Recording: data lost                                                                                           | the recording went over 128 KiB, or data came too fast                                   |
| File exists / Cannot create file / Type a name                                                                 | New disk / New tape: pick another name, check the other card (D:), type a name           |
| Cannot read directory / Too deep                                                                               | the folder could not be read / folders deeper than 8 levels                              |

### Other problems

* **The core does not appear or will not start:** check that the folder
  is `machines/dragon` (or `machines/coco`) on the Next's SD card and has
  `core3.bit` in it, and that the Next runs System/Next 26.11 firmware
  or later (older firmware looks for `core.bit`, which is not supplied).
* **The Next firmware shows `ERROR` when starting the core:** the core's
  `d32next.cfg` is missing from its folder (`core.cfg` loads it, section
  3). Copy the one from the package back (or any text file of that name).
* **VGA: the Dragon's picture is shifted to the right or cut off** (the
  CoCo's is fine): the monitor has no preset for 720 x 576 at 50 Hz, a TV
  mode, and guesses where the picture starts. Press the monitor's Auto (or
  Auto-adjust) button while a picture that fills the whole width is shown,
  for example `10 PMODE4,1:SCREEN1,1:GOTO10` then `RUN` (the buff border
  then lights all 720 pixels); in text mode the black border leaves it
  nothing to measure. Or use its H-position setting, or HDMI. A monitor
  with no such controls (seen on an 11-inch one) cannot be corrected.
* **No picture on HDMI:** try the VGA output, or press F10 to see whether
  the diagnostics screen appears. If the core is running but your
  display shows no picture with it, please report it, with the display's
  make and model: a fallback video mode exists in the source code
  (section 12).
* **`Settings NOT saved (C: d32next.cfg)` on the menu:** the core could
  not write its settings file in its folder on the boot card (C:): the
  card is write-protected or full, or the folder is missing. The message
  stays until a save works. Your choices still apply until the core is
  restarted.
* **A tape gives `?IO ERROR` at once, or never finishes loading:** make
  a fixed copy with `FIXCAS.DOT` (section 8, "Tape images that will not
  load").
* **New disk / New tape fail, or the browser shows only one card:** the
  core sees only cards with a FAT file system; new files go to D:, or to
  C: when there is only one card.
* **The flashed core does not start, or starts another core:** reflash it
  into its slot from this package (section 3, "Updating from 1.0-RC1").
* **F9 does nothing:** `d32mon.bin` is missing from the core's folder.
* **The debug monitor opened by itself (`BREAK` at the top):** the core
  saw F9 (or NMI + 9). Press F9 again, or type `g` and ENTER, to carry
  on; Esc does not leave it. The red reset button does nothing visible
  while the monitor is open: the Dragon resets as soon as you leave it.
  A tester saw the monitor open when he pressed PLAY on a cassette
  recorder plugged into EAR/MIC; electrical noise from the recorder's
  motor is the likely cause, so try it on batteries, or further away from
  the Next.
* **A game runs too fast or its music sounds wrong:** set Turbo to 1x.
* **Disk changes are not saved:** the file is read-only (`RO` in the
  menu) or the VDK is write-protected. Give the core 2 seconds after the
  disk stops, or eject the disk, before switching off.
* **Which card is which:** the boot card (C:) is the card the Next boots
  from, the one with `TBBLUE.FW`; the core reads its folder, ROMs and
  settings from that card only. The core finds it at start-up (section
  2), whichever SD slot it is in. A copy of `machines/dragon/` on the
  other card is never used (`INSTALL.NEX` only installs to C:; section 3).

## 17. Known limitations

* KS3 only for now.
* No ROMs or DOS are included; you need your own (section 2).
* The Dragon core is a PAL machine; the CoCo core is an NTSC 64K CoCo 2.
  No 4K/16K/32K CoCo, no CoCo 3, no Dragon Professional (Alpha).
* SD cards: FAT12/16/32 only, not exFAT.
* Disk images up to 720 KiB, tapes up to 400 KiB, recordings up to 128 KiB;
  `.CAS` tapes only (no `.WAV`); the tape position is not remembered.
* The file browser shows up to 96 entries per folder. ROM files are
  chosen and saved by their short 8.3 names.
* Turbo speeds up software timing loops (sound, some games).
* The MMU shares memory with the disk drives: 512K leaves drives 1 to 3,
  2 MB leaves drive 1 only. OS-9 boots from a disk image in a drive; there
  is no OS-9 driver for the SD card itself.
* The HDMI signal is slightly non-standard (section 12); no display has
  refused it so far.
* Debug monitor: no 80-column screen or frozen picture yet. If it stops
  the machine in the very first moments after a cold reset (before the
  first picture), the picture rolls once more when it carries on.
* The PS/2 keyboard's lights are not set.
* Still to be confirmed on a real KS3 (designed and tested in
  simulation): 15 kHz VGA.
* VGA 31 kHz: some PC monitors place the Dragon's 50 Hz picture wrongly
  (section 16).

Planned after v1.0: faster floating-point maths in turbo, the debug monitor
on the Next's Raspberry Pi Zero, and support for the Pi Zero in general.

## 18. DriveWire through the Pi (in development)

This part is being built and has only been tested in simulation. It is
described here so that you can help check your Pi.

**What it is.** DriveWire lets a Dragon or CoCo use disks and other
services held on another computer. The Pi fitted in an accelerated KS3 can
be that computer: hard-disk images of any size on the Pi's microSD card,
and later network access from OS-9. The core has a "Becker port", the
DriveWire connection XRoar and other emulators use, at the same addresses:
$FF49/$FF4A with DragonDOS, $FF41/$FF42 with the CoCo's RS-DOS. It needs the
DOS cartridge (a DOS ROM chosen on the ROM page), and the core joins it to
the Pi's serial port (921600 baud).

**The Becker row** in the media menu switches the port: **off** (the
default; the machine is exactly as without it) or **Pi**. It takes effect at
once and is saved as `becker=` in the settings file.

**Software.** NitrOS-9 has DriveWire drivers for the Becker port (below);
the Pi needs a DriveWire server, which is still to come.

**Checking your Pi (please help).** We need a few facts about the Pi in
your Next before the Pi side can be finished: its model, its system
(NextPi or AlpineNext), free space, whether software can be installed,
what is using its serial port, and which Python it has. The script
`tools/pi/pi-check.sh` (in the D32Next sources) collects them. It only
reads; it changes nothing and needs no network.

1. Copy `pi-check.sh` to the Pi. The simplest way: put the Pi's microSD
   card in a computer and copy the file to its first partition (the small
   FAT one, called `boot` on NextPi), then put the card back. You can also
   send it with the Next's own Pi tools (for example `.pisend`), if you
   use them.
2. Start the Pi and get to its shell (the Pi terminal of your Pi system,
   or a USB keyboard and an HDMI screen on the Pi).
3. Run it from where you copied it, for example `sh /boot/pi-check.sh`
   (NextPi) or `sh /media/mmcblk0p1/pi-check.sh` (AlpineNext). It takes a
   few seconds.
4. It prints a report and saves it as `pi-report.txt` beside the script
   (on the FAT partition, so a computer can read it), or in the current
   folder if it cannot write there. Send us that file.

The report also says how to free the Pi's serial port for DriveWire; you
do not need to do that yet.

### OS-9 and NitrOS-9 with DriveWire

With the Becker port on and a DriveWire server running (the Pi, see
above), OS-9 sees the server's disk images as hard disks
`/X0` to `/X3` (any size the server allows), and virtual serial lines `/N`
and `/N1` to `/N4`. You get them by adding the DriveWire modules to the
boot file of your own OS-9 boot disk, or by building NitrOS-9 with them.
So far this is tested in XRoar 1.12.1 (its Becker port, our test server)
and, for NitrOS-9 Level 1 booted over DriveWire (Dragon 64 and CoCo), on
the core in simulation.

| system | how |
|---|---|
| Dragon 64 OS-9 Level One V1.2 (Dragon Data), V2.0 (Eurohard) | `dwgen.sh dragon` on your boot disk |
| Tandy OS-9 Level One V1.00, V1.01, V2.00, V2.01 (64K CoCo 1/2) | `dwgen.sh coco` on your system disk |
| NitrOS-9 Level 1 for the Dragon 64 | `dwgen.sh dragon` on your boot disk |
| NitrOS-9 Level 2 for the Dragon 64 with the MMU (512K or 2 MB) | `nitros9.sh OUT dragon-l2` |
| NitrOS-9 Level 1 for the CoCo 1/2, booted from the server | `nitros9.sh OUT coco1` |

The Dragons use the Becker port at $FF49 (DragonDOS cartridge), the CoCo
at $FF41 (RS-DOS cartridge), as XRoar does.

**Adding DriveWire to your own OS-9 disk.** On a Linux or macOS computer
you need Python 3, lwtools (`lwasm`) and a NitrOS-9 source checkout
(`git clone https://github.com/nitros9project/nitros9`); the D32Next
source tree has the script. Work on a copy of the disk image:

    export NITROS9DIR=$HOME/nitros9
    sh tools/os9dw/dwgen.sh dragon MYOS9.VDK      # Dragon 64
    sh tools/os9dw/dwgen.sh coco OS9SYS.DSK       # CoCo

The script assembles `rbdw`, `dwio`, the descriptors `X0`-`X3`, `scdwv`
and `N`, `N1`-`N4` from the NitrOS-9 source, and appends them to the
disk's `OS9Boot`; it prints the old and new sizes. Run it again after a
NitrOS-9 update: it replaces its own modules. Nothing else on the disk
changes. The boot file grows by about 2.6 KB (11 sectors) and must stay
in one piece, so the disk needs one free run of sectors as large as the
new boot file (the old boot file's own sectors count as free); if there
is none, the script says so and leaves the disk alone: copy a few files
next to the free space off the disk, delete them, run the script, and
copy them back (Tandy V2.01's system disk needs this: the `SYS` files and
`startup`). For the original Dragon and Tandy systems the script patches
`dwio` so that it works without the newer clock's virtual interrupts, and
so that `rbdw` and `scdwv` don't trust a low-memory pointer the original
systems leave uninitialised. NitrOS-9 is unaffected by the patch.

**Building NitrOS-9 with DriveWire.** With lwtools, ToolShed (`os9`) and
the checkout: `sh tools/os9dw/nitros9.sh OUT coco1 dragon-l2`.
`OUT/dragon-l2.dsk` boots with `BOOT` like the plain Level 2 disk.
For the CoCo, `OUT/coco1-x0.dsk` is the system disk: give it to the
server as drive 0, put `OUT/coco1-boot.dsk` (only the kernel track) in
drive 1 of the menu and type `DOS`; the rest of the system loads from
the server, with the time taken from it.

**Using it.** `DIR /X0`, `COPY /D0/FILE /X0/FILE` and so on, as with a
floppy. A new hard disk image needs an OS-9 file system: make one on the
computer with ToolShed, e.g. `os9 format -t256 -ss -dd HD.DSK` (1.1 MB;
`-t1024` for 4.5 MB), or with the server's own command, then give it to
the server. On the original systems the time shown is what you typed at
start-up (NitrOS-9 takes it from the server).

If the server doesn't answer, `/X0` gives error 244 (read error) after a
second or two and everything else carries on; nothing hangs.
