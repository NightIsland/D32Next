# D32Next working rules

* Every agent thread runs with the interruption guards in
  docs/ARCHITECTURE.md, "Interruption guards". Put that numbered block in every
  agent brief, add the agent to the watchdog, and back up when it starts.
* ROMs and disk images are never committed or shipped publicly. GPLv3-compatible
  code only. Minimalist style: no single-use helper functions.
* After a container restart: `rm -rf sim/*/build`, then resume from
  docs/progress/*.md.
