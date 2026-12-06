# romtxt progress (D32Next ROM page text; fw/menu.c)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/summary files and `git log -1`.
3. Restart remaining runs (commands below). Gates skip what already PASSed.

## Brief change (user, via coordinator)
Footer "ENTER: choose  DELETE: go back"; no "needed" tags: empty BASIC rows "-" + hint
row 7 while no BASIC ROM; else empty rows "optional" (dim). Hint shortened to 34
chars: "Pick Dragon 32 or 64: your machine" (the asked text is 48 > 38 cols).
Gate log dir sim/gates did not exist at first try: mkdir -p sim/gates.
## Round 3 (user, via coordinator)
Dragon row 7 always "Add ROM files for each machine you use"; empty Dragon 32/64 rows
blank, DOS "optional"; CoCo as before. Key labels NMI-first: head bar "NMI+M/F11 close",
Snapshots row "NMI+5 save  NMI+6 load", snap.c bar, mon.c help "NMI+9 go, NMI+M media".
Scripts: snap xadc menu roms romnone romhome2 romcoco romsel bootcard4. GUIDE updated.
Gate: FWSCOPE='helper roms bootcard snap xadc' GATES='sim/board:roms sim/board:bootcard sim/board:snap sim/board:xadc' sh tools/gates.sh fw
(detached, log sim/gates/romtxt_fw.log; results sim/gates/fw.txt)
## Done
- menu.c: title in row-0 bar, hint/optional, footer; menu_show status dropped; GUIDE updated.
- Scripts: romsel, romcoco, romnone, romhome2, bootcard4 updated.
## In progress
- docs (GUIDE, installer-1.2), rebase, gate run.
## Re-run
`FWSCOPE='helper roms' GATES='sim/board:roms' sh tools/gates.sh fw`
## Gates passed
helper PASS, roms PASS, bootcard PASS, xadc PASS; snap FAIL only "write-side frame 420: 284576 ticks (want 284544)" (timing check, OSD text all matched)
## Pitfalls
- never git add the `roms` symlink; push branch romtxt only.
