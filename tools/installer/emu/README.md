# INSTALL.NEX in JNext 1.5.0 (headless)

Build: `make -C tools/installer nex TEST=1` -> build/INSTALL.NEX.
Run (card read-only, NEX served by the esxDOS stand-in from its own directory):

    mkdir -p /tmp/inst1 && cp tools/installer/build/INSTALL.NEX /tmp/inst1/ && cd /tmp/inst1
    QT_QPA_PLATFORM=offscreen jnext --headless --sdcard ~/.jnext/sdcard/jnext-sdcard.img \
      --sdcard-readonly --load INSTALL.NEX --esxdos-stub \
      --delayed-screenshot s1.png --delayed-screenshot-frames 600 --delayed-automatic-exit-frames 610

~8 s per run. Screens:
- shots/01-welcome.png: screen 1 "D32Next 1.2 installer", ENTER start / BREAK quit. OK.

Scripted walk: `tools/installer/emu/run.sh SCENARIO.TST KEY...` (see header of run.sh; shots in $OUT, default
/tmp/inst-run). the walk is a generated .jds script (one run, many shots; BREAK and DELETE are the Next extended keys).

Happy path (scenario os=ok machines=yes journal=none dragon=good coco=good space=both work=ok;
keys ENTER ENTER ENTER DOWN ENTER; the summary appears ~100 frames after the last key, so shoot late):
- shots/02-checking.png: screen 2 "Checking this Next": rows ok, ROM lists. OK (label reads "NextZXOS 2.10a" on the 26.11 card: fixed text or stale version string, not checked).
- shots/03-which-core.png: menu 1 Dragon / 2 CoCo / 3 Both, Both highlighted, DELETE back. OK.
- shots/04-extbasic-3a.png: screen 3a "Extended BASIC is optional", choose/skip. OK.
- shots/05-installing.png: screen 4 "Installing" step list, BREAK stop. OK (CoCo lines unmarked: the scenario ends at once).
- shots/06-done.png: screen 5 "Done", both cores installed, ROM list, "Press any key to quit". OK. Any key then returns to NextZXOS's welcome.
- Note: a shot taken too early shows a half-drawn screen ("Done / Dragon 32/6"): screens are drawn visibly, not a bug.

BREAK / DELETE walks (run.sh, same scenario):
- `enter BREAK` -> shots/07-quit-prompt.png: "Quit the installer?" 1 Yes / 2 No, No highlighted. OK.
- `enter BREAK enter` (No) -> shots/08-quit-no-back.png: back on "Checking this Next". OK.
- `enter enter DELETE` (menu 1/2/3, DELETE back) -> shots/09-delete-back.png: back on "Checking this Next". OK.

Real C1/C2 (no os/machines overrides in the scenario):
- shots/10-real-c1-c2.png: the esxDOS stand-in reports version 1.94 (not a NextZXOS), so the real C1 shows "NextZXOS 1.94 old" and the stop path. The real read works; the happy path cannot run under the stub without os=ok.
- shots/11-real-c2-missing.png: with os=ok, the stub has no C:/machines: real C2 stops with the "no machines folder" text. Both stop paths OK. Real version text on hardware (BCD nibbles of M_DOSVERSION, e.g. 2.08) is unverified; the stub is the only run so far.

Real C4 (packages; scenario os=ok machines=yes journal=none space=both work=ok, no dragon=/coco=; test zips from
`sh tools/next/release.sh 1.2-test /home/claude/relbuild /home/claude/inst-pkg`, not committed, copied beside INSTALL.NEX with
`EXTRA="zip zip" F0=3400 OUT=... sh emu/run.sh SCENARIO enter`; F0 = frame of the first key):
- shots/12-real-c4.png: "Packages: Dragon, CoCo  ok" after the real size + CRC-32 check of both zips (pkgsums.h made from these zips; any other zip gives P_DAMAGED).
- While it runs the screen shows one line, "Packages: checking Dragon 55%" (then CoCo). Time in JNext with the asm CRC
  (crc_zxn.asm, 113 T/byte): ~230 frames per zip (650 KB each, 4 KiB reads), ~460 frames (~9 s at 50 Hz) for both, plus
  ~500 frames of start-up (done by frame ~960); the plain-C CRC took ~1250 frames per zip (~2640 for both). 5.7x faster.
  shots/13-crc-selftest.png: scenario `crctest=1` (TEST build) shows "CRC asm PASS" (known CRCs of python zlib). Scenarios that set dragon=/coco= skip the check.
- Not walked yet: damaged zip (wrong size/CRC) and another version's zip (P_OTHER, opendir "."): untested.

Real C5 (what is installed; scenario as C4, no dragon_inst=/coco_inst=; folders reach the stub root through EXTRA, run.sh copies with -r;
fixtures made from the zip contents in /home/claude/inst-pkg/fx/<name>/machines, not committed; `F0=5000`, ~35 s per run; shots are LAST.png):
- shots/14-c5-none.png: no machines/<core> folder: "No previous install" (Dragon and CoCo).
- shots/14-c5-same.png: Dragon folder = zip contents, VERSION.TXT equal: "v1.2 is already installed" (CoCo none).
- shots/14-c5-differs.png: one byte of d32mon.bin changed: "v1.2 is installed: repair". shots/14-c5-missing.png: fastfp.pat removed: same.
- shots/14-c5-v11.png: VERSION.TXT 1.1: "v1.1 is already installed". shots/14-c5-cfgonly.png: core.cfg alone: "v1.1 ..." (older).
- shots/14-c5-v99.png: VERSION.TXT 9.9: "v9.9 is already installed and newer" (wrapped).
- Core files = members directly in machines/<core>/ except d32next.cfg (media subfolders are the user's). Dragon check (2.2 MB core3.bit) adds ~800 frames.
- iobuf is now 2048 bytes (the code growth put BSS_END past 64K with 4096; now 0xFD08, stack top 0xFF58).

Real C6 (free space; scenario as C4 without space=; `free=<KiB>` in a TEST scenario overrides the free space, the comparison code still runs; the JNext card is not nearly full):
- shots/15-c6-ok.png: normal card: "Free space ok". shots/15-c6-3b-newer.png: fixture VERSION.TXT 9.9, `enter enter 1`: "v9.9 of Dragon 32/64 is already installed. Replace it with v1.2?" / "2 No, keep v9.9".
- shots/15-c6-nothing.png: free=600 (KiB): stop "C: needs 2.7 MB free for the Dragon core and has 0.5 MB." shots/15-c6-one.png: free=2500: same stop, has 2.4 MB (the CoCo core needs more than that too, so the one-core-only case is covered by test_flow only).
- Need = sum of the zip directory's uncompressed sizes (each rounded up to KiB) + 64 KiB, per core with a job. Free space = esx_f_getfree() (512-byte blocks, rst 8 F_GETFREE).
- TEST build: iobuf is 1024 (RELEASE 2048), the scenario file is read into iobuf; crctest uses 1024 (chained 1000+24).

Real C7 (ROM files; scenario c4.tst, no `roms=`, `F0=5000`; ROM fixtures are never committed, made from the local ROM set in /home/claude/inst-pkg/fx/r/{files,zip,unk,cfg}); the build now uses `-startup=31` (no console driver, about 2.3 KB less code):
- shots/16-c7-files.png: d32.rom, ddos10.rom, bas13.rom beside INSTALL.NEX: "ROMs: Dragon 32, DragonDOS" / "ROMs: Color BASIC" (the first run without any: "none yet").
- shots/16-c7-zip.png: only roms.zip (not a D32Next package; members matched by directory size + CRC): "Dragon 64, DragonDOS" / "Ext. BASIC, Disk BASIC".
- shots/16-c7-unk.png: bit-changed copies (unknown CRC) of every ROM: all recognised by content (DK/EX start, reset vector, "COLOR" text, FF 06 = Dragon 64 ACIA; reset vector >= $C000 = Dragon 64 ROM 2).
- shots/16-c7-cfg.png: machines/dragon + coco folders with d32next.cfg naming the files; CoCo dos= empty but disk11.rom in the folder is found too.

Real C3 (journal; 13 Dec). The esxDOS stand-in serves a HOST directory as C: (the per-run copy OUT/w; the SD card image is never read or written
by these walks), read-only unless `WRITABLE=1` (run.sh passes --esxdos-stub-writable). Fixtures: `python3 -I emu/c3fix.py finished|unfinished|undofails DIR`
(journal.txt in the 20-byte records of journal.c, plus the files); scenario os=ok machines=yes dragon=good coco=none dragon_inst=none coco_inst=none
space=both work=ok (no journal=); `EXTRA="<fixture>/*" WRITABLE=1 F0=700 OUT=... sh emu/run.sh SCEN enter`; inspect OUT/w afterwards.
- shots/17-c3-none.png: no tmp folder: no line, tmp not created. 17-c3-finished.png: journal ends with `end`: folder deleted, the new core3.bit stays, no line.
- shots/17-c3-unfinished.png: "Restored Dragon 32/64 1.1 ok". Afterwards in OUT/w: core3.bit, d32mon.bin, d32next.cfg are the OLD contents, the added newdir is gone,
  keep.txt (the user's) is there, tmp/d32next is gone (tmp stays).
- shots/17-c3-undofails.png: core folder missing, so the old file cannot go back: stop text "An earlier install did not finish and could not be undone...", journal and old/ kept,
  the record that was undone first is marked `-`. shots/17-c3-undofails-rerun.png: with machines/dragon made, the next start finishes it (core3.bit back, folder deleted).
- shots/18-work-page-c4.png: real C4 with the CRC tables in the work page (page 80 in slot 3) and the regenerated pkgsums.h: "Packages: Dragon, CoCo ok". 13-crc-selftest-workpage.png: crctest=1 PASS.

Choice screens 3a-3f (inst10, 13 Dec; `sh emu/walks-choices.sh [PATTERN]`, ~25 s a walk, shots in emu/shots/NN-name-*.png = after key NN, LAST = at the end; git ignores them like every png):
- Needs the TEST build, the test zips in /home/claude/inst-pkg, `sh emu/fixtures.sh /tmp/fx` (card folders machines/<core> with VERSION.TXT 1.1/1.2/9.9 or the package's own files; ROM sets beside INSTALL.NEX from the local ROM set; a roms.zip), and the scenarios in emu/scen (real.tst: real C4-C7; cancel.tst is real.tst now; oneonly.tst / nomenu.tst: C6 overrides). Checks run for real, so first keys at frame 6000 (7500 when a core is installed as the package has it).
- 19-3a-*: menu (bar moves; Both bar start), dragon / coco / both (summary), oneonly (free=3000: "Free space: one core only", no Both: found while walking, C6 never gave SP_EITHER), romsonly (Dragon as the package: "set up ROMs"), nomenu (no room for CoCo: no menu of one), delete, break.
- 20-3b-*: dragon / yes / no (2n lists only the cores without a job) / both-no (the CoCo goes on) / delete / single (no 3a before it) / two (both newer, one 3b after the other) / roms (Yes then 3c).
- 21-3c-*: empty, d32 (Done appears, bar on it), d64 / d64-one (ROM 1 alone: no Done), ddos (no Done), done, cancel (chooser returns nothing: unchanged), found (real C7 names the file as the card shows it, e.g. DDOS10.ROM), found-d64 (complete machine: 3c skipped), found-zip (a zip member shows the zip's name), delete, both (3c then 3d), from3b.
- 22-3d..3f-*: color, ext, disk, set, e-skip (no 3f), f-skip, delete (back through 3f, 3e, 3d to the checks), cancel, found (Color BASIC found: 3d skipped), allfound (no screen), update (an update never asks the optional ROMs), update-nocolor (no Color BASIC yet: asked).

File chooser (inst11, 13 Dec; `sh emu/walks-chooser.sh [PATTERN]`, shots 23-chooser-*.png; fixtures `sh emu/fixtures.sh /tmp/fx` makes /tmp/fx/ch-tree):
- The stub serves one host folder as both C: and D:, with 8.3 short names (so D: switching is walked, but both drives show the same files); the chooser opens in the folder INSTALL.NEX is in: items 1 Switch to D:, 2 Use this folder, 3 FOLDERAA/, 4 MANY/, 5 ROMS/, 6 SWAP/, 7 the zip. In ROMS: 3 DEEP/, 4 BAD.ROM, 5 EIGHT.ROM, 6 ROMS.ZIP, 7 BAS13, 8 D32, 9 D64_1 (page 1 of 2).
- Walks: list, folder (in and DELETE up to the screen), choose (a ROM), zip (a member), usefolder, unknown (+ Yes / No), size, nozip, swap, pages, long (path over 39 / folder over 37), drive, break, coco (Use this folder on 3d: 3e/3f skipped), coco-other.
- The placeholder walks of 21/22 that chose a file are gone from walks-choices.sh (test_flow covers the flow after a choice).
