# room: New disk / New tape form moved into the overlay (firmware only)

## Resume after interruption
1. `cd /home/claude/room && rm -rf sim/*/build`; `roms` is a symlink, never git add it.
2. Check sim/gates/fw.txt, `git log --oneline -5`, this note.
3. Restart the run under "Commands" if it died without DONE (PASS lines are skipped); keep a waiter on it.

## Done
- fw/newmedia.c (new overlay entry mon_hdr.newmedia, kind 1 disk / 2 tape; returns row to select or -1);
  own cell writes + A->key_ev, no mon.c bss use (monitor media menu can open it); form values in .noinit.
- menu.c: form state, new_draw, nf blocks removed; Enter rows call the overlay ("Needs d32mon.bin").
- media.c media_new removed; mon_api gets `other`, `cfg_err` at its end.
- Sizes: resident 37,884 -> 36,232 B; __stack_size 3,076 -> 4,728 (guard 3,072, target 4,416);
  overlay 48,792 -> 50,512 B (of 57,344).

## In progress / Next
- sim/board Makefile: fmt, fmt-short, rec cards now get `--mon fw/d32mon.bin` (the form needs the overlay); first run FAILed without it (target is fmt-short, not fmts).
- done; origin/main unchanged (a773898).

## Commands
- `setsid nohup sh -c "FWSCOPE='helper fmt fmt-short rec' GATES='sim/board:fmt sim/board:fmt-short sim/board:rec' sh tools/gates.sh fw > sim/gates/room_fw.log 2>&1; echo DONE >> sim/gates/room_fw.log" &`

## Gates passed
- sim/board helper (247 s), fmt-short (1464 s), rec (2210 s); long fmt NOT run (killed after 2 h CPU, no result)

## Pitfalls
- A make run in a run_in_background task dies at 30 min: setsid nohup + waiter.
