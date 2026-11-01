# D32Next working rules

* Every agent thread runs with the interruption guards in
  docs/ARCHITECTURE.md, "Interruption guards". Put that numbered block in every
  agent brief, add the agent to the watchdog, and back up when it starts.
* ROMs and disk images are never committed or shipped publicly. GPLv3-compatible
  code only. Minimalist style: no single-use helper functions.
* After a container restart: `rm -rf sim/*/build`, then resume from
  docs/progress/*.md.
* Testing (user, 1 Nov): during a task, an agent runs only the gates its change
  can affect (e.g. an FDC change: dos, fmt, media, os9, board roms, lint, synth;
  not tape/rec/cue/rate). The full gate suite runs once, on the merged result,
  before master moves. Put this in every agent brief.
