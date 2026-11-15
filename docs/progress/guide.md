# guide: v1.0 user guide + release notes

## Resume after interruption
1. Read this note; `git -C /home/claude/guide log --oneline -5` for the last commit.
2. Check which of docs/GUIDE.md, docs/RELEASE-NOTES.md exist and how far they go.
3. Continue from "In progress"/"Next"; do not redo "Done".
4. Docs-only: no gates. Finish with `git rebase master`.

## Done
- docs/GUIDE.md (sources: README, BOARD, MEDIA, fw/menu.c media.c main.c mon.c,
  package.sh, core.cfg, ROADMAP, ISSUES, distro-26.11, debug-monitor).
- docs/RELEASE-NOTES.md (1.0 draft, date TBD, testers TBD).
- README.md links docs/GUIDE.md.

## In progress
- (none)

## Next
- Rebase onto master, report.
