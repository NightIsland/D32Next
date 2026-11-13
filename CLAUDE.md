# D32Next working rules

* Every agent thread runs with the interruption guards in
  docs/ARCHITECTURE.md, "Interruption guards". Put that numbered block in every
  agent brief, add the agent to the watchdog, and back up when it starts.
* ROMs and disk images are never committed or shipped publicly. GPLv3-compatible
  code only. Minimalist style: no single-use helper functions.
* After a container restart: `rm -rf sim/*/build`, then resume from
  docs/progress/*.md.
* Testing (user, 1 Nov; revised 13 Nov: cache, rebase-then-gate, short forms):
  - Per feature branch (~1-1.5 h): the short targeted gates of the areas the
    change can affect (area table at the top of tools/gates.sh; GATES='dir:target
    ...' sh tools/gates.sh), plus `sh tools/gates.sh smoke`. E.g. an FDC
    change: system dos-short d64-short, board os9-short (+ smoke's fmt/os9/
    media-short); not tape/rec/cue/rate.
  - Rebase-then-gate: rebase onto current master before the final targeted
    gates + smoke; the merge is then a fast-forward of the tested tree and
    needs no re-run. If the merged tree differs from the gated one only in
    docs, the branch's gates stand (the cache enforces this by itself).
  - Gate cache: tools/gates.sh skips a gate whose input fingerprint (sha256
    over every file and setting it reads; gates.sh header) already PASSed in
    any worktree (sim/gates/cache.txt + /home/claude/gatecache.txt), so
    unchanged code is never re-proved and a re-run after a docs-only or
    already-gated merge takes minutes. NOCACHE=1 forces a run.
  - Full suite (long forms): periodic, not per merge: before any tester
    package, Vivado build for hardware or release, and otherwise about weekly,
    run in the background while work continues (`sh tools/gates.sh full`;
    cached gates are skipped, `full force` re-runs all). Tag a fully green
    master `green-<date>`; a failure is bisected between green tags.
  Put this in every agent brief.
* Idle containers are reclaimed (1 Nov: two lost gate runs). A detached
  `setsid nohup` run dies unless something in the session stays active, so
  whoever owns a long run keeps a run_in_background waiter on it (re-armed
  until DONE). Never tell an agent to drop its waiters while its run is going.
