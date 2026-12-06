# D32Next working rules

* Every agent thread runs with the interruption guards in
  docs/ARCHITECTURE.md, "Interruption guards". Put that numbered block in every
  agent brief, add the agent to the watchdog, and back up when it starts.
* ROMs and disk images are never committed or shipped publicly. GPLv3-compatible
  code only. Minimalist style: no single-use helper functions.
* After a container restart: `rm -rf sim/*/build`, then resume from
  docs/progress/*.md.
* Testing (user, 1 Nov; revised 13 Nov: cache, rebase-then-gate, short forms;
  28 Nov: firmware tier, narrow keys, test what the change touches; the full
  suite no longer gates builds or packages):
  - Per feature branch: the short targeted gates of the areas the change can
    affect (area table at the top of tools/gates.sh; GATES='dir:target ...'
    sh tools/gates.sh), plus `sh tools/gates.sh smoke`. Pick only gates that
    exercise the change, not ones with a fringe link to it. E.g. an FDC
    change: system dos-short d64-short, board os9-short (+ smoke's fmt/os9/
    media-short); not tape/rec/cue/rate.
  - Firmware-only branch (fw/ and test scripts, no rtl/): `sh tools/gates.sh
    fw` (firmware build with its stack check + the helper menu test, ~5 min)
    plus only the board gates whose scripts show the changed screens or use
    the changed code, with FWSCOPE naming them (e.g. FWSCOPE='helper roms'
    GATES='sim/board:roms' sh tools/gates.sh fw); no smoke. Every other board
    gate keeps its result through its narrow cache key (fingerprint without
    fw/ and other targets' scripts; gates.sh header).
  - Rebase-then-gate: rebase onto current main before the final gates; the
    merge is then a fast-forward of the tested tree and needs no re-run.
  - No re-run when, after a branch's gates passed, only docs or test-script
    expectations changed (no rtl/, fw/, tools or Makefile change); say so in
    the merge commit.
  - Gate cache: tools/gates.sh skips a gate whose input fingerprint (sha256
    over every file and setting it reads; gates.sh header) already PASSed in
    any worktree (sim/gates/cache.txt + /home/claude/gatecache.txt), so
    unchanged code is never re-proved. NOCACHE=1 forces a run.
  - Full suite (long forms, `sh tools/gates.sh full`; cached gates are
    skipped, `full force` re-runs all; FWSCOPE when only firmware changed):
    not a precondition for anything (user, 28 Nov). Vivado builds, tester
    packages and releases follow the merged branch's targeted gates; the full
    suite runs alongside the user's hardware test of that build, and about
    weekly in the background. Tag a fully green main `green-<date>`; a failure
    is bisected between green tags.
  Put this in every agent brief.
* Idle containers are reclaimed (1 Nov: two lost gate runs). A detached
  `setsid nohup` run dies unless something in the session stays active, so
  whoever owns a long run keeps a run_in_background waiter on it (re-armed
  until DONE). Never tell an agent to drop its waiters while its run is going.
  A waiter's 2 h limit is no reason to stop (user, 29 Nov: three reclaims,
  each ~2 h after an expired waiter was left down): the watchdog runs every
  105 min and replaces the waiter before it expires. Keeping each test under
  2 h is the user's other accepted option.
* Usage economy (user, 6 Dec: 78% of a weekly limit went in 38 h):
  - One agent at a time. Building agents run on Sonnet (Agent model
    "sonnet"); the chat archive agent on Haiku; Opus (the Architect) plans
    and reviews.
  - Keep each test run under 2 h where possible, so agents and the watchdog
    are not kept alive overnight; long waiters sleep in long steps.
  - The watchdog runs only while an agent or long run is going, and stops
    otherwise. The chat archive is weekly.
  - Start a fresh Architect conversation at each milestone, from
    docs/progress/ARCHITECT.md (the handoff), rather than carrying one long
    chat.
  Put this in every agent brief.
