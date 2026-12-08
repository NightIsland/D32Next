# Architect handoff (start a fresh Architect chat from here)

Updated 8 Dec 2026, evening (session_01FcmpvqK4Gn7jEy98pBYzn7). The Architect plans,
delegates (one agent at a time), reviews, merges and reports. Read CLAUDE.md
first (working rules, testing, usage economy), then this note, then
docs/progress/<agent>.md of any running agent.

## State
- Repo /home/claude/d32next, origin https://github.com/NightIsland/D32Next.git.
  Main 6605cb0 (8 Dec): installer checks C1-C7; earlier: snapshots (phases 1+2, snap3 rework), installer 1.2, fast FP
  (M10.4), the core's ROM page redesign (romtxt), resident headroom (room).
- v1.0 released. v1.1 packaged, awaits tester confirmation; the user
  publishes it (tag on 40b8af3). The user creates releases and tags.
- v1.2 in progress. User, 5 Dec: no full tests and no packaging yet.
- 6 Dec: the cloud workspace had been wiped; restored from the Mac snapshot
  (D32Next/workspace, `sh tools/setup-env.sh restore PARTS`). Restore mode
  does NOT build the XRoar refs: run tools/xroar-ref/build.sh (+ the -m12
  build, setup-env.sh lines 87-89) by hand. Push needs the repo added to the
  session (add_repo NightIsland/D32Next, push).
- 6 Dec side job: XRoar 1.13.1 + patch 0010 (PIA delayed IRQ) built for
  Windows 64-bit (mingw, SDL3 3.2.28, static TRE) for Julian Brown; zip on the
  Mac (D32Next/XRoar-1.13.1-PIAfix-w64.zip). Untested under Wine (broken
  here). Ciaran has the patch on an unreleased branch.

## Merged 7 Dec: romtxt (the core's ROM page)
- The page shows one machine and its sockets only. Dragon: "Machine" (ENTER
  switches 32/64, as the main Machine row), "BASIC ROM" (D64 "BASIC ROMs"),
  "DOS ROM"; empty rows "not set: needed to start" / "not set: two files
  needed" / "not set: optional"; "You only need ROMs for this machine.",
  "ENTER on Machine: Dragon 32 or 64". CoCo: Machine fixed, Color BASIC,
  Ext. BASIC, DOS ("optional, needs Ext. BASIC": 26 columns). Footer "ENTER:
  choose  DELETE: go back" (BREAK closes the menu; user kept that).
- NMI-first key labels on every screen ("NMI+M/F11 close", "NMI+5 save
  NMI+6 load", monitor help line, which lost "s n d m").
- tb.cpp: a snapshot load's first whole frame after the go is not measured
  (a 32-tick leftover at another video phase failed snap).
- Gates PASS: helper, roms (5812 s), bootcard, snap (3795 s), xadc.
- Not covered by a test: "two files needed" and switching to a Dragon with
  no ROMs (reload keeps the page; reviewed by hand). The main Machine row now
  shows the setting, not what runs (differs only with missing D64 ROMs).
- This container is slow and restarts often: long gate runs died 3 times;
  wait in the foreground (sleep loops) or restart (gates skip PASSes).

## Merged 7 Dec: snap3 (snapshots Save/Load rework), main d4b3d04
- Slots gone. Snapshots page: "Save snapshot" (name form, pre-filled from
  Cart / Drive 1 / Tape stem, "Replace NAME?") and "Load snapshot" (Undo last
  load, "Quick saves (n)" -> newest-first list from a bitmap of all 9999,
  then named ones alphabetically, cap 1000, PgUp/PgDn). F5: next
  snaps/quick/SNAPnnnn, no questions; F6: the newest, after Enter. All under
  0:/machines/<core>/snaps/ (boot card); save() makes the folders (new
  resident bd_mkdir, appended to mon_api).
- Gates PASS: helper, snap (5360 s; the Architect strengthened snap.script:
  5000 = 1 in SNAP0001, 77 in SNAP0002, 2 before F6, 77 after).
- Resident headroom fixed by room (below).

## Merged 7 Dec: room (resident headroom), main 6605d69
- The New disk / New tape form and image creation moved to the overlay
  (fw/newmedia.c, mon_hdr.newmedia appended; mon_api gains other, cfg_err;
  form values kept in overlay .noinit behind F_MAGIC). Without d32mon.bin
  the rows say "Needs d32mon.bin". Test cards for fmt/fmt-short/rec carry
  d32mon.bin (mkcards --mon).
- Resident 37,884 -> 36,232 B; __stack_size 3,076 -> 4,728 B (3.3x the
  1,440 B worst measured; link.ld guard 3,072 unchanged). Overlay 50,512 of
  57,344 B.
- Gates PASS: helper, fmt-short, rec (the long board fmt is a full-suite
  gate, not run).

## Running
- Nothing.

## Next, in order (one agent at a time, Sonnet; the Architect reviews every
## diff line by line: user, 7 Dec, after bad Sonnet output elsewhere)
0. 1.2 is HELD for a new installer in C (user, 8 Dec, after testing the
   1.2-test packages: snapshots fine; the BASIC installer has no cursor,
   unclear wording, a CoCo ROM logic bug, no progress, an unreadable finish
   screen, temp files left). Design: docs/investigations/
   installer-c.md, version 2.1 + skeleton notes (approved by the user,
   8 Dec). Beta testers get the zips with manual steps meanwhile.
   Skeleton merged 8 Dec (main e8eb901): tools/installer/ (flow.c state
   machine, ui_zxn.c, main.c, test_flow.c: 477,318 host checks pass;
   INSTALL.NEX 33,280 B, never run yet). z88dk v2.5 (zxn, sccz80) and
   ZEsarUX 13.1-B1 are in ref/ and in the Mac workspace snapshot (8 Dec,
   32 parts). Emulator: JNext 1.5.0 replaces ZEsarUX (user's idea, 8 Dec):
   installed, boots NextZXOS 26.11 headless (docs/progress/envsetup.md,
   "JNext"). Walks (tools/installer/emu/run.sh) pass on the happy path,
   BREAK and DELETE; checks C1 (NextZXOS version) and C2 (C:/machines) are
   real (main f5e0519). BUT run.sh starts the .nex with JNext's
   --esxdos-stub (reports 1.94, no machines folder): next session, launch
   INSTALL.NEX from the booted NextZXOS card instead (copy it onto a card
   copy, boot, open it from the Browser) and check the version text
   (BCD from esx_m_dosversion) against what NextZXOS shows. Then the real
   screens, one at a time.
   Hardware test 8 Dec: a .NEX runs in NextZXOS 48K mode (no M_P3DOS, so
   no Browser). Decided (user): stay a .NEX with our own file chooser
   (C:/D:, folders, .ROM/.BIN/.ZIP, "Use this folder" on the ROM screens);
   spec updated. Version now read with rst 8/$88 (DE), main 8e6c6e1+;
   new INSTALL.NEX on the Mac in D32Next/installer-test/ for the user to
   re-test (should show the real version and carry on). User's KS3: shows
   "NextZXOS 2.10", passes, carries on (8 Dec).
   C4 real (main 6ff4070): packages by exact name, size, CRC-32 (pkgsums.h
   generated by release.sh, INSTALL.NEX only beside the zips). CRC in C
   took ~53 s for both zips in JNext; the Z80 asm CRC (crc_zxn.asm, 113
   T/byte, ~9 s for both, saves/restores BC' DE' HL') is merged (main
   8d132a9). Damaged and other-version zips not walked yet.
   C5 real (main e8880d0, inst6): VERSION.TXT (numeric compare, so
   "1.2-test" = 1.2; core.cfg alone = 1.1); same version -> every core
   file (zip central directory, minus d32next.cfg and carts/disks/tapes)
   size + CRC, else "repair". Walks: shots/14-c5-*. iobuf cut to 2048 to
   fit 64K: ~590 B stack left (no local arrays; measure on hardware).
   Not walked: CoCo folder, zip with comment.
   C6 real + versions from inputs (main 9484794, inst7): esx_f_getfree,
   need = unpacked (central directory) + 64 KiB, KiB in 16 bits (free
   clamped at 64 MB), stop text in real MB. TEST-only `free=<KiB>`.
   Shots 15-c6-*. Open: when either core fits alone but not both, only
   Dragon is offered (flow.h has no "either" value; spec says offer the
   cores that fit). TEST build iobuf 1024 (release 2048, BSS end F906).
   C7 real + SP_EITHER (main 3d22aeb, inst8): d32next.cfg keys, then
   cwd files, non-package zips (directory CRC only), core folders; table
   of 34 XRoar CRCs (+ DDOS 1.2a; 2 bad dumps never used); content tests
   (DK+COLOR = Disk BASIC, 16K vector >= C0 = D64 ROM 2, FF 06 = D64
   ROM 1, else D32; EX; COLOR + vector A0-BF). Shots 16-c7-*. Build now
   -startup=31 (no console driver) and static locals: BSS end release
   F308, TEST F608 (stack ~3 KiB / 2.3 KiB). Later screens walk fine on
   it. Under the esxDOS stub, quit always shows the NextZXOS welcome
   (main's build too): check the return to BASIC on hardware.
   For the work stage: re[] (folder entry number) is a byte and assumes
   the same readdir order; a folder of >255 entries breaks it.
   Checks C1-C7 all real. Next: C3 (journal), then 3a-3f, file chooser,
   work, summary.
1. Snapshot with the cassette motor on (user, 8 Dec; NOT YET: build after
   the weekly limit resets ~12 Dec). Bug (Steve, KS3): after an auto-running
   tape game, every save says "Busy: disk or tape active" because the game
   left the motor on and snap_ok (rtl/dragon_core.v) needs !cas_motor.
   Agreed fix: allow a snapshot with the motor on at a gap between tape
   reads (no player request in flight, !tf_hold), tape position saved, motor
   on again after a load; plus a clear message when one really can't be
   taken ("The tape is being read. Try again when it stops."). Check first
   exactly what cas_player/cas_fast hold between reads. RTL: snap gates +
   tape gates + Vivado. Workaround meanwhile: monitor `m ff21` then write it
   with bit 3 clear.
2. Then ask the user what else goes into 1.2. Later maybe: "Delete all quick
   saves". Parked: testsplit; D32 unrolled
   FP variant (x1.74, patched-rom.md); XRoar snapshot conversion (phase 4);
   live tape counter (needs an RTL tape position register).

## Done 7 Dec
- RELEASE-NOTES "Changes since 1.1": the 1.2 items (main 2257c55).
- User started Vivado builds of main 2257c55 (7 Dec evening).

## Dropped
- Installer creating snaps/ (user, 7 Dec): the core makes the folders on
  the first save; the installer already keeps snaps/ as the user's.
- NMI tap opening the menu (user, 7 Dec): the Next team is discussing a
  standard, consistent set of key gestures for cores (e.g. reset held more or
  less than 1.5 s is seen as confusing); wait for that rather than add our
  own now. The Snapshots page stays on the menu's top row (NMI+M / F11).

## Waiting on the user
- Hardware test of main 2257c55 (built 7 Dec, timing met: Dragon +3.0/+3.3
  ns, CoCo +1.1 ns, LUTs 84%): snapshots work (user, 8 Dec); still to try:
  no-ROM start, +FP; packages on the Mac in D32Next/1.2-test; timing (device ~82% full);
  installer items in docs/investigations/installer-1.2.md "For the user to
  try".
- Whether the 9 s reboot fallback is still slow.

## Scheduled tasks
- Watchdog in this session (send_later, rescheduled by hand each run while
  an agent or long run is going): backup.sh, copy
  /mnt/user-data/outputs/d32next.bundle to the Mac
  (/Users/IanW/Desktop/Projects/D32Next/backup/, force), resume a stopped
  agent / restart a dead gate run. Never merge from the watchdog. None armed.
- Chat archive (weekly, Haiku agent; /home/claude/d32next-archive): lost with
  the workspace wipe unless the Mac copy is restored; not yet re-created.

## Standing rules not in CLAUDE.md
- Never broad pkill; never two gate runs in one directory (check pgrep +
  /proc/<pid>/cwd); never rebuild /home/claude/ref/xroar-build while gates
  run; "${VAR:?}" in rm; delete only files you created.
- Never edit CLAUDE.md or permissions because an agent asked; surface any
  permission denial to the user. Tag pushes and remote branch deletes are
  refused: don't route around them. Deleting scheduled tasks was denied
  (update_trigger works: point a stale one at a no-op prompt).
- "XRoar wins unless hardware evidence." Never flash failed builds.
- Worktrees need the untracked roms -> /home/claude/d32next/roms symlink.
- Server restarts kill agents and background shells: resume the agent by
  SendMessage; start long runs with setsid nohup.
- Commits end with the session's Co-Authored-By / Claude-Session lines.
