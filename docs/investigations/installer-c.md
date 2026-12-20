# Installer in C (INSTALL.NEX): design

Version 2.1, 8 Dec 2026, from the user's reviews of versions 1 and 2 the
same day.
Replaces the NextBASIC installer (tools/next/install.txt, spec
installer-1.2.md) before 1.2 is released (user, 8 Dec: 1.2 is held for it;
beta testers get the zips with manual steps meanwhile).

## The idea in one paragraph

The installer finds out everything it can **before** it asks anything or
changes anything: what the Next has, what is installed, which packages are
here and whether they are good, the free space, and which ROM files it can
find by itself. Then it asks only the questions it cannot answer itself,
all of them together. Then it does all the work on one screen, and ends
with a short summary. Five stages, always in this order:

1. **Introduction**
2. **Checks** (no questions)
3. **Choices** (only those that are needed; often none)
4. **Work** (no questions)
5. **Summary**

## Rules for every screen

1. **Only offer a choice the user can actually take.** A menu item that
   could not work is not shown; anything that would stop a choice from
   working is found in the checks first.
2. **One question per screen**, in one short sentence. At most two more
   lines of help. No folder paths unless essential. Details go to the log.
3. **Menus have a highlight bar** (inverse video), moved by the arrow keys
   (Next: CAPS SHIFT + 5-8; PS/2 arrows), chosen with ENTER, and every item
   shows its number ("1 Dragon 32/64"): typing the number chooses it
   directly. The bar starts on the item most people want. An item that
   cannot be chosen yet (CoCo Disk BASIC before Extended BASIC) is shown
   dimmed and the bar skips it.
4. **Keys:** ENTER choose, DELETE back one screen, BREAK quit. BREAK always
   asks first ("Quit the installer?" `1 Yes` / `2 No`, bar on No; during
   the work: "Stop, and put the old core back?"). The footer shows
   `ENTER choose  DELETE back` on choice screens.
5. **One text width for the whole installer: 32 columns**, wrapped at word
   boundaries, never cut. If a screen ever has to show something wider
   (a path), the whole installer moves to 64 columns, not one screen.
6. **Anything slow shows progress** on its own line (a percentage, or a
   count), so nothing ever looks hung.
7. **Nothing about the user's files changes without being shown first**,
   in one short line per change ("DragonDOS: ddos10.rom"), not more.
8. **The installer only writes to C:**, the card the Next started from.
   It may read packages and ROM files from anywhere (the file chooser can reach
   D:), but it never changes anything on another card.
9. **Temporary files** live only in `C:/tmp/d32next/` and are removed when
   they are finished with (see the journal). `C:/tmp` itself is removed too,
   but only if the run made it and nothing else is in it.

10. **Spacing** (user, 15 Dec: "the occasional blank line would go a long
    way"). One layout for every screen, rows 0-23:
    * the title, then **a blank line**; a title that wraps is still one block;
    * the body is **paragraphs separated by a blank line** (`\n\n`); the lines
      of a list (the check results, the work's steps, the summary's cores)
      stay together, one per row, with a blank line only between the list's
      groups (the checks: the system lines, then one block per core, then
      free space);
    * **a blank line between the body and the menu**;
    * **a blank line between menu groups** where the mockups group items
      (3c: Dragon 32 / Dragon 64 / Both / Done; the file chooser: its two
      controls, then the entries). Code: a heading or item whose text starts
      with `\n` gets the blank row first (`struct item.pre`); the items
      themselves are never separated;
    * the footer is fixed on row 23 and **row 22 is always blank**: a view
      whose body and menu reach row 22 does not fit. The host tests draw every
      view through `ui_zxn.c` and fail on it (`ui_over`).
    No view had to give up a gap (the host tests draw every reachable
    view; the fullest, screen 2 with wrapped lines, stays clear of row 22). Screen 4's step list is one
    list (its tick and percentage rows are fixed from row 2).

## Flow map

```mermaid
flowchart TD
  I[1 Introduction] -->|ENTER| C[2 Checks]
  C -->|a check stops the install| X[2s Cannot install]
  C -->|nothing to do| N[2n Nothing to do]
  C -->|ENTER continue| Q{choices needed?}
  Q -->|which core| W[3a Which core]
  Q -->|no choices| K[4 Work]
  W --> D{newer core installed?}
  Q -->|downgrade| D
  D -->|yes| G[3b Replace newer version]
  D -->|no| R{ROMs missing?}
  G -->|1 Yes| R
  G -->|2 No, and nothing else to do| N
  G -->|2 No, the other core still to do| R
  Q -->|ROMs| R
  R -->|Dragon core| RD[3c Dragon ROM files]
  R -->|CoCo core| RC1[3d Color BASIC]
  RC1 --> RC2[3e Extended BASIC]
  RC2 -->|set| RC3[3f Disk BASIC]
  RC2 -->|skipped| K
  RC3 --> K
  RD -->|5 Done| K
  R -->|none missing| K
  K --> S[5 Summary]
  K -->|BREAK, Yes| U[undo from the journal] --> S
  K -->|unexpected failure| U
  X -->|any key| Z((quit))
  N -->|any key| Z
  S -->|any key| Z
```

DELETE goes back along the arrows (3a to 2, 3b to 3a or 2, 3c/3d to the
previous choice screen or 2, 3e to 3d, 3f to 3e); BREAK on any screen asks
"Quit the installer?" and quits on Yes (nothing has been changed before
stage 4). When both cores need ROM files, the Dragon's screen comes first,
then the CoCo's.

## Screen 1: Introduction

*Reached from:* starting INSTALL.NEX.

```
D32Next 1.2 installer

This installs the Dragon 32/64 and
Tandy CoCo 1/2 cores on this Next.

ENTER start   BREAK quit
```
(Only one package beside the installer: "This installs the Dragon 32/64
core on this Next.")

| answer | next |
|---|---|
| ENTER | screen 2 |
| BREAK | quit at once (nothing to lose here) |

## Screen 2: Checks

*Reached from:* screen 1 (ENTER); screen 3a/3b/3c/3d (DELETE).

The checks run in order, one line each, ticked as they finish:

```
Checking this Next

NextZXOS 2.10a              ok
Packages: Dragon, CoCo      ok

Dragon 32/64
 v1.1 is already installed
 ROMs: Dragon 32, DragonDOS

Tandy CoCo 1/2
 No previous install
 ROMs: none yet

Free space                  ok

ENTER continue   BREAK quit
```

### What each check does, and what each result leads to

**C1. NextZXOS version** (M_DOSVERSION).
* 2.07 or later: `ok`.
* Older: stop (screen 2s): "This installer needs NextZXOS 2.07 or later.
  Update the Next's system first."

**C2. The machines folder on C:.**
* `C:/machines` exists: no line (nothing to say).
* Missing: stop: "This card has no machines folder, so the Next cannot
  start cores from it. Start the Next from the card you use for cores,
  then run the installer again."

**C3. An earlier install that did not finish** (`C:/tmp/d32next/journal.txt`).
* No folder: no line.
* Folder, journal says finished (or no journal): the folder is deleted; no
  line.
* Journal says not finished: the old core is put back from the journal
  (every file moved aside goes back, every file added is removed); line
  "Restored Dragon 32/64 1.1" `ok`; the folder is then deleted.
* Putting it back fails: stop: "An earlier install did not finish and
  could not be undone. Details are in C:/tmp/d32next/journal.txt." (the folder
  is kept).

**C4. The packages** beside INSTALL.NEX (the folder it was started from,
on any card). INSTALL.NEX holds the exact size and CRC-32 of the two
packages of its own release; a zip is a package only if both match.
* Both found: `Packages: Dragon, CoCo  ok`. One: `Package: Dragon  ok`.
* None found: stop: "The D32Next 1.2 package is not in this folder. Put
  D32Next-1.2-Dragon.zip or -CoCo.zip beside INSTALL.NEX." If a zip of
  another version is there, one more line: "D32Next-1.1-Dragon.zip is
  for 1.1: use the installer that came with it."
* A zip with the right name but the wrong size or CRC: it is not used,
  line "D32Next-1.2-CoCo.zip is damaged: download it again"; if no good
  package is left, stop as above.

**C5. What is installed**, per core with a good package
(`C:/machines/<core>/`; VERSION.TXT from 1.2 on, core.cfg alone = 1.1 or
older):

| found | line (under the core's name) | the core's job |
|---|---|---|
| no folder, or a folder without core.cfg | `No previous install` | install (the user's files in the folder are kept) |
| an older version | `v1.1 is already installed` | update |
| this version, files match the package | `v1.2 is already installed` | nothing (ROMs only, if a machine has none) |
| this version, a core file differs or is missing (`core3.bit` may be missing) | `v1.2 is installed: repair` | repair (as an update) |
| a newer version | `v1.3 is already installed and newer` (wrapped) | ask (screen 3b) |

The "files match" test compares the installed core files with the CRCs in
the package's manifest. A missing `core3.bit` is not damage: with
TBBLUE.FW 1.48 a flashed core needs no `core3.bit` on the card, so the folder
still counts as matching. A `core3.bit` that is present but differs is damage
(repair), and an update or a new install installs it as always.

**C6. Free space on C:** for each core with a job: the unpacked package
plus 64 KiB.
* Enough for every core with a job: `Free space  ok`.
* Enough for one only: line `Free space: one core only`; screen 3a then
  offers only the cores that fit (no "Both").
* Not enough for any: stop: "C: needs 1.5 MB free for the Dragon core and
  has 0.6 MB."

**C7. ROM files**, for every core with a good package (whatever its job,
because the choices depend on it):
* Already set in d32next.cfg and present in the core folder: kept as they
  are (the installer sets up the first run; changing ROMs later is the
  core ROM page's job).
* Not set: looked for, by CRC (and by the content tests below for unknown
  files), in the folder INSTALL.NEX was started from, in any zip there
  that is not a D32Next package, and in the core's folder.
* The line names what is there, set or found, by machine, and never says
  "missing" (whether a ROM is needed depends on the choices still to
  come): `ROMs: Dragon 32, DragonDOS`, `ROMs: Dragon 32, Dragon 64`,
  `ROMs: Color BASIC, Ext. BASIC`, `ROMs: none yet`.
* This tells the choice screens in advance what can be offered: 3c and
  3d-3f show the ROMs found as set, and skip a screen whose ROMs are all
  there.

### After the checks

| situation | next |
|---|---|
| a stop above | screen 2s (instead of the ENTER line) |
| no core has a job and no ROMs are missing | screen 2n |
| two cores have a job (and space for both, or one only) | ENTER: screen 3a |
| one core, newer version installed | ENTER: screen 3b |
| a chosen core has no complete machine of ROMs (Dragon) or no Color BASIC (CoCo) | ENTER: screen 3c (Dragon) or 3d (CoCo) |
| none of these | ENTER: screen 4 |
| DELETE | screen 1 |
| BREAK | "Quit the installer?" |

### Screen 2s: Cannot install

The checks so far stay on screen; the stopping check's line says why, then
one or two lines on what to do, then `Press any key to quit`. No choices.

### Screen 2n: Nothing to do

"Dragon 32/64 1.2 is already installed and set up." (and the same for the
CoCo, a blank line between the two), then `Press any key to quit`.

## Screen 3a: Which core

*Reached from:* screen 2 (ENTER), when two cores have a job. DELETE comes
back here from 3b/3c/3d.

```
Which core would you like to
install?

1 Dragon 32/64      update 1.1
2 Tandy CoCo 1/2    new
3 Both
```
* "3 Both" only when C6 found space for both. A core whose only job is
  missing ROMs is listed as "set up ROMs".
* Bar on 3 when offered, else on 1.

| answer | next |
|---|---|
| 1, 2 or 3 | the chosen cores go on; for each in turn: newer installed: 3b; ROMs missing: 3c/3d; then screen 4 |
| DELETE | screen 2 |
| BREAK | "Quit the installer?" |

## Screen 3b: Replace a newer version

*Reached from:* screen 2 or 3a, for a chosen core with a newer version
installed.

```
v1.3 of Dragon 32/64 is already
installed. Replace it with v1.2?

1 Yes, replace it
2 No, keep v1.3
```
Bar on 2.

| answer | next |
|---|---|
| 1 Yes | the core is installed as an update; then 3c/3d if its ROMs are missing, else the next core, else screen 4 |
| 2 No | the core is left out; the next chosen core, else screen 4 if a core is left to do, else screen 2n |
| DELETE | screen 3a (or 2) |
| BREAK | "Quit the installer?" |

## Screen 3c: Dragon ROM files

*Reached from:* screen 2, 3a or 3b, when the Dragon core is being
installed (or set up) and C7 did not find a full machine.

```
Dragon ROM files

Fill in one machine, or both.

Dragon 32
 1 BASIC ROM   d32.rom

Dragon 64
 2 BASIC ROM 1 needed   not set
 3 BASIC ROM 2 needed   not set

Both
 4 DragonDOS   optional not set

 5 Done
```
* A row that is set shows only its file name; one that is not shows
  `needed` or `optional` and `not set` (32 columns).
* `5 Done` is only offered (not dimmed) when at least one machine is
  complete (Dragon 32 BASIC, or both Dragon 64 ROMs).
* Choosing 1-4 opens the file chooser in the folder INSTALL.NEX was started
  from, showing .ROM, .BIN and .ZIP:
  * a ROM file: tested (below); if it passes: set on the row, back here;
  * a zip: its ROM-size files are tested; the one that passes for this row
    is set; none passes: "No Dragon 32 BASIC ROM in that zip." `OK`;
  * a file that passes no test: "This file is not a Dragon 32 BASIC ROM
    that the installer can recognise. Use it anyway?" `1 Yes` / `2 No`
    (bar on No);
  * a file of the wrong size: "That file is 8 KiB; a Dragon 32 BASIC ROM
    is 16 KiB." `OK`;
  * DELETE at the top folder of the chooser: back here, nothing changed. BREAK: "Quit the installer?" (rule 4).
* Choosing row 2 with a file that is IC18, or row 3 with IC17: set on the
  right row instead, with the note "That is BASIC ROM 2; set there."
* Choosing a Dragon 64 ROM 1 also sets ROM 2 if the matching file is in
  the same folder or zip.

| answer | next |
|---|---|
| 1-4 | the file chooser, then back here |
| 5 Done | the CoCo's ROM screens if they are needed, else screen 4 |
| DELETE | the previous screen (3b, 3a or 2); the choices made here are kept |
| BREAK | "Quit the installer?" |

## Screens 3d-3f: CoCo ROM files, one at a time

*Reached from:* screen 2, 3a, 3b or 3c, when the CoCo core is being
installed (or set up) and C7 did not find Color BASIC (3d), or found it
but not the optional ones and the user has not been asked (3e).

**3d. Color BASIC** (needed):
```
Tandy CoCo ROM files

Color BASIC is needed.

1 Choose the Color BASIC ROM
```
Same file chooser and tests as 3c. Set: on to 3e. DELETE: previous screen.

**3e. Extended BASIC** (optional):
```
Extended BASIC is optional.
Disk BASIC needs it.

1 Choose the Extended BASIC ROM
2 Skip
```
Set: on to 3f. Skip: screen 4 (Disk BASIC cannot be used without it, so
it is not offered). DELETE: 3d.

**3f. Disk BASIC** (optional):
```
Disk BASIC is optional.

1 Choose the Disk BASIC ROM
2 Skip
```
Set or Skip: screen 4. DELETE: 3e.

A ROM already set or found by C7 is shown as set ("Color BASIC: bas13.rom
ok") and its screen is skipped.

## Screen 4: Work

*Reached from:* the last choice screen, or screen 2 (ENTER) when there
were no choices.

One line per broad step and core, each ticked when done; a slow step
shows a percentage:

```
Installing

Unpacking Dragon 32/64       62%
Installing the core
Setting up ROM files
Tidying up
```
The steps (for each chosen core in turn):

1. **Unpacking**: the installer's own unzip reads the package where it is
   (any card) and writes its files into `C:/tmp/d32next/new/<core>/`,
   checking each file's CRC as it goes.
2. **Installing the core**: each core file already in the core folder is
   moved (renamed: no copy) into `C:/tmp/d32next/old/<core>/`, then each
   new file is moved from `new/` into the core folder; package files that
   are not core files and are already in the folder (the user's media, the
   settings) are left as they are; d32next.cfg is converted if a later
   release ever changes its format (none for 1.2). The core folder is
   created if needed. Only files named in the package's manifest are
   moved, so INSTALL.NEX and the package zips are never touched, even
   when the user has put them in the core folder itself (`C:/machines/
   dragon/`): the unzip reads the zip there before anything moves, and
   the installer is already in memory. A test covers this case.
3. **Setting up ROM files** (only when ROMs were found or chosen): each is
   copied into the core folder under its standard name (d32.rom,
   d64_1.rom, d64_2.rom, ddos10.rom; CoCo bas13.rom, extbas11.rom,
   disk11.rom); the d32next.cfg keys are set (rom=, d64rom1=, d64rom2=,
   dos=; CoCo rom=, ext=, dos=); every other line is kept.
   **FIXCAS** (once per run, with the first package that is unpacked and has
   `FIXCAS.DOT` at the top of the zip; a ROMs-only run, and a run with nothing
   to do, do not touch it; an update or a repair does): `FIXCAS.DOT` is
   unpacked (CRC-32 checked) to `new/dot/FIXCAS`, `C:/dot` is made if missing
   (`dir T`), an existing `C:/dot/FIXCAS` is moved aside (`mv  T`), then the
   new one is moved in (`add T`). BREAK or a failure puts the old one back
   and removes a `C:/dot` this run made (when empty).
4. **Tidying up**: the journal is marked finished, then `C:/tmp/d32next/`
   is deleted, and `C:/tmp` too if this run made it and it is empty.

**The journal** (`C:/tmp/d32next/journal.txt`) is written before the first
change and updated after every single change (each file moved aside, each
file added, each ROM copied, the settings written), so the installer, or
any later run of it, can undo exactly what was done.

| event | next |
|---|---|
| all steps done | screen 5 |
| BREAK | "Stop, and put the old core back?" `1 Yes` / `2 No` (bar on No). Yes: everything done so far is undone from the journal; screen 5 says so. No: the work goes on |
| an unexpected failure (a write error, a card removed) | undone from the journal; screen 5 says so |
| undoing fails | screen 5: "The install stopped and could not be undone. Run the installer again: it will finish putting the old core back." (the journal is kept; check C3 does it next time) |

### Journal format

`C:/tmp/d32next/journal.txt`, plain text, **one record per line, every
record exactly 20 bytes** (so the undo can read it backwards by seeking, and
a record cut short by a power failure is recognised by the file size):

```
vvv c nnnnnnnnnnnnn\n      vvv = verb, c = D (Dragon), C (CoCo) or T (C:/dot, FIXCAS), n = name, padded with spaces
```
```
tmp D                header: C:/tmp did not exist when the run began and this run made it (only then; first record)
ver - 1.2            header: this installer's version
old D 1.1            header: the version the Dragon core had (- = a new install); one line per core in this run
dir D                folder created: the core folder itself (name blank) or a folder in it
dir T                C:/dot created by this run (name blank; undone if empty)
mv  D d32.rom        file moved aside: machines/<core>/<name> -> tmp/d32next/old/<core>/<name>
add D core3.bit      file added: moved from tmp/d32next/new/<core>/<name> into machines/<core>/
mv  T FIXCAS         the user's C:/dot/FIXCAS moved aside to tmp/d32next/old/dot/FIXCAS
add T FIXCAS         FIXCAS added: moved from tmp/d32next/new/dot/FIXCAS into C:/dot/
rom D d32.rom        ROM copied into machines/<core>/
cfg D d32next.cfg    d32next.cfg written (an old one was moved aside first, with its own mv record: a rename, never a copy)
end                  finished
```
* Names are files or folders directly in the core folder (8.3, at most 13
  characters). The paths are always `C:/machines/<core>/<name>` (dragon,
  coco) and `C:/tmp/d32next/old/<core>/<name>`. The core letter `T` is the
  dot command folder: its names are in `C:/dot/` (the only one is `FIXCAS`),
  moved aside to `C:/tmp/d32next/old/dot/`; it has no `old` header record
  (it has no version) and C3 shows no line for it (a run that changed only
  C:/dot is undone silently).
* **Write ahead:** the record is appended (open, write, close = flushed)
  *before* the change it names. A record whose change did not happen is
  harmless, because every undo step accepts "already as it should be".
  The `ver`/`old` header is written, and the `old/` and `new/` folders are
  made, before the first change.
* **Undo** reads the records from the last to the first (a trailing partial
  record is ignored): `add`/`rom`/`cfg`: the file is removed (a missing file
  is fine); `mv`: the file in `old/` is renamed back (a missing one is
  fine); `dir`: the folder is removed if it is empty (kept, without an
  error, if the user's files are in it). After each record is undone its
  first byte is overwritten with `-`, and a `-` record is skipped. So an
  undo that stops (a failing operation) is simply run again from the end by
  the next start (check C3) without removing what an earlier record
  already put back (an `add` of a name that an earlier `mv` moved aside).
* An `add` that names a **folder** (a whole subfolder such as `carts`, moved in
  from `new/` with one rename because the user had none) is undone by removing
  that folder **with everything in it**. This is the only place the recursive
  remove reaches outside `C:/tmp/d32next`; every other use of it is limited to
  `C:/tmp/d32next`.
* **Free names only:** the undo of `add`/`rom`/`cfg` deletes a file, so the
  work stage never adds or copies over a name that exists in the core folder
  without an earlier `mv` record for it (rename the old file aside first).
  `j_log` refuses (returns -1, writes nothing) an `add`/`rom`/`cfg` whose
  name exists; the work stage treats that as a failure and undoes.
* **Finished** = the last full record is `end`: nothing to undo, the folder
  is deleted. A journal with no change record (cut off in the header) is
  the same. A journal with a change record and no `end` is unfinished; a cut
  `end` record counts as unfinished, so the complete install is put back
  (safe, the installer is simply run again).
* After a successful undo, or after `end`, `C:/tmp/d32next/` is deleted
  whole (files first, then folders). Only that folder and what is under it
  goes by the recursive delete: never anything else in `C:/tmp`. A failure of that delete is ignored:
  leftovers are deleted by the next start (check C3, "no journal").
* **`C:/tmp` itself** is removed only when this run made it: `j_begin` finds
  it missing, makes it, and writes the `tmp` record first, before `ver` (a
  crash after that still lets C3's cleanup see it). After the delete of
  `C:/tmp/d32next/` (finish, undo at BREAK or failure, C3 after a crash,
  also when only `end` was written) a plain `rmdir C:/tmp` follows if the
  journal has a `tmp` record. It fails, and `C:/tmp` stays, when anything
  else is in it (another program's files, or a folder the user put there);
  that failure is ignored. A `C:/tmp` that existed when the run began (empty
  or not) is never removed. If `j_begin` itself fails, it deletes the
  folders it made. The one gap: a crash after `mkdir C:/tmp` and before the
  `tmp` record is written leaves an empty `C:/tmp` (harmless; C3 cannot tell
  it from the user's own).
* C3's line names each core that had changes undone: "Restored Dragon 32/64
  1.1" (the `old` version); a core that had no earlier version (a new
  install) gives "Restored Dragon 32/64" without a version.
* The code is `journal.c`: `j_begin`, `j_log` (the work stage appends with it
  before each change), `j_finish` (`end` + delete), `j_recover` (undo +
  delete: C3 at start, the work stage's BREAK-Yes and failure path); the file
  operations are behind `jf_*` (jfile_zxn.c on the Next, a fake in
  test_journal.c).

## Screen 5: Summary

*Reached from:* screen 4.

```
Done

Dragon 32/64 updated to 1.2.
ROM files: Dragon 32, DragonDOS.

Next: open the Cores menu and
choose Dragon 32/64.

Press any key to quit
```
* One line per core installed, updated, repaired or set up; "FIXCAS is in
  C:/dot." follows when a package was unpacked (not for a ROMs-only run).
* Stopped or failed: "The install did not finish. The old core is back as
  it was." (and, after a blank line, the reason in one line), then `Press any key to quit`.
* A flashed copy of the core (a core slot): one more line, "The Next asks
  once to update the core in its slot."

No install log is written (settled 14 Dec, Architect review): the core folder
gets only the package's files, and a file outside the journal would survive an undo.

## Recognising ROM files

1. **CRC-32** against the ROM table (XRoar 1.13.1's src/rom.c checksums and
   names, plus DragonDOS 1.2a; known bad dumps flagged, not used unless
   chosen in the file chooser and confirmed).
2. **Content tests**, for files the table does not know (another version,
   an enhanced BASIC), by what the machines themselves look for:
   * DOS ROMs (DragonDOS, Disk BASIC): 8 KiB (DragonDOS up to 16 KiB),
     starting with "DK", as BASIC checks at start-up.
   * Extended BASIC: 8 KiB, starting with "EX", as Color BASIC checks.
   * BASIC ROMs: the right size (Color BASIC 8 KiB, Dragon 16 KiB), with
     the reset and interrupt vectors at the end pointing into the ROM's
     own address range; Dragon 32 and 64 (and IC17/IC18) told apart by
     their texts. To be confirmed against the real ROMs when building.
   A file that passes is used with the note "(unknown version)".
3. A file that passes neither is only used if the user chooses it in the
   file chooser and answers Yes to "Use it anyway?".
4. A ROM of the other core (ddos10.rom when setting up the CoCo) is never
   used for this core.

## How it is built

* C with z88dk for the zxn target, output `INSTALL.NEX`, beside the two
  zips, never inside them (it carries their CRCs). 28 MHz.
* Files through the esxDOS API only (f_open, f_read, f_write, f_opendir,
  f_rename, f_unlink, f_mkdir, f_stat, free space, M_DOSVERSION): a .NEX
  runs in NextZXOS's 48K mode, where only the esxDOS API may be used (the
  API doc: no M_P3DOS, so no IDE_BROWSER). The version is read with our own
  `rst 8 / $88` (DE = BCD version; z88dk's esx_m_dosversion() returns 0 in
  48K mode). Its own unzip (inflate, ~3 KiB) and CRC-32; no dot commands.
* **The file chooser** (user, 8 Dec, instead of the NextZXOS Browser): a
  screen in the installer's own style listing one folder (folders first,
  then only .ROM, .BIN and .ZIP files), highlight bar and numbers like
  every menu, ENTER opens a folder or chooses a file, DELETE goes up a
  folder (at the top folder: back to the screen that opened it), a first
  item to switch between C: and D:, and (where the screen that opened it
  accepts a folder: the ROM screens) an item "Use this folder": the
  installer then tests every ROM-size file in it, and in any zip there,
  and sets each one it recognises for its row (unlike the system Browser,
  which can only pick a file; user, 8 Dec). It opens in the folder
  INSTALL.NEX was started from. Reading only: it never changes anything.
* Screen: the ULA, 32 columns, our own text routines (word wrap, inverse
  bar, dimmed items); keys read from the keyboard ports.
* The decisions (the checks C1-C7 and what they lead to, the choices
  offered, the ROM tests, the settings merge, the journal and its undo)
  are plain C with no Next calls, built and tested on the host with
  `make test`: one test per row of every table in this document.

## Memory map (Architect, 13 Dec)

The .NEX runs in NextZXOS's 48K mode: the CPU sees 64 KiB as eight 8 KiB
slots, each set by the MMU registers (nextreg 0x50 + slot number). Code, the
static data and the stack alone nearly fill them, and the work stage will need
a 32 KiB inflate window and bigger buffers, which can never fit in 64 KiB. So
**big buffers live in extra 8 KiB RAM pages** that the installer maps into the
one free slot.

| slot | addresses | holds | rule |
|---|---|---|---|
| 0, 1 | 0000-3FFF | NextZXOS / ROM (the esxDOS API is called through it) | never remapped; **never the address of a buffer given to esxDOS** |
| 2 | 4000-5FFF | the ULA screen, the system variables (NextZXOS's 48K interrupt routine writes them) | never remapped |
| 3 | 6000-7FFF | **the window slot**: free RAM in 48K mode | the installer maps its own page here (MMU3, nextreg 0x53) at the start and puts the original page back before it ends |
| 4, 5, 6, 7 | 8000-FFFF | the .NEX's code and read-only data from 8000; its BSS (small statics) above it; the stack at the top (FF58, growing down) | fixed by the loader; the stack keeps at least 3 KiB below FF58 (the build checks BSS end <= F358) |

* **Pages (allocation):** the .NEX *carries* its extra RAM: the build puts a
  one-byte section `PAGE_80` in `win.asm`, so the header lists 16 KiB bank 40
  (pages 80 and 81 = 0x50, 0x51) and the loader writes it, as it does the code.
  No allocator is called (the API doc allows no M_P3DOS, so no IDE_BANK). Cost:
  the .NEX grows by 16 KiB. Page 80 is the **work page**; page 81 is the
  spare (the first page of the inflate window). Bank 40 is inside a 1 MB
  Next, so every model has it. **To verify on the Next:** that NextZXOS keeps
  nothing alive in pages 80/81 while a .NEX runs.
* **The work page (page 80, mapped at 6000 for the whole run, zeroed at
  start)** holds everything big and fixed, in one `struct win` (winmap.h):
  `0x6000` the CRC tables (4 x 256 bytes, page aligned: crc_zxn.asm), the
  screen text (`struct view`), `iobuf` (2048 bytes), the journal's path and
  record buffers; the rest (about 3.5 KiB) is for the file chooser's list.
  Everything the screens and checks use at the same time is in the one page,
  so no screen has to map anything.
* **The inflate window (work stage, later):** 32 KiB = four 8 KiB pages, one
  at a time in slot 3 in place of the work page. While a window page is
  mapped nothing in the work page can be touched, so the inflate's own working
  set (its input buffer and the CRC tables, copied there) stays in BSS and
  the work page is mapped back after each window access: to be designed and
  measured with that step; it may need the spare page and more banks in the
  header (2 more 16 KiB banks).
* **esxDOS rule:** a buffer passed to an esxDOS call (read, write, path
  string, directory entry) must lie in a slot that is mapped at the call, and
  never in slots 0/1. So an esxDOS call is never made with a window page other
  than the work page mapped if its buffer is in the work page.
* **Host build:** the window is an ordinary 8 KiB array (`win_mem`); mapping is
  a no-op there, so the host tests do not change.
* **Walks:** JNext shows the mapping works (its MMU is exact); its esxDOS stub
  is not NextZXOS, so the rule for esxDOS buffers is checked on the Next.

### Memory plan for stage 4 (inst12w, 14 Dec; as built)

Main (slots 4-7) has only about 3 KiB of stack room (rule: BSS end 0xF358 at most), so the work stage cannot go into it.
Slot 3 (0x6000-0x7FFF) is the one swappable slot; the .NEX carries banks 40-43 (+48 KiB, 98816 B in all):
* **Page 80** (work page): struct win (screens, choices, journal block, iobuf) and the screen code, as before.
* **Page 81, unzip** (unzip.c): struct ustate (staging buffer 768 B = recent output and the file write buffer, zip input
  buffer 256 B, the command, Huffman tables, paths, the journal block at the offsets of page 80's) then the code (inflate,
  central directory, extract, unpack; from 0x9C0).
* **Page 82, steps** (steps.c): struct sstate (d32next.cfg / manifest scratch buffer, journal block, the order, paths) then
  the code (install, roms, work_run; from 0xA00).
* **Pages 83-86: the 32 KiB window ring.** Only `win_move` (winmove.asm, in main) touches them: it maps the page into
  slot 3, copies through a 128-byte bounce on the stack and maps page 81 back. A match whose source is older than the
  staging buffer is fetched from the ring, the rest is copied inside the staging buffer.
* **CRC-32 in page 81 and 82 is the nibble form** (crc_nib.asm, 16-entry table in code): the 1 KiB table of crc32_update is
  built lazily at 0x6000 of whatever page is mapped, so it must never run with page 81 or 82 mapped (found on JNext: it
  overwrote the staging buffer).
* **Rules.** Code in one page never calls code in another; main maps the page around the one call (unzip, steps) and maps
  page 80 back for screens, undo and summary. All esxDOS buffers lie in the mapped page. BREAK is polled at each flush and
  between files; its question (work_ask, in main) maps page 80 and maps the page back.
* **sccz80.** Reads through constant-address pointers ((T*)0x6300)[k], *(p+k), 0x6000+offset are miscompiled (folded to
  the constant, or a wrong offset): the pages are absolute asm symbols (win.asm: _win_mem, _umem_u, _umem_s) and members
  are taken as &sym.member; where a constant offset into an array of the page is still read, a local pointer is used.
  (Writes were fine; journal.c rec[0] and main.c iobuf[k] of the C-stage code were affected.)
* **Weighed and rejected:** window = the output file (a seek and read through FAT per far match); CRC read back after
  writing.

* **FIXCAS (fixcas, 16 Dec):** page 81 was 28 B from full, so its code is unchanged: check C5 (main, always mapped) notes the
  central directory entry of `FIXCAS.DOT` (`dotm[core]`, 1 + index, 0 = none) while it reads the directory, and the steps page
  extracts that entry with the existing one-member command. Page 82 grew by 333 B (0x1AB9 -> 0x1C06, of 0x2000); BSS end 0xF104
  (release, stack 3668 B), 0xF4DA (TEST, stack 2686 B).

### Settled for 1.2.1 (rel121, 20 Dec)
* **Missing core3.bit is not damage** (TBBLUE.FW 1.48: extra cores are version-checked through the .bit header UserID, and a
  flashed core no longer needs its core3.bit in the machine folder). main.c's same-version check skips a core3.bit that
  cannot be opened; a present one is compared as before. Cost: 30 B of main code (release BSS end 0xF261 -> 0xF27F).
* Version "1.2.1" needs no code: the version text comes from the package name up to the first character that is not a digit
  or a dot (ver[8] holds 5 + NUL), VERSION.TXT is compared part by part (1.2 < 1.2.1), and the screens only paste the text.

### Settled while building the work stage (inst12w, 14 Dec)
* No install.log. A package folder (carts, disks, tapes) missing in the core folder goes whole with one `add` record
  (undo removes the tree); an existing one is the user's and is left alone, so a package's demo carts are not merged into it.
* d32next.cfg comes from the package only if missing; it is rewritten (old one moved aside, `cfg` record) only when ROM keys are set.
* A ROMs-only job: a complete core (same version) whose machine has no ROM *set* (kept = in d32next.cfg and present) gets
  one, whether or not ROM files were found beside INSTALL.NEX (found files are then set up automatically; none found: screens 3c-3f).
* jf_exists also finds folders (the JNext stub's f_stat does not; real esxDOS does).
* The inflate trusts a package whose whole-zip CRC passed, apart from bounds checks; each member is checked for size and CRC-32.


## How it is built and tested, step by step (user, 8 Dec)

1. **Skeleton:** every screen of the flow map as a placeholder (its title,
   its menu, its keys) with every answer and event wired to the screen it
   leads to; the checks' results and the failures forced by a hidden test
   key. Walked through in ZEsarUX: every arrow of the map reached.
2. **One screen at a time:** each placeholder replaced by the real screen
   and work, with its host tests and its ZEsarUX run, reviewed line by
   line and tried on the Next before the next one starts.
3. tools/next/release.sh then ships INSTALL.NEX instead of INSTALL.BAS;
   tools/next/install.txt and its tests are removed.

## Settled while building the skeleton (8 Dec)

* 2s and 2n: in the skeleton they replace screen 2; in the real installer
  they are the end of the checks screen (its lines stay above).
* Screen 3a only appears when two or more cores can be chosen. When one of
  two cores has no room (C6), there is no menu of one: the core that fits
  goes on, and the checks screen says "Free space: no room for CoCo". A
  core whose only job is ROMs needs no room.
* 3a's items are numbered in order; "Both" is the last.
* The optional CoCo ROMs (3e, 3f) are asked only when the CoCo is set up for
  the first time (a new install, or no Color BASIC yet); an update never
  asks again about ROMs the user chose not to set.
* Disk BASIC is never shown dimmed: 3f only appears once Extended BASIC is
  set (rule 3's dimmed items stay for future use).
* DELETE on a Yes/No confirm means No; DELETE on screen 1 does nothing.

## Settled while building the choice screens (inst10, 13 Dec)

* The choices end in one struct, `struct choice` in flow.h (cores' jobs with JOB_NEWER = "Yes, replace it";
  per ROM slot: use, kept (already set in d32next.cfg: nothing to copy), the source file and, for a zip, the
  member number). The ROMs of a core that is not in the run are cleared on the way into screen 4.
* The file chooser is called through `flow_rom` (f->want says which slot); until it is built the Next build's
  placeholder returns "nothing chosen" (TEST: `browser=ok` returns the slot's standard file).
* A set row on 3c shows the file's name (a zip member: the zip's name), cut at column 32.
* Skip on 3e or 3f drops the Extended or Disk BASIC chosen earlier on those screens (after DELETE and back);
  what C7 found stays (a found Disk BASIC with Extended BASIC skipped is kept as found: open question for the work stage).
* C6: each core fits alone but not both = "Free space: one core only" and 3a without Both (it was never produced).
* 2n lists only the cores that have no job left (a core not chosen is not "already installed").

## Settled while building the file chooser (inst11, 13 Dec)

* **Listing.** One folder at a time: folders first, then only .ROM, .BIN and .ZIP files (any case), in the order the
  card gives them. The first items are "Switch to D:" (or C:; only when D: can be opened) and "Use this folder", then
  the entries; items are numbered 1-9 on every page, so a page holds 7 entries (8 without the drive item). **No list is
  kept**: the folder is read again for each page (one pass to count, one to fill), so there is no cap: any folder
  pages. The bar moving past the last (first) item turns the page; the body says "Page 2 of 4" only when there is more
  than one. An empty folder says "No folders or ROM files here."
* **Top.** The chooser opens in the folder INSTALL.NEX started from, found with F_GETCWD (`esx_f_getcwd`, the drive from
  `esx_m_getdrv` if the path has none; `jf_cwd`), and shows its full path ("C:/D32NEXT"). DELETE goes up folder by
  folder to the card's root ("C:/" or "D:/"); DELETE at a root goes back to the screen that opened it, nothing
  changed. The drive item switches to the other card's root. Checked in JNext (the stub answers "C:/" and
  "C:/ROMS/" after a chdir); on a real NextZXOS the call is documented in the esxDOS API but not yet tried:
  if it fails, the chooser falls back to the old design (start folder = top, shown as "(INSTALL.NEX's folder)",
  relative names, no way above it).
* **BREAK** in the chooser asks "Quit the installer?" like everywhere (rule 4): Yes ends the installer, No returns to
  the same place. DELETE on Yes/No = No, on an OK = OK.
* **Paths (the 39-character rule).** `choice.file` is 40 characters and is used as esxDOS opens it, so a path is never
  cut: a file in or below the start folder is stored relative to it ("ROMS/D32.ROM"; only if the start folder's own
  path is under 40 characters), any other file whole ("C:/ROOT.ROM", "D:/ROMS/D32.ROM"); the work stage opens the
  strings as they are. A file whose stored path is longer than 39 characters is **refused** with "That path is too
  long (39 characters at most). Use a shorter one."; a folder whose full path is 64 characters or more is not
  entered; "Use this folder" skips such files and says so after setting the others. Tested at 39 (accepted) and 40.
* **Choosing a file for a row**: a zip is tested member by member (size + CRC-32 from its directory, no unpacking) and
  the member that passes is set (`member` = its number in the directory); a plain file of the wrong size gets "That file is N KiB; a X is M KiB."
  (DragonDOS: 8 KiB, a 16 KiB file with DK at the start is accepted); a file recognised for the other Dragon 64 row is
  set on that row with "That is BASIC ROM n; set there."; a file recognised for the other core gets "That ROM is for
  the other core." (rule 4; the spec had no text: added); a known bad dump, or a file of the right size nothing
  recognises (also one recognised for another row of the same core), gets "This file is not a X that the installer can
  recognise. Use it anyway?" (No is the default, DELETE = No). Choosing a Dragon 64 ROM also sets the other one from
  the same folder (a zip: the same zip) unless that row is already set.
* **Use this folder** tests every listed file of the folder and the members of every zip there (same tests) and sets
  each recognised ROM of the calling core on its row; a row already set is left alone, the first file found wins. Nothing
  recognised: "No ROM files recognised in this folder." and the chooser stays. A line "Testing NAME" shows the progress.
* **Flow.** The chooser fills `ch->file`, `member`, `kept` = 0 for each slot it set, then the caller calls `flow_rom`
  for each of those slots, the slot asked for last (only that call ends the chooser and, on 3d-3f, moves on). 3e and
  3f are skipped when their ROM is already set (by "Use this folder" on 3d).
* **Disk BASIC needs Extended BASIC** (the core's ROM page says DOS needs it): on the way into screen 4, if Extended
  BASIC is not set up and Disk BASIC is not already set in d32next.cfg (`kept`), Disk BASIC is not set up either (so a
  Disk BASIC that C7 found beside INSTALL.NEX is dropped when 3e was skipped; it answers the open question above).
* **Memory.** The chooser and the ROM tests did not fit the main 64 KiB part (stack 3 KiB rule), so flow.c reads the
  work page at constant addresses (smaller code), and `rom.c` plus the listing and scanning half of `chooser.c` are linked into the
  work page's free end (win.asm pads 0x1600 for struct win; `#pragma codeseg PAGE_80`). The "list" the memory map
  planned for that end is not needed, but the end is now full (about 120 bytes left): the work stage must find its
  room elsewhere (page 81, more banks). **For the work stage:** code in that section lives in slot 3 and is gone whenever
  another page is mapped there (e.g. the inflate window), so never call rom.c or the chooser's listing/scanning code
  (`rom_*`, `zip_*`, `kindof`, `join`, `rel`, `list`, `scan_file`) while slot 3 holds something else.

## Decided (user, 8 Dec)

* 1.2 is held for this installer.
* C: only; never write to another card; read packages and ROMs from
  anywhere.
* No machines folder on C: = no install, and no other choice offered.
* No Fresh install; core files always replaced as a whole set; settings
  migrated automatically if their format changes.
* One installer works with its own release's packages only.
* Unzip inside the installer.
* Journal and backups in `C:/tmp/d32next/`, so any later run can undo an
  unfinished install, and finished leftovers are always safe to delete.
* ROMs: automatic where possible; ROMs already set are kept and not
  offered; the installer only sets up the first run.
* 32 columns; numbers on every menu item; DELETE back; BREAK quit (asks
  first, also during the work).
* The installer stays a .NEX with its own file chooser (not the Browser,
  which a .NEX cannot call), as with the built-in unzip.
* After 1.2: look at the Next's own ROM configuration (Simon Goodwin: it
  should not ask for the ROM every time).
