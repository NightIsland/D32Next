# tidy: CoCo ROM page test + firmware headroom (user decision 15 Nov)

## Resume after interruption
1. `rm -rf sim/*/build` (stale verilator objects after a restart).
2. Check the summary files (sim/gates/gates.txt, sim/gates/smoke.txt) and
   `git log --oneline -5`; read "In progress" below.
3. Restart only the runs not yet PASS (gates.sh skips PASS lines itself).

## Task
A. sim/board `romcoco`: the CoCo ROM page (Color BASIC / Ext. BASIC / DOS ROM),
   a renamed CoCo ROM copy (made in the card image, never committed), bus =
   XRoar cocous, `default` restores, d32next.cfg keys persist; in `roms`.
B. >= ~1 KiB helper BRAM headroom (40 KiB, 3 KiB stack guard kept).

## Done
- baseline (d75ea90): fw.elf text 33066 data 161 bss 4452; stack area 3276 B
  (0xccc) -> 204 B over the 3 KiB guard

## In progress
- B: size savings in fw/

## Next
- A: romcoco target + script; BOARD.md, ROADMAP; gates; rebase; smoke

## Re-run commands
- `make -C fw` (size line; `grep __stack_size fw/build/fw.map`)
- `cd sim/board && make romcoco`
- `GATES='sim/board:roms sim/board:all-short sim/board:os9-short sim/board:dbg sim/board:cocoall sim/board:mmu-short' LANES=1 sh tools/gates.sh`
- `LANES=1 sh tools/gates.sh smoke`

## Gates passed
- (none yet)

## Pitfalls
- one long sim at a time (other worktrees share the container)
