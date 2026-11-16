# pinet progress (Pi-hosted hard disks + network plan)

## Resume after interruption
1. cd /home/claude/pinet (branch pinet, worktree of /home/claude/d32next). Do not merge to master.
2. Read this file, then `git log --oneline -5`.
3. Output: docs/investigations/pi-storage-network.md (250-400 lines) + pointer in docs/ROADMAP.md under M15/M18.
4. Commit every 30-40 min; message trailer: Co-Authored-By / Claude-Session lines.
5. Finish with SubagentHandback (commit, short answer, staging summary, questions).

## Done
- worktree created; docs read; research done (16 Nov). Key facts:
  XRoar 1.12.1 has ide/nx32/mooh/becker, NO ide-dragon profile (m18 wrong);
  Becker in XRoar is wall-clock (recv per status read) -> data-level compare only;
  Dragon OS-9 v1.2+v2.0 Clock installs only F$Time (no F$VIRQ) -> dwio loops
  unless server isn't DW4 (dwio skips IRQ/VIRQ then); dwread_becker 49 cyc/byte;
  KS3: all 28 accel_io wired; NextPi 115200 default, 2 Mbit via pisend;
  user's KS3 is accelerated (Pi fitted; coordinator 16 Nov 23:16).

- plan written (379 lines, incl. MPI section 6a per user 23:22), ROADMAP
  pointers under M15 and M18.

## In progress
- final commit, SubagentHandback
