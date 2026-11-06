# D32Next working rules

* Every agent thread runs with the interruption guards in
  docs/ARCHITECTURE.md, "Interruption guards". Put that numbered block in every
  agent brief, add the agent to the watchdog, and back up when it starts.
* ROMs and disk images are never committed or shipped publicly. GPLv3-compatible
  code only. Minimalist style: no single-use helper functions.
* After a container restart: `rm -rf sim/*/build`, then resume from
  docs/progress/*.md.
* Testing (user, 1 Nov; revised the same day):
  - Per feature branch: only the gates the change can affect (area table at
    the top of tools/gates.sh; GATES='dir:target ...' sh tools/gates.sh),
    plus `sh tools/gates.sh smoke` (~30-45 min). E.g. an
    FDC change: dos, fmt, media, os9, board roms; not tape/rec/cue/rate.
  - Merge to master: the same targeted gates + smoke, on the merged result.
  - Full suite: periodic, not per merge: before any tester package, Vivado
    build for hardware or release, and otherwise about weekly, run in the
    background while work continues (`sh tools/gates.sh full`). Tag a fully green master `green-<date>`;
    a failure is bisected between green tags.
  Put this in every agent brief.
* Idle containers are reclaimed (1 Nov: two lost gate runs). A detached
  `setsid nohup` run dies unless something in the session stays active, so
  whoever owns a long run keeps a run_in_background waiter on it (re-armed
  until DONE). Never tell an agent to drop its waiters while its run is going.
