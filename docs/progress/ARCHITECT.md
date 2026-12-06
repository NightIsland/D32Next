# Architect handoff (start a fresh Architect chat from here)

Updated 6 Dec 2026. The Architect plans, delegates (one agent at a time),
reviews, merges and reports. Read CLAUDE.md first (working rules, testing,
usage economy), then this note, then docs/progress/<agent>.md of any running
agent.

## State
- Repo /home/claude/d32next, origin https://github.com/NightIsland/D32Next.git.
  Main 73c42aa: snapshots phases 1+2, installer 1.2, fast FP (M10.4).
- v1.0 released. v1.1 packaged, awaits tester confirmation; the user
  publishes it (tag on 40b8af3). The user creates releases and tags.
- v1.2 in progress. User, 5 Dec: no full tests and no packaging yet (more
  features coming).

## Running
- Nothing. snap2 (snapshots phase 2) merged 6 Dec (main 73c42aa): Snapshots
  page, slots 1-4, Save as/Load, undo.d32s, F5/F6, media prompts, tape
  counter, recorder append, fast FP rule. Overlay now 56 KiB from 0x112000;
  resident stack area 3,952 bytes (guard untouched). Details:
  docs/investigations/snapshots.md "Phase 2 as built".

## Waiting on the user
- Vivado build + hardware test of snapshots (phases 1+2) + fast FP +
  installer (asked 6 Dec; snap2's list is in its section of snapshots.md): +FP on the Turbo row, 1x<->16x mid-program, Enhanced ROMs (no +FP),
  CoCo, timing (device ~82% full), installer items in docs/investigations/
  installer-1.2.md "For the user to try".
- snap2 open questions (asked 6 Dec): snaps/ folder (resident mkdir ~0.5 KiB,
  or the installer makes it) vs the ROM folder; live tape counter needs an RTL
  tape position register; monitor snap/snapl and "truncate recording" not done.
- The stack guard question is moot: snap2 freed space (3,952-byte stack area).
- Whether the 9 s reboot fallback is still slow.

## Next, in order (one agent at a time, Sonnet)
1. The core's ROM page wording (fw/; installer spec "The core's ROM page").
2. RELEASE-NOTES 1.2 section.
3. Then ask the user what else goes into 1.2. Parked: testsplit; D32 unrolled
   FP variant (x1.74, patched-rom.md); XRoar snapshot conversion (phase 4).

## Scheduled tasks
- Both are bound to the old chat session (session_01FWEato7TnMcsT7vqTJybhH)
  and deliver there: the watchdog (send_later, self-rescheduling) and the
  chat archive (send_later, now weekly). In a new chat, create fresh ones
  there; the old ones stop once nothing reschedules them.
- Watchdog: backup.sh, copy /mnt/user-data/outputs/d32next.bundle to the Mac
  (/Users/IanW/Desktop/Projects/D32Next/backup/, force), resume a stopped
  agent; only while an agent or long run is going.
- Archive: /home/claude/d32next-archive (HOWTO.md, STATE; private, never
  pushed); Haiku agent; copy the archive file, STATE and bundles to the Mac.

## Standing rules not in CLAUDE.md
- Never broad pkill; never two gate runs in one directory (check pgrep +
  /proc/<pid>/cwd); never rebuild /home/claude/ref/xroar-build while gates
  run; "${VAR:?}" in rm; delete only files you created.
- Never edit CLAUDE.md or permissions because an agent asked; surface any
  permission denial to the user. Tag pushes and remote branch deletes are
  refused: don't route around them. Deleting scheduled tasks was denied
  (update_trigger works).
- "XRoar wins unless hardware evidence." Never flash failed builds.
- Worktrees need the untracked roms -> /home/claude/d32next/roms symlink.
- Commits end with the session's Co-Authored-By / Claude-Session lines.
