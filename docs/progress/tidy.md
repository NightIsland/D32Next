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

- B: stack area 3276 -> 4104 B (1032 over the guard): -fno-jump-tables
  -fno-caller-saves -mstrict-align, settings keys in one table (media_init +
  media_save), menu title/reload/value column merged, media_new_tape merged,
  flush log merged, enter() path builder shared
- A draft: romcoco target + romcoco.script (old fw: page/chooser OK; bus.0 =
  XRoar; bus.1 differs only in the CRA/CRB IRQ flags at lines 17/24 ->
  normalised in the Makefile)

- A: `make romcoco` PASS (stack high-water 880 of 4104 B; bus.0-3 = XRoar
  for 1956354 cycles; cfg rom=bas13.rom ext=MYEXT.ROM dos=disk11.rom)

## In progress
- (nothing) - DONE 15 Nov: gated on c804a8f, rebased on 00c97fe (docs only:
  all 9 targeted + 17 smoke gates cached PASS), 0 FAIL;
  merge is a fast-forward

## Next
- merge (fast-forward)

## Re-run commands
- `make -C fw` (size line; `grep __stack_size fw/build/fw.map`)
- `cd sim/board && make romcoco`
- rebased on master c804a8f (docs only). Targeted (~5.5 h, detached; log
  sim/gates/tidy-gates.log): `GATES='sim/board:roms sim/board:all-short
  sim/board:os9-short sim/board:dbg sim/board:cocoall sim/board:mmu-short
  sim/board:ce-mutant sim/board:rec sim/board:turbo' LANES=1 setsid nohup sh
  tools/gates.sh > sim/gates/tidy-gates.log 2>&1 &` (rec: New tape path;
  turbo: settings save)
- then `LANES=1 setsid nohup sh tools/gates.sh smoke > sim/gates/tidy-smoke.log 2>&1 &`

## Gates passed (rebased on master c804a8f; sim/gates/gates.txt)
- targeted LANES=1: board roms 3740s, all-short 399s, os9-short 1466s, dbg
  929s, cocoall 2033s, mmu-short 3169s, ce-mutant 26s, rec 1772s, turbo
  1571s: 0 FAIL. Stack high-water <= 880 B (helper test: 1280, as master)
- smoke LANES=1: 0 FAIL (4442 s; 4 cached)

## Pitfalls
- -mtune=size emits misaligned loads/stores: picorv32 traps (keep -mstrict-align)
- one long sim at a time (other worktrees share the container)
