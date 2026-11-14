# M10.2 + M10.3 — turbo and CPU clock headroom (investigation, 29 Oct 2026)

M10.1 (SAM rate pokes) was validated on this branch: sim/system `make rate`
(R0 and R1 vs XRoar, bus + frames identical) and sim/board `make rate`
(genlock/576p/output frames hold); see docs/progress/inv.md.

## Summary / recommendation

* **The CPU is not the limit.** mc6809i alone has **14 LUT levels** reg->reg
  (yosys abc9; ADDR is 10 levels from state, D->regs <= 5). The long path in
  the machine (Vivado run 2: 55 levels, 34.4 ns; yosys 79.75) is CPU -> SAM
  register-write *glitch cone* (`sam.b15`). It only matters for real SAM cycles,
  which stay at 1x.
* **CPU-only turbo up to 16x (E = 14.2 MHz) is possible at today's clk_sys
  (28.4375 MHz) without new clocks or constraints.** Give the CPU an extra
  `e_fall` every 2, 4, 8 or 16 clk_sys clks (16x/8x/4x/2x), with RAM/ROM/cart
  served by BRAM port A, and let I/O wait for the next real SAM cycle. The paths
  this needs are already constrained (and met) in the current build:
  CPU -> ADDR -> SAM translation -> BRAM address is single-cycle (7 ns slack,
  run 2). `ram_q`/`rom_q`/`cart_q` -> CPU is single-cycle (they are in
  `ce_excl`). CPU -> CPU paths stay multicycle-2, because the turbo strobes
  are still only in ce clks.
* **Realistic steps: 1.8 / 3.6 / 7.1 / 14.2 MHz (2/4/8/16x).** 28 MHz (32x)
  would need one bus cycle per clk_sys clk, which a synchronous BRAM can't do.
  It would need the CPU and BRAM port A on a 2x clock (56.875 MHz =
  MMCM1 VCO/20) with every CPU path in 17.6 ns plus a new multicycle scheme
  for the 1x SAM paths. Not recommended. The Vivado run (below) tells whether
  the CPU alone would allow it.
* 1x stays bit- and cycle-exact by construction: with turbo off the CPU strobe
  *is* the SAM's `e_fall` (one mux, select = a config bit that is constant
  during a run), and all gates run in that mode.
* Cost ~100-150 LUT, ~40 FF, no BRAM. Effort **~8-12 agent-hours** (RTL +
  sim + OSD option), plus one Vivado build.

## 1. How a CPU-only turbo works

Today (dragon_core.v:300-312, BOARD.md "Timing"): `ce` = every other clk_sys
clk. The SAM issues `cycle_start`/`e_fall` every 16 ticks (slow) and the CPU
latches only on `e_fall`. RAM is a dual-port BRAM: port A = CPU at
`{zcol, zrow}`, port B = VDG (dragon_core.v:319-333).

Turbo `T` (2/4/8/16):

1. **Strobe**: `cpu_ef = turbo_cyc ? tick_div(T) : sam_e_fall`, with the turbo
   strobes on ce clks only (every 16/T ticks).
2. **Memory cycles in turbo** (address decodes to RAM, BASIC ROM, cart ROM):
   done entirely by the glue. It uses the SAM's address translation
   combinationally (`z_new`, `is_ram`, `s_new` in sam6883.v:257-262). Today
   these are gated by `at_start`, so the SAM gets one extra output (a small
   SAM change). The write goes to BRAM port A on the strobe, the read comes
   from `ram_q`/`rom_q`/`cart_q` as now. The SAM's cycle is not involved.
3. **Everything else** (PIA, SAM registers `$FFC0-$FFDF`, cart P2/FDC, `$FFxx`):
   the CPU stalls (no strobe) until the next SAM `cycle_start`. That cycle is
   then a normal SAM cycle with the CPU's address, so peripherals see
   ordinary 1x accesses. While the CPU runs turbo cycles, the SAM is fed `$FFFF`
   read (as XRoar's iMMUnity does for its own cycles, immunity.c:244), so it
   keeps its rate state and refresh cadence.
4. **Video**: the VDG keeps reading port B on the SAM's schedule. The picture
   is correct, and CPU writes show up in it at once.
5. **Interrupts**: IRQ/FIRQ/NMI are sampled at every CPU strobe, as now.
   50 Hz FS IRQ, TIMER and the keyboard work. HALT (DragonDOS) is only
   honoured on SAM cycles (turbo is off while the FDC is busy anyway).
6. **Auto 1x** (as the Next drops turbo for tape): force 1x while the cassette
   motor is on (PIA1 CA2), the WD2797 is busy or its DRQ/INTRQ->NMI/HALT logic
   is armed (`cart_dos`), and for N frames after the last DAC/sound-bit write if
   the user wants sound. Re-entering 1x waits for the next `cycle_start`, so the
   SAM is never cut short.

Breaks in turbo (accepted, like Spectrum turbo): software timing loops (BASIC
SOUND/PLAY pitch, games without a vsync wait, the tape/disk ROM routines when
auto-1x is overridden). It helps BASIC, assemblers/compilers, OS-9 compute and
screen drawing. Games that sync to FS keep their speed.

## 2. What 1x exactness requires

* Turbo off => CPU strobe = `e_fall` exactly, SAM inputs = `a_bus`/`rnw_bus`
  exactly (one mux each, select constant). All sim/system and sim/board gates
  in that mode, plus the ce-check (turbo strobes are ce-only, so the multicycle
  set is unchanged).
* Switching turbo on/off only at a SAM `cycle_start`, so a SAM cycle is never
  shortened.
* There is no XRoar reference for turbo (bus traces diverge by design). Turbo
  gates are functional: a BASIC loop is ~T/(1+stall) times faster, TIMER is
  unchanged, the picture is identical to 1x after the same program, and
  CLOAD/DIR still work through auto-1x.

## 3. Clock headroom (M10.3)

| path | today | needed at 16x (2 clks/bus cycle) | 28 MHz (2x clock) |
|---|---|---|---|
| CPU reg -> reg | multicycle-2 (70.3 ns); yosys 14 levels | 70.3 ns (strobes on ce clks only) | 35.2 ns (strobes every other 56.9 MHz clk): OK |
| CPU -> ADDR -> SAM xlate -> BRAM addr | single-cycle, met (7 ns slack, run 2) | 35.2 ns (same) | 17.6 ns: **no** (~28 ns today) |
| BRAM `ram_q` -> rd mux -> CPU regs | single-cycle, met | 35.2 ns (same) | 17.6 ns: tight |
| CPU -> SAM `b15` glitch cone | multicycle-2, 34.4 ns / 55 levels (run 2) | only on real SAM cycles: unchanged | unchanged (would need its own multicycle) |

The 16x row needs nothing new. 28 MHz fails on the address path unless the
CPU's address output is pipelined, which changes the core's bus timing. A
retimed/pipelined 6809 isn't worth it for a turbo.

### Vivado measurement (prepared: `tools/vivado/fmax_cpu.tcl`)

It synthesises and implements `mc6809i.v` alone (`fmax_cpu`) and mc6809i +
sam6883 (`fmax_cone`) out of context for xc7a35tcsg324-2, with registers on
every input and output, at a tight clock (8 ns / 20 ns by default), default
directives. It writes `build/fmax/fmax_summary.txt`: WNS, the critical path,
fmax = 1/(period - WNS), LUT/FF, the 10 worst paths, and the worst path per
group (in->cpu, cpu->cpu, cpu->out, cpu->sam, sam->sam...). About 5 minutes.

How to run (Mac):
* Terminal: `cd <repo> && vivado -mode batch -source tools/vivado/fmax_cpu.tcl`
* GUI, no project open: Tools > Run Tcl Script... > `tools/vivado/fmax_cpu.tcl`,
  or in the Tcl console `source /abs/path/repo/tools/vivado/fmax_cpu.tcl`.
  Options are Tcl variables set in the console first, e.g.
  `set FMAX_TARGETS cpu`, `set FMAX_CPU_NS 6.0`, `set FMAX_OUT /abs/dir`, or
  the `gui(...)` lines at the top of the script.

Expectations (to be confirmed): cpu alone 70-100 MHz (14 levels); the cone
~30-35 ns (the run-2 path). If the cpu figure is >= 60 MHz *and* cpu->out
(ADDR) is <= ~12 ns, a 2x CPU clock becomes thinkable. Even then, the BRAM
address path in the full design (ADDR + SAM translation + routing to 16 RAMB36)
is the obstacle.

## 4. Cost and effort

| item | LUT | FF | notes |
|---|---|---|---|
| strobe divider + turbo/stall FSM | ~40 | ~20 | dragon_core |
| turbo memory decode (SAM comb outputs, write enable) | ~40-60 | ~10 | SAM: export `z_new`/`s_new`/`is_ram` ungated |
| auto-1x (motor, FDC busy, sound) + config bit | ~20 | ~10 | ks3_board config/OSD |

Effort: RTL 3-4 h; sim/system turbo functional tests + all gates in 1x 2-3 h;
sim/board (genlock, OSD menu option) 1-2 h; firmware menu entry 1 h; Vivado
build check 1 h. **Total ~8-12 agent-hours.**

## 5. As built (M10.2 and M10.2b, 7 Nov 2026)

Built on branch m10 as designed in sections 1-2, with posted I/O writes
(hotspot-jit.md). Where it is: `dragon_core.v` "CPU turbo", the second
address decoder in `sam6883.v` (`ta` -> `ts`/`tras0`/`tz`), the helper's
TURBO register and the menu's last row (docs/BOARD.md "CPU turbo"), the
gates in `tools/turbo/run.sh` (sim/system `make turbo`, `turbo-short` in
smoke, `turbo-d1`; sim/board `make turbo`, `turbo-d1`).

**Deviations from sections 1-2 and from hotspot-jit.md**

* **ROM cache.** Section 1 assumed the ROMs in BRAM. Since M5h the
  firmware builds read BASIC and the cartridge from SRAM (`xm_*`), up to 11
  clks per byte, far too slow for a 2-clk bus cycle. So turbo reads them
  from a 32 K x 9 BRAM cache (8 RAMB36) indexed by CPU address $8000 +
  A14..0, filled by every ROM/cartridge read of a SAM cycle that carries the
  CPU's access (1x included), cleared during a cold reset. A miss takes one
  SAM cycle. The Dragon 64's ROM 1 is not cached (its 64K mode runs BASIC
  from RAM anyway). Standalone builds read their BRAM ROMs directly.
* **The SAM's address input** never comes combinationally from the CPU in
  turbo: a slow access is registered first (`tq`, `tq_a`: +1 tick) so the
  CPU -> SAM paths gain one mux only and the cache's output never reaches the
  SAM cone (yosys: CPU -> RAM address 44.25 levels vs 43.75 on master).
* **Posted writes**: $FF00-$FFDF except the SAM's P/R/M/TY bits (they change
  the CPU's map: those writes wait for their SAM cycle). On the Dragon 64 a
  ROM read waits while a write is buffered (a PIA1 write may switch ROMs).
  One buffer: back-to-back I/O writes (BASIC's mode set before each PRINTed
  character writes 6 registers in a row) wait one SAM cycle each, which the
  hotspot-jit.md model (free posting) leaves out, so PRINT is below it.
* **Auto 1x**: tape motor, FDC busy (WD2797 status bit 0), RS-DOS HALT armed,
  warm reset. Not the DragonDOS latch's NMI enable: DragonDOS leaves it on, so
  turbo would never come back. No "sound" auto 1x (section 1 left it as an
  option): SOUND/PLAY pitch is wrong in turbo, as accepted.
* **XRoar's PIA IRQ delay** (the IRQ output rises 14 ticks after the edge even
  if a read clears the flag in between) can, when BASIC's BREAK poll reads
  $FF02 in that window, give an IRQ storm until the poll clears it again.
  Turbo polls 16 times as often, so it happens more often (seen during
  program entry); it is the reference model's behaviour, not a turbo fault.
* **M10.2b** accelerates only the $FFFF (dead/NVMA) reads; the dummy re-reads
  of real addresses stay memory cycles (the model counted both). It is the
  build option `D32_DEAD1=1` (default 0), not a menu step, because it
  changes the constraint set (docs/BOARD.md); 1x is the same machine.

**Measured** (sim/system, the RTL at 1x and in turbo, windows between the
POKE1535 markers; the 1x windows equal XRoar's exactly; model = hotspot-jit.md
section 3 with posted writes, M10.2b with $FFFF cycles at 1 clk):

| workload | 2x | 4x | 8x | 16x | model 16x (+posted) |
|---|---|---|---|---|---|
| for | 1.99 | 3.96 | 7.76 | 14.84 | 15.24 (-2.7 %) |
| arith | 2.00 | 4.00 | 7.95 | 15.69 | 15.82 |
| fp | 2.00 | 4.00 | 7.98 | 15.85 | 15.94 |
| print | 1.99 | 3.88 | 7.22 | **12.67** | 15.59 (-18.7 %; 12.95 without posting) |
| str | 2.00 | 3.99 | 7.91 | 15.52 | 15.79 |
| gfx | 2.00 | 4.00 | 7.96 | 15.74 | 15.93 |
| sort | 2.00 | 4.00 | 7.96 | 15.72 | 15.78 |
| CoCo (cocous) for / print | | | | 12.18 / 10.00 | (not profiled) |

Everything else is within 3 % of the model. PRINT is the one-buffer limit
above: the posted writes help little there (12.67 against 12.95 modelled
without them), because the mode-set routine's 6 back-to-back writes each
wait for the previous one's SAM cycle. A deeper buffer (4 entries, ~40 more
FFs) would recover most of it; it is left for later.

M10.2b (`DEAD1 = 1`; model: $FFFF cycles at 1 clk, dummy reads as memory):

| workload | 2x | 4x | 8x | 16x | model 16x |
|---|---|---|---|---|---|
| for | 2.59 | 4.99 | 9.35 | 16.12 | 17.28 (-6.7 %) |
| fp | 2.67 | 5.19 | 9.73 | 16.86 | 18.42 (-8.5 %) |
| print | 2.62 | 4.85 | 8.54 | 13.76 | 17.80 (-22.7 %, the buffer as above) |
| sort | 2.59 | 5.10 | 9.70 | 17.31 | 18.01 (-3.9 %) |

DEAD1 gains +6-10 % at 16x (for 14.84 -> 16.12, fp 15.85 -> 16.86, sort
15.72 -> 17.31, print 12.67 -> 13.76) and +20-33 % at 2x-8x; the
shortfall against its model at 16x is the I/O accesses (each costs a whole
SAM cycle plus the wait, a larger share once everything else is faster).

**M10.2c (14 Nov, branch m103)**: the posted-write buffer is 4 entries deep
(`pw_n`, `pw_r`, `pw_a`/`pw_d` in dragon_core; drained in order, one per
SAM cycle; the CPU waits only when all 4 are full; DEAD1: the SAM side's
`pq_*` copy moves to the next entry at the drain's e_fall).  16x, the same
windows (sim/system, --turbo 4):

| workload | before | after | model 16x |
|---|---|---|---|
| for | 14.84 | 14.84 | 15.24 |
| arith | 15.69 | 15.69 | 15.82 |
| fp | 15.85 | 15.85 | 15.94 |
| print | 12.67 | **13.96** | 15.59 |
| str | 15.52 | 15.52 | 15.79 |
| gfx | 15.74 | 15.74 | 15.93 |
| sort | 15.72 | 15.71 | 15.78 |

PRINT recovers 1.3 of the 2.9 missing; what is left are BASIC's other I/O
accesses in the PRINT path (reads that must wait for the buffer to drain,
each a whole SAM cycle).

Cost (yosys `synth_xilinx`, dragon_core alone): LUT 12 436 -> 12 579
(+143), FF 4 321 -> 4 406 (+85), RAMB36 16 -> 24 (+8, the ROM cache);
DEAD1: LUT 12 544, FF 4 442 (abc noise of +-50 LUT). Board: +3 FF (TURBO
register). Logic depth (yosys, `make depth`): CPU -> RAM address 44.25
levels (master 43.75), CPU -> `sam.b15` 80.75 (multicycle; 78.25).

## 6. M10.3 fast media (14 Nov 2026, branch m103)

A user option (menu row "Fast disk", saved as `fastdisk=`, helper TURBO bit
3, dragon_core `fast_media`), active only while the turbo setting is not 1x.
The WD2797 model keeps XRoar's rotation and byte timing; the option removes
only the rotational latency: when a read or write sector command starts its
first IDAM search (S_T21 -> ttni) on a track that has the wanted sector (TR =
cylinder, SR 1-18, formatted, double density), the rotation restarts with
the head 2 bytes before that sector's IDAM (track_start, the rotation
counter and the index event move together; precomputed one clk ahead in
`w_*`).  Everything after that (ID, data, DRQ per byte, lost data, CRCs) is
the normal model, so the sectors read and written are the same.  A miss
(wrong track, no such sector) searches as before and ends by index holes.
The FDC still runs at 1x time (turbo drops to 1x while it is busy).

XRoar has no equivalent, so the gate (sim/system `fastdisk`, scenario fdos
in tools/turbo/run.sh) is: at 1x the option changes nothing (bus trace,
screen and disk image = plain 1x); at 16x with it the screen and disk image
equal 1x's.  Measured on DIR + COPY of a 32-sector file + DIR (window between
POKE1535 markers): 1x 85.2 M ticks; 16x 1.00x (disk-bound); 16x with fast
media **3.14x**.
