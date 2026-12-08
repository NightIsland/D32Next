# Installer in C (INSTALL.NEX): design, every screen and every answer

Draft for the user's comments, 8 Dec 2026. Replaces the NextBASIC installer
(tools/next/install.txt, spec installer-1.2.md) before 1.2 is released
(user, 8 Dec: hold 1.2 for it; beta testers get the zips with manual steps).
The goals of installer-1.2.md stand (few questions, no typed paths, safe to
run again, never loses settings, media, snapshots or ROMs); this design adds
a usable screen and covers every answer, not only the happy path.

## What went wrong with the 1.2 BASIC installer (user's test, 8 Dec)

* Menus had no cursor: up/down only changed the hint line.
* "installed: earlier version" after installing 1.2 (zip name in capitals
  against VERSION.TXT in lower case).
* Unclear wording: "Packages beside INSTALL.BAS", "Step 1 of 4" over a menu
  with five items, "Find and set an installed core's" (clipped).
* CoCo ROMs: no Color BASIC known by CRC, so it offered any 8 KiB file
  (ddos10.rom); "no" dropped Color BASIC and filled the other two without
  showing or asking.
* Step 3 looked hung for minutes (copy + .UNZIP with nothing on screen).
* The finish screen: wrapping for the wrong width, words split and clipped,
  far too much information.
* The ROMs it unzipped stayed in C:/tmp; Tidy did not clean them.

## Rules for every screen

1. **One question per screen**, asked in one short sentence. Anything else
   the user needs fits in at most two more lines. Details go to
   `install.log`, never on screen.
2. **Menus have a highlight bar** (inverse video) on the current item,
   moved by the arrow keys (Next: CAPS SHIFT + 5-8; PS/2 arrows) and
   chosen with ENTER. Digits 1-9 pick an item directly. The bar starts on
   the item most people want.
3. **Keys, as in the core's menus:** ENTER choose, DELETE back to the
   previous screen, BREAK quit (asks "Quit the installer?" Yes / No). The
   footer always shows `ENTER choose  DELETE back` (and nothing else).
4. **No step counter.** The title says what is happening ("Install Dragon
   32/64 1.2"), because the path branches.
5. **Text is wrapped at word boundaries for the real width** (32 columns,
   see "Choices for the user"), never cut.
6. **Anything that takes more than a second shows progress** ("Unpacking...
   about a minute", "Checking files: 7 of 12", "Copying ROMs: 2 of 3").
   BREAK is ignored while files are being moved ("Please wait").
7. **Errors say what failed and what to do**, in plain words, with the
   choices that make sense: `Try again` / `Back` (and `Skip` where skipping
   is safe). The error code goes to the log, not the screen.
8. **Nothing about the user's files changes without being shown first.**
   ROM choices are listed and can be changed before anything is copied; an
   existing ROM setting is never replaced or removed without the user
   choosing it on screen.
9. **Temporary files are always removed**: at start (leftovers of an earlier
   run), at the end, after an error, and on quit.

## Start (no screen unless something is wrong)

* NextZXOS older than 2.07: screen "This installer needs NextZXOS 2.07 or
  later (you have x.yz). Update the Next's system first." `Quit`.
* Remove `<card>:/tmp/d32next*` left by an earlier run on both cards.
* Find the packages in the installer's own folder: `D32NEXT-<version>-
  DRAGON.ZIP` and `-COCO.ZIP`, any letter case; else any zip with DRAGON
  or COCO in its name. For each core, read what is installed on each card:
  `machines/<core>/VERSION.TXT` (1.2 on), else `core.cfg` present = "1.1 or
  older", else not installed. Versions compare by their numbers, ignoring
  letter case and any suffix text (1.2-test = 1.2).

## Screen 1: the main menu, title "D32Next installer"

Question: "What would you like to do?"

Items, only those that apply, in this order:

| item | hint (one line, under the menu) | shown when |
|---|---|---|
| Install Dragon 32/64 1.2 | New install / Update from 1.1 / Reinstall 1.2 / C: has 1.3 (newer) | a Dragon package was found |
| Install Tandy CoCo 1/2 1.2 | as above | a CoCo package was found |
| Choose a package... | Pick a D32Next zip with the Browser | always |
| Set ROM files | For a core that is already installed | a core is installed on either card |
| Quit | | always |

* The bar starts on the first Install item whose hint is not "Reinstall";
  else on the first item.
* No package found: the question becomes "No D32Next zip is in this folder.
  What would you like to do?" and the Install items are missing.
* `Choose a package...`: the Browser, zips only. ENTER on a zip: it is
  read; not a D32Next package (no `machines/<core>/MANIFEST.TXT` in it):
  screen "That zip is not a D32Next package." `Choose another` / `Back`.
  A package: it joins the menu as an Install item and the bar moves to it.
  SPACE/BREAK in the Browser: back to this menu.
* `Set ROM files`: screen 7.
* `Quit`, BREAK, DELETE: quit (no question on this screen).

## Screen 2: which card (only when there is a choice)

Asked only when a second card is present. Title "Install Dragon 32/64 1.2",
question "Which card?"

* `The card the Next starts from (C:)` (bar here)
* `The other card (D:)`, hint "The Cores menu only shows cores on the
  card the Next starts from".

Answers:
* C: go to screen 3.
* D: screen "The Cores menu will only show this copy when you start the
  Next from that card." `Install on D: anyway` / `Back`.
* One card only: no screen; C: is used.
* Not enough free space on the chosen card (package size x 2 + 64 KiB):
  screen "C: needs 1.4 MB free; it has 0.6 MB." `Back`.

## Screen 3: ready to install

Title "Install Dragon 32/64 1.2 on C:". One of these, by what is there:

| found | text | items (bar on the first) |
|---|---|---|
| nothing | "This creates C:/machines/dragon." | `Install` / `Back` |
| 1.1 or older, or an older 1.x | "This updates the core. Your settings, disks, tapes, cartridges, snapshots and ROM files are kept." | `Install` / `Fresh install` / `Back` |
| the same version | "1.2 is already installed. Reinstalling replaces the core files only; your own files are kept." | `Reinstall` / `Fresh install` / `Back` |
| a newer version | "C: has 1.3, which is newer than this package." | `Back` / `Install 1.2 anyway` |
| a folder with no core.cfg | "C:/machines/dragon exists but is not a complete core. Its files will be kept; the core files are added." | `Install` / `Back` |

* `Fresh install`: one more screen, "Reset the core's settings? Your old
  settings are kept as d32next.bak. Disks, tapes, cartridges, snapshots and
  ROM files are not touched." `Reset settings` / `Back`.

## Screen 4: installing (no questions unless something fails)

Title as screen 3. Progress lines, each ticked when done:

1. `Copying the package` (only when the zip is on the other card, or the
   chosen zip is elsewhere on that card): copy into `<card>:/tmp/d32next/`,
   with a percentage.
2. `Unpacking (about a minute)`: `.UNZIP -o -q` run in `<card>:/tmp/
   d32next/` (M_EXECCMD), with a moving dot so it never looks hung.
3. `Checking files: n of m`: each file against MANIFEST.TXT (size and
   CRC-32, computed by the installer).
4. `Installing`: the core files (core3.bit, core.cfg, core.nxi, d32mon.bin,
   fastfp.pat, VERSION.TXT, MANIFEST.TXT, the docs) replace the old ones;
   each old one is first renamed to `<name>.old`; package files that are
   missing in the core folder are added (e.g. test media); the user's
   files (d32next.cfg, disks/, tapes/, carts/, snaps/, ROM files) are never
   touched (Fresh install: d32next.cfg renamed to d32next.bak first, the
   package's one used). When every file is in place, the `.old` files are
   deleted.
5. The temporary folder is removed.

Failures:
* Copy fails (card full, read error): "The package could not be copied to
  C:. The card may be full." `Try again` / `Back`.
* Unpack fails: "The package could not be unpacked. The zip may be damaged:
  download it again." `Try again` / `Back`.
* A file fails its check: "<file> in the package is damaged. Download the
  package again." `Back`.
* A file cannot be put in place: everything already moved is put back from
  the `.old` files, then "The install could not finish, and the old core is
  back as it was. <reason>." `Try again` / `Back`.
* Every failure removes the temporary folder and goes back to screen 3 on
  `Back`.

After success:
* An older copy of the same core on the other card (`machines/<core>` on D:
  while installing on C:, or the reverse): screen "D: also has a copy of
  this core (1.1). Rename it to dragon.old so it is not used by mistake?"
  `Rename it` / `Leave it`. A failed rename: "Could not rename it (a
  dragon.old may already be there)." `OK`. (This replaces the old Tidy.)
* Then screen 5 if the core needs ROM files (no BASIC ROM set or a set file
  is missing), else screen 6.

## Screen 5: ROM files

Title "ROM files for Dragon 32/64" (CoCo: "Tandy CoCo 1/2").

### 5a. What is set now

The core's sockets with what is set, as on the core's ROM page:

```
Dragon 32 BASIC  d32.rom
Dragon 64 BASIC  not set
DragonDOS        ddos10.rom

You only need the BASIC ROM of each
machine you use. DOS is optional.
```
(CoCo: Color BASIC, Extended BASIC, Disk BASIC; "You need Color BASIC.
Extended BASIC and Disk BASIC are optional; Disk BASIC needs Extended
BASIC.")

Items: `Find my ROM files` (bar here) / `Done` (bar here instead when every
needed ROM is set).

* `Find my ROM files`: the Browser, showing .ROM, .BIN and .ZIP: "Choose
  any ROM file in the folder where your ROM files are, or a zip of them."
  * A ROM or BIN file: every 8 KiB and 16 KiB file in that folder is read.
  * A zip: unpacked (`.UNZIP -j -o -q`) into `<card>:/tmp/d32roms/`, which
    is then read the same way and removed afterwards.
  * SPACE/BREAK: back to 5a.
* `Done` with a needed ROM not set: "Dragon 32/64 needs the BASIC ROM of at
  least one machine. Without it the core opens its ROM page when it
  starts." `Set ROM files` / `Finish without them`.

### 5b. What was found (identification)

Each file is matched by CRC-32 against the ROM table (XRoar 1.13.1's
src/rom.c checksums and names, plus DragonDOS 1.2a; known bad dumps
flagged). Results:

* **Known ROM of this core:** proposed for its socket.
* **Known ROM of the other core** (e.g. ddos10.rom when setting the CoCo):
  never proposed; listed at the bottom as "for the Dragon core".
* **Known bad dump:** not proposed; listed as "bad dump" and choosable
  (with a warning) in 5c.
* **Unknown file of a ROM size:** not proposed; listed as "unknown" and
  choosable in 5c (e.g. an enhanced BASIC).
* **Two known ROMs for one socket** (e.g. bas12 and bas13): the newer
  version is proposed; the other is choosable in 5c.
* **Nothing usable:** screen "No ROM files for Dragon 32/64 in
  <folder>." `Choose another folder` / `Back`.

Screen 5b lists every socket with its proposal and asks "Use these?":

```
Dragon 32 BASIC  d32.rom       new
Dragon 64 BASIC  d64_1.rom +   new
                 d64_2.rom
DragonDOS        ddos10.rom    same
```
Marks: `new` (nothing set before), `same` (already set to this ROM),
`replaces ddos12a.rom` (a different ROM was set), `keeps ddos12a.rom`
(nothing found for it: the setting stays), `not set`.

Items: `Use these` (bar) / `Change one` / `Back`.

* A socket set before and with a *different* ROM found is proposed as
  **keep the current one** (mark `found ddos10.rom`); the user switches it
  in 5c if wanted. Nothing set before is ever cleared.
* `Change one`: screen 5c.
* `Use these`: 5d.
* `Back`: 5a, nothing changed.

### 5c. Change one socket

First "Which one?": a menu of the sockets. Then the choices for that
socket: every known ROM of that kind found, then the unknown files, then
the bad dumps, then `Not set` (only for an optional socket, or a BASIC
socket of a machine not used), then `Another file...` (the Browser, any
8/16 KiB file of the right size), then `Back`. The current choice has the
bar.

* An unknown file or `Another file...`: "This is not a known Dragon 32
  BASIC ROM. Use it anyway?" `Use it` / `Back`.
* A bad dump: "This is a known bad copy of Dragon 32 BASIC; programs may
  fail. Use it anyway?" `Use it` / `Back`.
* A file of the wrong size: "Dragon 32 BASIC is 16 KiB; this file is
  8 KiB." `Back`.
* Dragon 64: choosing IC17 proposes the matching IC18 from what was found;
  none found: the IC18 menu opens next.
* After a choice: back to 5b with the new proposal.

### 5d. Copying

`Copying ROM files: n of m`. Each chosen file is copied into the core's
folder under its standard name (d32.rom, d64_1.rom, d64_2.rom, ddos10.rom;
CoCo bas13.rom, extbas11.rom, disk11.rom, or the table's name), unless it
is already that file there. A different file already under that name is
renamed to `<name>.bak` first. Then the keys in d32next.cfg are set (rom=,
d64rom1=, d64rom2=, dos=; CoCo rom=, ext=, dos=); every other line of the
file is kept as it is.

* Copy fails: "Could not copy <file> (the card may be full)." `Try again`
  / `Skip this one` / `Back`. A skipped ROM keeps its old setting.
* d32next.cfg cannot be written: "Could not save the ROM settings. The
  ROM files are copied; choose them on the core's ROM page." `OK`.
* Then screen 6 (or back to screen 7's list when started from there).

## Screen 6: finished

Title "Done". At most five lines, for example:

```
Dragon 32/64 1.2 is installed on C:.

Ready: Dragon 32, Dragon 64, DragonDOS.

Next: open the Cores menu and choose
Dragon 32/64.
```
* Missing needed ROMs: the second line is "No BASIC ROM yet: the core
  will ask for it when it starts."
* Installed on D:: the next-step line is "Start the Next from D: to see it
  in the Cores menu."
* A flashed copy of the core: one more line, "The Next asks once to update
  the core in its slot."

Items: `Install Tandy CoCo 1/2 too` (only if its package is here and it is
not installed at this version) / `Change ROM files` (screen 5) / `Quit`
(bar here).

The log `machines/<core>/install.log` holds everything: versions, card,
each file replaced/added/kept, CRCs, ROMs found and chosen, errors.

## Screen 7: Set ROM files (an installed core)

"Which core?": one item per installed core and card ("Dragon 32/64 1.2 on
C:", "Tandy CoCo 1/2 1.1 on D:"); exactly one: no screen. Then screen 5 for
it, then screen 6 without the "installed" line ("ROM files saved for
Dragon 32/64 on C:"), or back here.

## BREAK, DELETE and quitting, everywhere

* DELETE: back one screen; on screen 1 it quits.
* BREAK: "Quit the installer?" `Yes` / `No` (bar on No), except on screen
  1 (quits at once) and during screen 4/5d file moves (ignored, "Please
  wait").
* Quitting at any point removes the temporary folders; a half-finished
  install never happens because of the `.old` rule in screen 4.

## How it is built

* C with z88dk for the zxn target, output `INSTALL.NEX` (the Browser runs a
  .NEX on ENTER). It sits beside the two zips and in each zip, as
  INSTALL.BAS does now. Runs at 28 MHz.
* Files through the esxDOS API (f_open, f_read, f_opendir, f_rename,
  f_unlink, f_mkdir, f_stat, drive and free-space calls); the Browser
  through NextZXOS IDE_BROWSER ($01ba, via M_P3DOS; returns the long name,
  SPACE leaves the current folder chosen); `.UNZIP` through M_EXECCMD
  ($8f), after changing to the target folder (it extracts into the
  current folder and takes no drive letter). CRC-32 is computed by the
  installer (no .CRC32 output file).
* Screen: the ULA in 32 columns with our own text routines (word wrap,
  inverse bar, clear lines); keys read from the keyboard ports so the
  Next's arrows, PS/2 arrows, DELETE and BREAK are all seen directly.
* The logic (finding packages and versions, the plan of screen 3, ROM
  identification and proposals of 5b, the d32next.cfg merge, the manifest
  check) is plain C with no Next calls, built on the host too and tested
  there with `make test` (seconds), including every branch above with fake
  ROMs that carry real CRCs (as test_install.sh does now: no ROM data).
* The screens are tested in ZEsarUX with scripted keys and the screen text
  read back (as the 1.2 emu tests): every screen, every answer in the
  tables above, BREAK and DELETE everywhere, a full card, a damaged zip, a
  zip that is not ours, one card and two cards, install on D:, update over
  1.1 and 1.2, downgrade, Fresh install, ROMs from a folder and from a zip,
  unknown and bad dumps, other-core ROMs, two candidates, Dragon 64 pairs.
* tools/next/release.sh puts INSTALL.NEX beside and inside the zips instead
  of INSTALL.BAS; tools/next/install.txt and its emu tests are removed when
  INSTALL.NEX passes.

## Choices for the user

1. **Text width:** 32 columns (big, readable, forces short wording; the
   designs above fit it) or 64 columns (more on one line, smaller letters).
   Proposed: 32.
2. **Keys:** DELETE back, BREAK quit (asks first), as in the core's menus.
   Proposed as above.
3. **Name:** `INSTALL.NEX`. Proposed.
4. **The log:** `install.log` in the core's folder, appended on every run.
   Proposed.
