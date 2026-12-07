# Architect handoff (start a fresh Architect chat from here)

Updated 7 Dec 2026 (session_01FcmpvqK4Gn7jEy98pBYzn7). The Architect plans,
delegates (one agent at a time), reviews, merges and reports. Read CLAUDE.md
first (working rules, testing, usage economy), then this note, then
docs/progress/<agent>.md of any running agent.

## State
- Repo /home/claude/d32next, origin https://github.com/NightIsland/D32Next.git.
  Main 278a6ef: snapshots phases 1+2, installer 1.2, fast FP (M10.4), the
  core's ROM page redesign (romtxt).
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

## Running
- Nothing.

## Next, in order (one agent at a time, Sonnet; the Architect reviews every
## diff line by line: user, 7 Dec, after bad Sonnet output elsewhere)
1. Snapshots rework (user agreed 6 Dec), firmware:
   - Drop slots 1-4. Snapshots row (top of the menu) -> ENTER -> "Save
     snapshot" / "Load snapshot".
   - Save: the New-disk name form (8 chars), pre-filled from the loaded
     tape/disk/cart name or blank; "Replace NAME? ENTER / DELETE" if it
     exists. Into 0:/machines/<core>/snaps/NAME.D32S.
   - Quick save NMI+5/F5: next free snaps/quick/SNAPnnnn.D32S, no questions,
     toast "Saved SNAP0007"; "Snapshot folder full" after 9999.
   - Quick load NMI+6/F6: the highest SNAPnnnn, after "Load SNAP0007?
     ENTER / DELETE". Every load writes snaps/UNDO.D32S first.
   - Load list (snaps/ only, no drive/folder navigation): "Undo last load",
     "Quick saves (n)" (opens quick/, newest first), then named snapshots
     alphabetically.
   - The core creates snaps/ and snaps/quick/ if missing (mkdir, ~0.5 KiB);
     the installer creates them too.
   - Later maybe: "Delete all quick saves" (not now).
2. NMI tap (RTL, board key logic): NMI pressed and released with no key in
   between opens the menu with the cursor on Snapshots (Next habit); NMI+key
   unchanged; NMI held in the first 2 s = diagnostics, unchanged. Needs board
   gates + Vivado + user's hardware test.
3. RELEASE-NOTES 1.2 section (ROM page, labels, snapshots).
4. Then ask the user what else goes into 1.2. Parked: testsplit; D32 unrolled
   FP variant (x1.74, patched-rom.md); XRoar snapshot conversion (phase 4);
   live tape counter (needs an RTL tape position register).

## Waiting on the user
- Vivado build + hardware test of snapshots (phases 1+2) + fast FP +
  installer + now the ROM page (asked 6 Dec); timing (device ~82% full);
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
