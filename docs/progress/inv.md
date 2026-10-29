# inv agent progress (investigations thread) — branch inv

Worktree /home/claude/inv (from master 022e749). Don't touch /home/claude/d32next
or /home/claude/m6. roms/ -> /home/claude/d32next/roms (not committed).
Gates need `D32_REF=/home/claude/ref`. No RTL changes in this thread.

## Done (29 Oct)
1. **M10.1 SAM rate pokes (tests only)**: all identical to XRoar.
   - sim/system `make rate` (RATES='r0 r1'):
     r0: `POKE65495,0:T=TIMER:FORI=1TO99:NEXT:?TIMER-T:POKE65494,0:?TIMER-T`
     (keys 2+2 frames), 420 frames. Bus IDENTICAL (7.52M cycles), frames
     IDENTICAL. XRoar cycle lengths 8:74997 15:20438 17:13671 25:6767. Prints 5, 6.
     r1: `POKE65497,0:T=TIMER:FORI=1TO99:NEXT:POKE65496,0:?TIMER-T`, 400
     frames. Bus IDENTICAL (7.19M), frames IDENTICAL outside the masked
     R1 lines (1 fast interval, 918k bytes masked; the lazy-fetch divergence of
     ISSUES SAM #2). The picture comes back. 8:114544.
   - sim/board `make rate` (not in `all`, ~45 min): the same POKEs typed over PS/2
     (`~~` wait between the lines: PS/2 typing doesn't wait for BASIC), 640
     frames: lock acquired once, lost 0, 639 output frames checked, ce-check
     clean, RESULT PASS; both lines execute.
   - Gate rerun for the shared Makefile: sim/system `make cmp` PASS.
2. docs/investigations/mmu-2mb.md (M9.2)
3. docs/investigations/hd6309.md (M9.3)
4. docs/investigations/speed.md (M10.2/M10.3) + tools/vivado/fmax_cpu.tcl
   (not run here: no Vivado; the user runs it on the Mac)
5. docs/investigations/bram.md

## Key numbers
- yosys mc6809i alone: 2652 LUT, 229 FF; depth 14 levels reg->reg.
- fw: text 29684, data 44, bss 16072 of 48 KiB.

## How to test
- sim/system: `D32_REF=/home/claude/ref make rate` (~10 min)
- sim/board: `make rate` (~45 min; detached: setsid nohup)
- Vivado (Mac): `vivado -mode batch -source tools/vivado/fmax_cpu.tcl`, or GUI
  Tcl console `source /abs/repo/tools/vivado/fmax_cpu.tcl` -> build/fmax/fmax_summary.txt

## Pitfalls
- sim/board runs ~13 frames/min while another agent's sims share the 2 cores.
