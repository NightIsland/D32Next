# romtxt progress (D32Next ROM page text; fw/menu.c)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/summary files and `git log -1`.
3. Restart remaining runs (commands below). Gates skip what already PASSed.

## Brief change (user, via coordinator)
Footer "ENTER: choose  BREAK: go back"; no "needed" tags: empty BASIC rows "-" + hint
row 7 while no BASIC ROM; else empty rows "optional" (dim). Hint shortened to 34
chars: "Pick Dragon 32 or 64: your machine" (the asked text is 48 > 38 cols).
Gate log dir sim/gates did not exist at first try: mkdir -p sim/gates.
## Done
- menu.c: title in row-0 bar, hint/optional, footer; menu_show status dropped; GUIDE updated.
- Scripts: romsel, romcoco, romnone, romhome2, bootcard4 updated.
## In progress
- docs (GUIDE, installer-1.2), rebase, gate run.
## Re-run
`FWSCOPE='helper roms' GATES='sim/board:roms' sh tools/gates.sh fw`
## Gates passed
helper PASS (stack 1360 of 3696 earlier run); roms: see below
## Pitfalls
- never git add the `roms` symlink; push branch romtxt only.
