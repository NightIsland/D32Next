# romtxt progress (D32Next ROM page text; fw/menu.c) - round 2

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/ summary files (fw.txt) and `git log -1`.
3. Restart remaining runs (commands below). Gates skip what already PASSed.

## Round 2 (user, 6 Dec): new ROM page, one machine's sockets
Rows 2.. : Machine (Enter: D32<->64 via machine64; CoCo fixed, cursor skips), BASIC (D32 rom=,
D64 d64rom1/2), DOS (CoCo: Color, Ext., DOS). Empty: "not set: needed to start / two files needed /
optional"; CoCo DOS "optional, needs Ext. BASIC" (26 cols; the 35-char text does not fit col 13..38).
Explanation rows 6 (7 CoCo) "You only need ROMs for this machine.", row 7 (Dragon) "ENTER on Machine: ...".
Kept from round 1: NMI-first labels, footer "ENTER: choose  DELETE: go back", tb.cpp 386c937, roms.script row 2.
Machine text/toggle now use machine64 (the setting), not HW_ROM (D64 fallback to D32 kept the page on D32).
## Done
- menu.c page + comment, GUIDE, scripts romsel (bus.0-6 now; Makefile same_bus), romcoco, romnone,
  romhome, romhome2, rom12a (Down x1 to DOS).
## In progress
- the official gate run (detached); hex rebuilt (+65 words).
## Re-run
`sh tools/gates.sh fw` (cheap), then the long run:
setsid nohup sh -c "FWSCOPE='helper roms bootcard snap xadc' GATES='sim/board:roms sim/board:bootcard sim/board:snap sim/board:xadc' sh tools/gates.sh fw > sim/gates/romtxt_fw.log 2>&1; echo DONE >> sim/gates/romtxt_fw.log" &
## Gates passed
helper PASS; cheap direct make: romnone romhome rom12a romcoco romsel PASS (not gate-recorded). Official run below in progress (log sim/gates/romtxt_fw.log).
## Pitfalls
- never git add the `roms` symlink; push branch romtxt only; snap gate had a timing-only FAIL in round 1.
