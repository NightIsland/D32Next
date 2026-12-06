# romtxt progress (D32Next ROM page text; fw/menu.c)

## Resume after interruption
1. `rm -rf sim/*/build`
2. Check sim/gates/summary files and `git log -1`.
3. Restart remaining runs (commands below). Gates skip what already PASSed.

## Done
- menu.c: title in row-0 bar, notes rows 7-8, footer; menu_show status dropped.
- Scripts: romsel, romcoco, romnone, romhome2, bootcard4 updated.
## In progress
- docs (GUIDE, installer-1.2), rebase, gate run.
## Re-run
`FWSCOPE='helper roms' GATES='sim/board:roms' sh tools/gates.sh fw`
## Gates passed
none yet
## Pitfalls
- never git add the `roms` symlink; push branch romtxt only.
