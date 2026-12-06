# Architect handoff (start a fresh Architect chat from here)

Updated 6 Dec 2026. The Architect plans, delegates (one agent at a time),
reviews, merges and reports. Read CLAUDE.md first (working rules, testing,
usage economy), then this note, then docs/progress/<agent>.md of any running
agent.

## State
- Repo /home/claude/d32next, origin https://github.com/NightIsland/D32Next.git.
  Main 5488c67 + docs: snapshots phase 1, installer 1.2, fast FP (M10.4).
- v1.0 released. v1.1 packaged, awaits tester confirmation; the user
  publishes it (tag on 40b8af3). The user creates releases and tags.
- v1.2 in progress. User, 5 Dec: no full tests and no packaging yet (more
  features coming).

## Running
- Agent "snap2" (snapshots phase 2, firmware): worktree /home/claude/snap2,
  branch snap2 (pushed), progress docs/progress/snap2.md. Started on Opus
  before the usage rules. Step 0 was finding firmware space without touching
  the stack guard. On its report: review, merge per CLAUDE.md.
  A new chat cannot SendMessage the old agent: if it has stopped, start a new
  Sonnet agent with "resume from docs/progress/snap2.md".

## Waiting on the user
- Vivado build + hardware test of snapshots + fast FP + installer (asked
  6 Dec): +FP on the Turbo row, 1x<->16x mid-program, Enhanced ROMs (no +FP),
  CoCo, timing (device ~82% full), installer items in docs/investigations/
  installer-1.2.md "For the user to try".
- Resident firmware stack guard: 28 bytes spare over 3,072 (high-water
  1,328). An agent's attempt to lower it was refused by permissions; asked
  the user whether a smaller guard is acceptable.
- Whether the 9 s reboot fallback is still slow.

## Next, in order (one agent at a time, Sonnet)
1. Merge snap2.
2. The core's ROM page wording (fw/; installer spec "The core's ROM page").
3. RELEASE-NOTES 1.2 section.
4. Then ask the user what else goes into 1.2. Parked: testsplit; D32 unrolled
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
