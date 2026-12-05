# Installer for 1.2: spec (draft for the user's comments)

Agreed with the user on 4-5 Dec 2026 (his outline, then this design). Status:
draft, not built. The 1.1 installer (tools/next/install.txt) stays until this
replaces it.

## Goals

* Fewer questions. Y/N questions and cursor menus, no drive letters or typed
  paths unless the user wants them.
* Nobody needs the README: every screen says what it is looking for, why a
  try failed, and what to do next.
* Re-running it is always safe: it updates, it never loses the user's
  settings, media or ROMs.

## Packages

* Two archives per release: `D32Next-<ver>-Dragon.zip` and
  `D32Next-<ver>-CoCo.zip` (tools/next/release.sh), plus `INSTALL.BAS` beside
  them (also inside each zip, for anyone who unzips first).
* Each zip holds `machines/<core>/...` as now, plus `MANIFEST.TXT` (file,
  size, CRC32) and `VERSION.TXT` (one line, e.g. `1.2`), both copied into the
  core folder. VERSION.TXT is how a later installer knows what is installed.

## NextZXOS facts the design rests on (NextZXOS 2.10a, checked 4 Dec)

* `.BROWSE [-t EXT]... [-f] [-p PROMPT] [-m] VAR$` (NextZXOS 2.07+) opens the
  Browser and returns the chosen file in VAR$. It picks files, not folders; -m
  allows changing drive.
* `.UNZIP [-j] [-o] [-q] [-v] ZIPFILE` extracts into the current folder; no
  destination option; without -o it asks y/n/a/q per existing file.
* Cores start only from the boot card's `machines` folder (26.11 core
  browser, no flashing). `.CORE` starts flashed cores only, so the installer
  does not offer "start now".
* NextBASIC on 2.10a in ZEsarUX sent later GO TO/RETURN/RESTORE astray after
  trapped errors, typed INPUT or READs; the 1.1 installer avoids it by starting
  each step from a fresh LOAD. Keep that structure unless the user's hardware
  runs show the fault is emulator-only.

## Screens

Every screen has the title "D32Next <ver> installer - step n of 4", a
one-line explanation, and a footer with the keys (ENTER choose, BREAK back,
arrows move). Menus use a highlighted line moved with the cursor keys
(INKEY$), numbers as shortcuts.

1. **What to install.** Lists the D32Next zips found beside INSTALL.BAS,
   each with its status, e.g.
   `Dragon 32/64   1.2   installed: 1.1 -> update`
   `Tandy CoCo 1/2 1.2   not installed`
   plus `Look elsewhere (Browser)`, `ROMs only`, `Quit`. One zip found: it is
   highlighted, ENTER takes it. An install with no VERSION.TXT (1.1 or older)
   shows `installed: earlier version`.
2. **Where.** "Install on the card you started the Next from? (Y/N)". N:
   "Install on the other card instead? (Y/N)", with the note "The Cores menu
   only lists cores on the card the Next starts from. To use this copy,
   start the Next from this card." (Reworded 5 Dec: the user found the
   first wording confusing.) The path is always `<card>:/machines/<core>`.
3. **Plan, then install.** One screen lists what will happen, then ENTER
   does it, BREAK cancels:
   * replaced: the core files (core3.bit, core.cfg, d32mon.bin, core.nxi,
     VERSION.TXT, MANIFEST.TXT), always together;
   * kept: d32next.cfg (the user's settings), disks/, tapes/, carts/,
     snaps/, ROM files;
   * new: anything in the package that is missing (e.g. the test disk).
   `F` = fresh install: the old d32next.cfg is kept as d32next.bak and the
   package's one used. Doing it: `.UNZIP -q` into `<card>:/tmp/d32next`,
   check every file against MANIFEST.TXT (size; CRC if `.CRC32` can be read
   back), MOVE each into place (same card: a rename, no copy), remove the
   temporary folder. Progress shows one line per group with a tick.
4. **ROMs.** "Choose any ROM file in the folder where your ROMs are, or a .zip
   of ROMs" (`.BROWSE -t rom -t bin -t zip -m`). A zip is unzipped into
   `<card>:/tmp/d32roms`. Every file of a ROM size (8 or 16 KiB) in that
   folder is identified by CRC against XRoar 1.13.1's ROM table (src/rom.c:
   Dragon 32/64 incl. 200-E and p:woolham, Colour/Extended/Disk BASIC,
   DragonDOS/DOSplus/SuperDOS; bad dumps flagged), else by size and name.
   A table shows what was found:
   `Dragon 32 BASIC   d32.rom       ok`
   `DragonDOS 1.0     ddos10.rom    ok`
   `Dragon 64 ROMs    not found     (optional)`
   It asks only when needed: two candidates for one role (cursor pick),
   an unknown dump ("not a known ROM; use it anyway? Y/N"), or a change to an
   existing setting ("Your settings use ddos12a.rom; use ddos10.rom instead?
   Y/N"). Chosen ROMs are copied under the standard names and written into
   d32next.cfg (rom=, dos=, d64rom1=, d64rom2=; CoCo: rom=, ext=, dos=).
   Not found: try again / skip.

Finish: a summary of what was done and what is missing ("Dragon 32 BASIC is
needed: put d32.rom in C:/machines/dragon or choose it later on the core's
ROM page"), the next step ("Open the core browser and choose Dragon 32/64"),
and a note that the Next asks once to update a changed core if it was
flashed to a slot. The same text is saved as `install.log` in the core folder.

`ROMs only` runs step 4 for an installed core. `Tidy` (rename an old
`machines/<core>` on the other card to `<core>.old`) stays as a menu item.

## The core's ROM page (same release)

The page that opens by itself when no BASIC ROM is set is what testers met
(not a Next firmware prompt: our core.cfg has no `userfile=` line). Make it
explain itself: title "Choose your ROM files", each row marked *needed* or
*optional*, footer "ENTER on a row: choose a file   BREAK: done". With the
installer writing d32next.cfg, a normal install never sees it.

## Open checks before building

* Can `.CRC32`'s result be read back in BASIC (output redirected to a file)?
  If not: sizes and names in the installer, the CRC check stays in the core.
* NextBASIC MOVE of a file between folders on the same card.
* The NextBASIC fault above on real hardware (user's 1.1 installer runs).
* Cursor-key codes from the Next keyboard and a PS/2 keyboard via INKEY$.

## Testing

tools/next/test_install.sh extended (manifest, version file, the replace/keep
rule), and ZEsarUX runs (/home/claude/chernandezba/bc): fresh install,
update over 1.1, update over 1.2, ROMs from a folder and from a zip, unknown
and bad dumps, other-card install, ROMs only, BREAK at every step.
