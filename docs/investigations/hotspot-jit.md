# M12 — hotspot/JIT CPU and ROM flag markup (investigation, 6 Nov 2026)

Question: how can the core run Dragon/CoCo software meaningfully faster than
1×, in a way worth building? Is plain CPU-clock turbo (M10.2) the right answer,
or is something smarter better? The user's two ideas (31 Oct) were a
hotspot/JIT-style CPU, and ROM markup of instructions whose flag results are
never used. No RTL was changed. The tools and raw results are in `tools/m12/`
(section 6).

## Summary / recommendation

* **Build M10.2 as designed, with two cheap additions, and drop the JIT idea.**
  On every compute-bound workload measured (BASIC loops, FP, strings, PRINT,
  graphics, sort), plain CPU turbo gives **15.7-15.9× at 16×** (12.95× for
  PRINT). That is almost the full ratio, because only 0.1-1 % of cycles are
  I/O. Nothing "smart" comes close for the money. Each step of
  2/4/8/16× works as its own option.
* **The two additions to M10.2:**
  1. **Posted I/O writes** (a one-entry write buffer, ~30 LUT). PRINT goes from
     12.95× to 15.57×, because Dragon BASIC rewrites the SAM/VDG mode on every
     character it prints.
  2. **Dead cycles at 1 clk** (the CPU strobe comes 1 clk after a dead/VMA cycle
     instead of 2, ~30 LUT). This gives **+15-22 %** at 16× (fp 15.9× → 18.9×).
     It needs the CPU's internal paths constrained to a single clk_sys cycle
     (35.2 ns; mc6809i alone runs at 117 MHz). Do it as M10.2b, after M10.2
     works, because it changes the multicycle constraint set.
* **The 6309 timing mode (c)** measures **1.13-1.23×** on BASIC (XRoar HD6309,
  native mode from reset). It is about the same as (b) at 16×, but needs CPU
  state changes. Take it for free with M9.3 as a "6309 timings" turbo option
  that keeps the 6809 stack frames. True native mode breaks 6809 OS-9 and
  anything else that relies on the 12-byte interrupt frame.
* **Flag liveness is real but buys nothing in the FPGA.** On BASIC workloads
  49-87 % of flag-writing instructions have all their flag results
  overwritten unread (V ~98 % dead, N ~96 %, Z ~85 %, C 17-80 %). Statically,
  56.5 % (a conservative lower bound) of the flag writers in the BASIC +
  DragonDOS ROM code are dead. But removing *all* ALU flag logic from mc6809i
  saves 99 LUT (3.7 % of the CPU) and **0 logic levels** (13 → 13). The CPU is
  not on the machine's critical path anyway. The markup only pays in a
  software translator (lazy flags), and that is the option we reject (g).
* **"Hardware JIT" options (d) and (e)** would give 2.1-4.3× *over* 16× turbo:
  a pipelined 6809 with single-cycle BRAM, or a decoded-instruction cache.
  Each needs a new CPU core (+3-4k LUT next to mc6809i, which must stay for
  1×), a 2× clock or a pipelined address path, and 150-300 agent-hours of
  design and verification. The decoded-instruction cache also fights
  BASIC's self-modifying CHRGET in RAM. **Not worth building:** 16× BASIC
  already runs at ~14 MHz-equivalent.
* **ROM routine acceleration (f)** is the only "smart" option with real
  leverage, and only for FP-heavy BASIC: a bit-exact FP multiply/divide/add
  engine triggered by PC gives fp ×3.1 (mul/div only) to ×6.8 (all FP),
  arith ×1.4-2.2, other BASIC 1.0-1.9×, on top of turbo. It costs ~600-1000
  LUT and 40-80 h per ROM family, plus exactness proof. **Park it**, as a
  possible later "BASIC accelerator". A cheaper first step is a turbo-only ROM
  overlay that patches the shift-add multiply to use MUL (fp ×1.9, no LUT).
* **Disk and OS-9 are not CPU-bound.** DragonDOS DIR/LOAD/SAVE spend
  93-95 % of their time in FDC polling and delay loops: turbo gives ≤1.07×.
  OS-9 DIR: 95 % (≤1.05×). OS-9 boot: 68 % (≤1.4×). The user-visible win there
  is **fast media**: an FDC with no rotational latency while turbo is on
  (worth a separate M10 item, ~100-200 LUT). A faster CPU doesn't help.
* **Software JIT on the Pi (g): no.** Dragon software drives the hardware
  directly. At JIT speed (×50) BASIC alone would need 140-450k I/O round
  trips/s against the SPI's ~20-100k/s, so the Pi would have to emulate the
  whole machine. That is XRoar on a Pi, not the core.
* **M10.2: keep it, slightly redesigned** (posted I/O writes in the first cut;
  dead@1clk as M10.2b; 6309 timings via M9.3). M12 itself closes as
  "investigated; no JIT/flag work". (f) and fast media become candidates.

## 1. Profiles: where the cycles go

Method: XRoar reference (patches 0001-0008) with `XREF_DBG_TICKS` logging
every instruction boundary and the bus trace giving every cycle.
`m12.py prof` gives each cycle between two boundaries to the instruction at the
first. An interrupt entry folded into a span is split off at its vector fetch.
Cycle classes:
**fetch** = opcode/operand bytes at PC..PC+len-1; **dead** = `$FFFF` NVMA;
**dummy** = re-reads of the next byte(s) (inherent/branch "don't care" reads);
**read/write** = data. The window is between two `POKE1535` marker writes
(BASIC) or from the ENTER key to the input loop (DOS), or set by key events
(OS-9).

Workloads (Dragon 32 PAL; OS-9 on a Dragon 64, OS9-1.DSK V1.2):

* boot: reset to the first input wait (the RAM size/clear loop dominates).
* for: `FORI=1TO1000:NEXT`.
* arith: `FORI=1TO200:A=A+I*2-I/3:NEXT`.
* fp: `FORI=1TO30:A=SIN(I)*SQR(I)+LOG(I):NEXT`.
* print: `FORI=1TO40:PRINT"HELLO WORLD";I:NEXT` (scrolling).
* str: 100 × `A$=A$+"X":B$=MID$(A$,I,1)+LEFT$(A$,5)`.
* gfx: `PMODE4,1:PCLS`, 32 LINEs, then a CIRCLE.
* sort: bubble sort of 30 random numbers (435 compares).
* DragonDOS 1.0: DIR, LOAD of an 8K binary, SAVE of 8K.
* OS-9: boot (BOOT to the date prompt) and DIR.

| workload | 1x s | CPI | fetch % | read % | write % | dead % | dummy % | dead+dummy % | I/O acc. | wait % |
|---|---|---|---|---|---|---|---|---|---|---|
| boot | 1.29 | 4.39 | 42.9 | 8.5 | 5.8 | 26.0 | 16.8 | 42.8 | 1052 | 0.0 |
| for | 1.11 | 4.43 | 45.1 | 14.2 | 9.5 | 24.7 | 6.5 | 31.2 | 3153 | 0.0 |
| arith | 2.41 | 4.37 | 45.5 | 12.8 | 9.3 | 28.0 | 4.3 | 32.3 | 1483 | 0.0 |
| fp | 3.61 | 4.08 | 46.0 | 12.7 | 9.5 | 27.0 | 4.7 | 31.7 | 585 | 0.0 |
| print | 0.87 | 4.37 | 47.3 | 11.3 | 9.2 | 25.5 | 6.6 | 32.1 | 7943 | 0.0 |
| str | 1.51 | 4.41 | 45.6 | 13.2 | 9.0 | 25.6 | 6.5 | 32.1 | 1093 | 0.0 |
| gfx | 2.46 | 4.98 | 38.6 | 16.7 | 9.0 | 26.6 | 9.0 | 35.6 | 490 | 0.0 |
| sort | 6.35 | 4.33 | 46.7 | 13.4 | 8.8 | 25.1 | 5.8 | 30.9 | 4796 | 0.0 |
| dosdir | 0.81 | 5.04 | 36.0 | 3.6 | 0.5 | 51.4 | 8.5 | 59.9 | 21772 | 92.7 |
| dosload | 1.70 | 4.68 | 40.6 | 5.4 | 1.0 | 45.4 | 7.6 | 53.0 | 72086 | 94.6 |
| dossave | 4.30 | 4.46 | 43.4 | 6.0 | 0.7 | 42.8 | 7.1 | 49.9 | 200591 | 93.1 |
| os9boot | 18.80 | 4.13 | 48.6 | 5.8 | 2.9 | 34.1 | 8.6 | 42.7 | 548072 | 68.4 |
| os9dir | 4.44 | 4.18 | 50.4 | 5.3 | 2.3 | 36.4 | 5.5 | 41.9 | 159763 | 95.0 |

"wait" = cycles in loops whose wall time no CPU speed changes: the BASIC input
wait loop `$BBC8`, DragonDOS's sector/DRQ poll and delay loops
`$C2A7-$C3FF`, the disk code at `$C000-$DFFF` (DOS ROM during BOOT, OS-9's
disk driver in RAM after it), and SYNC/CWAI.

Findings:

* **BASIC is pure compute.** CPI 4.1-5.0. Instruction fetch is 39-47 % of
  all cycles, data reads+writes 22-26 %, and **dead+dummy cycles 31-36 %**.
  I/O is 0.02-1 % of cycles. Most of it is the per-statement BREAK-key poll
  (`$FF00`), plus in PRINT the SAM/VDG mode rewrite per character
  (`$A93A`: 7572 accesses for 40 lines). Nothing waits on VSYNC or the
  keyboard while a program runs. The keyboard/IRQ code (`$BB00-$BBFF`:
  50 Hz IRQ handler, BREAK check) is 1-8 % of the time, and turbo speeds it up.
* **Dragon 32 BASIC hot routines** (exclusive cycles, grouped by ROM
  address; `m12.py dis` listings):

  | group (addresses) | for | arith | fp | print | str | gfx | sort |
  |---|---|---|---|---|---|---|---|
  | interpreter: statement dispatch, EVAL, PTRGET, FOR stack (`$8000-$90FF`) | 32 | 30 | 3 | 14 | 60 | 3 | 54 |
  | FP add/sub + align/normalise (`$9116-$9272`) | 28 | 19 | 15 | 13 | 15 | 5 | 17 |
  | FP multiply, shift-add (`$9273-$92D9`; byte loop `$92AD`) | - | 5 | **63** | - | - | - | 3 |
  | FP divide (`$933A-$93BE`) | - | **25** | 9 | - | - | - | - |
  | FP pack/unpack/copy/compare (`$92DA-$9339`, `$93BF-$9472`) | 23 | 9 | 6 | 7 | 5 | 2 | 8 |
  | other FP: INT, ASCII↔FP, polynomials (`$9473-$9CFF`) | 2 | 4 | 2 | 19 | 4 | 1 | 2 |
  | CHRGET in RAM (`$009F-$00B5`, self-modifying) | 4 | 4 | 1 | 1 | 7 | 1 | 7 |
  | keyboard/IRQ (`$BB00-$BBFF`) | 8 | 4 | 1 | 2 | 8 | 1 | 8 |
  | screen scroll/clear (`$BC00-$BDFF`) + mode set (`$A93A`) | 1 | - | - | **39** | - | - | - |
  | graphics LINE/PSET/CIRCLE (`$A600-$A8FF`) | - | - | - | - | - | **83** | - |

  All FP routines together: for 54 %, arith 62 %, fp 95 %, print 39 %,
  str 24 %, gfx 9 %, sort 29 %. One FP multiply costs **~2300 cycles**
  (fp: 870 multiplies, 63 % of 3.2M cycles). The ROM never uses the 6809's MUL.
* **Instruction mix:** loads/stores, ROR/ROL chains (multi-byte shifts),
  JSR/RTS and branches dominate. Top in fp: ROR 22 % of cycles (CPI 6.1),
  LDA 14 %, STA 12 %, ADCA 6 %. Top in sort: JSR 9 %, LDA 9 %, RTS 8 %. Branches
  cost 3 cycles each (1 dead), JSR 7.6-8, RTS 5 (2 dead), LEAX 5 (60 % dead).
  TFR 6 (67 % dead).
* **Disk and OS-9 are wait-bound.** DragonDOS spends 93-95 % of a DIR, LOAD
  or SAVE in the DRQ/status poll loops (`$C2D3`, `$C2FB`, `$C33E`: they poll
  `$FF23`/`$FF40`) and a delay loop (`$C2A7`, 80 % dead cycles). OS-9 DIR
  spends 81 % in its disk driver (`$D37F`, `$D562` poll, `$D49A` delay) and
  10 % in SYNC (idle). OS-9 boot spends 68 % waiting. The rest is kernel
  module search, CRC checks and DOS BOOT code (`$F45A`, `$FD87`...).
* No cartridge or machine-code game image was available. Games normally
  lock to FS (a VSYNC wait loop), so turbo either does nothing or breaks
  games that use timed loops. Unmeasured.

## 2. Flag liveness

**Dynamic** (`m12.py prof`, exact along the executed path). Each flag write
(H N Z V C) is "dead" if the same flag is written again before any
instruction reads it. Reads are branches, ADC/SBC/ROL/ROR/DAA, PSHS/TFR/EXG
of CC, SWI, CWAI. Interrupt entries open a separate context, which RTI
closes.

| workload | flag writers % of inst. | all results dead % | C dead % | V dead % | Z dead % | N dead % | H dead % |
|---|---|---|---|---|---|---|---|
| boot | 74.4 | 82.4 | 99.2 | 100.0 | 82.6 | 99.9 | - |
| for | 63.8 | 68.4 | 41.3 | 98.0 | 83.0 | 95.2 | 100.0 |
| arith | 62.3 | 52.5 | 28.8 | 96.9 | 86.6 | 93.8 | 55.0 |
| fp | 76.7 | 49.0 | 16.5 | 98.6 | 90.6 | 97.9 | 95.3 |
| print | 68.1 | 61.2 | 28.6 | 97.5 | 86.9 | 97.2 | 100.0 |
| str | 58.4 | 60.3 | 53.7 | 99.0 | 80.0 | 96.4 | 100.0 |
| gfx | 66.9 | 86.5 | 80.1 | 99.6 | 93.0 | 98.9 | 96.9 |
| sort | 58.6 | 59.3 | 53.3 | 98.3 | 81.0 | 96.1 | 100.0 |
| dosdir | 59.7 | 35.2 | 92.6 | 99.4 | 60.7 | 33.2 | 99.1 |
| dosload | 56.0 | 33.3 | 97.9 | 99.9 | 63.0 | 40.5 | 36.5 |
| dossave | 53.7 | 24.2 | 96.5 | 99.9 | 60.0 | 32.8 | 56.9 |
| os9boot | 60.1 | 52.1 | 78.7 | 99.9 | 64.4 | 87.6 | 43.2 |
| os9dir | 57.8 | 40.6 | 62.3 | 99.9 | 58.8 | 75.4 | 43.6 |

C is mostly live in FP code, because the shift/add chains carry through C.
N is often live in the DOS poll loops (LDA status / BMI).

**Static** (`m12.py static`: recursive descent from the reset vectors and
from every PC seen in the traces above, then backward liveness). It is
conservative: JSR/BSR, RTS, RTI, PULS PC and indirect jumps count as
reading all flags, because the ROM returns status in C. Over d32.rom +
ddos10.rom it reaches 6477 instructions (13.7 KB of the 24 KB). Of the
3789 flag writers, **2140 (56.5 %) have every flag result dead**. Per flag:
C 34 %, V 76 %, Z 67 %, N 75 %, H 34 % dead. The real figure is higher, because
of the call/return assumption.

Pitfalls for any markup: the hottest BASIC routine is **CHRGET at `$009F`, a
RAM copy of ROM code that modifies its own operand** on every call (3.7-7.4 %
of BASIC time). The Dragon 64 runs BASIC from a RAM copy in 64K mode. Markup
by ROM address therefore misses or mislabels code.

**What it buys in the FPGA: nothing worth having.** In mc6809i every flag
is computed combinationally next to the ALU result and latched in the same
`e_fall` as the result. Knowing that a flag is dead doesn't save a cycle.
To bound the area/timing effect, both ALU functions were changed to pass CC
through unchanged, i.e. *no* ALU flag logic at all (`tools/m12/out/yosys`;
`yosys synth -flatten; abc -lut 6; ltp -noff`, mc6809i alone):

| | LUT6 | logic levels (reg→reg) |
|---|---|---|
| mc6809i as is | 2679 | 13 |
| ALU flags removed entirely | 2580 (−99, −3.7 %) | 13 |

A markup can't even take that 99 LUT, because the same instruction's flags
are live elsewhere (and always at 1×). The depth is set by the
ALU8Op → register path, not by CC. In the machine the CPU is not critical
(117 MHz alone; the SAM cone sets timing). Flag liveness only pays in
**software translation** (lazy flag evaluation: 50-87 % fewer flag
computations, typically worth 20-30 % in a JIT), i.e. only for (g).

## 3. Options

Speed-ups are from the profiles with a clk_sys model (28.4375 MHz; 1× =
32 clk per CPU cycle; at T× a memory or dead cycle takes 32/T clk). An I/O
access in turbo waits for the next SAM cycle (16 clk on average) and then
takes it (32 clk). Wait loops keep their 1× wall time. "(c)" is
**measured**: XRoar HD6309 with MD.NM set at reset
(`tools/m12/6309-native-reset.patch`), the same BASIC windows, at 1×.

| workload | (a) 2x | 4x | 8x | 16x | 16x + posted I/O writes | (b) 16x + dead @1 clk | (b) 16x + dead @0 | (c) 6309 native at 1x | (e) decoded-inst cache | (d) 1 clk/mem, no dead |
|---|---|---|---|---|---|---|---|---|---|---|
| boot | 2.00 | 3.98 | 7.92 | 15.67 | 15.97 | 19.81 | 26.94 | - | 77.15 | 51.94 |
| for | 1.99 | 3.94 | 7.73 | 14.90 | 15.23 | 17.43 | 20.99 | 1.13 | 52.04 | 38.12 |
| arith | 2.00 | 3.99 | 7.94 | 15.75 | 15.81 | 18.72 | 23.07 | 1.17 | 66.04 | 45.04 |
| fp | 2.00 | 4.00 | 7.98 | 15.93 | 15.94 | 18.91 | 23.27 | 1.23 | 67.07 | 46.23 |
| print | 1.96 | 3.81 | 7.19 | 12.95 | 15.57 | 14.89 | 17.50 | 1.14 | 34.96 | 27.59 |
| str | 2.00 | 3.98 | 7.93 | 15.70 | 15.78 | 18.63 | 22.92 | 1.14 | 65.47 | 44.56 |
| gfx | 2.00 | 4.00 | 7.98 | 15.91 | 15.93 | 19.34 | 24.65 | 1.15 | 68.11 | 48.88 |
| sort | 2.00 | 3.98 | 7.93 | 15.69 | 15.78 | 18.50 | 22.54 | 1.14 | 64.76 | 43.81 |
| dosdir | 1.04 | 1.06 | 1.07 | 1.07 | 1.07 | 1.07 | 1.07 | - | 1.08 | 1.08 |
| dosload | 1.03 | 1.04 | 1.05 | 1.05 | 1.05 | 1.05 | 1.05 | - | 1.05 | 1.05 |
| dossave | 1.04 | 1.05 | 1.06 | 1.07 | 1.07 | 1.07 | 1.07 | - | 1.07 | 1.07 |
| os9boot | 1.18 | 1.29 | 1.36 | 1.40 | 1.40 | 1.41 | 1.41 | - | 1.43 | 1.43 |
| os9dir | 1.03 | 1.04 | 1.05 | 1.05 | 1.05 | 1.05 | 1.05 | - | 1.05 | 1.05 |

(The DOS and OS-9 rows assume the disk loops keep 1× time. That is what
auto-1x does, and what the emulated FDC's rotation timing enforces anyway.)

### (a) Plain M10.2 CPU-clock turbo (speed.md)

* Speed-up: BASIC **2.0 / 4.0 / 7.9 / 15.7-15.9×** at 2/4/8/16× (PRINT
  12.95× at 16×, for 14.9× from the BREAK poll); DOS ≤1.07×, OS-9 1.05-1.4×.
* Cost: ~150 LUT, 0 BRAM, 8-12 agent-hours (speed.md).
* Compatibility: 1× is exact by construction (strobe mux, constant select,
  all gates at 1×). Turbo breaks timing loops: SOUND/PLAY pitch, cycle-timed
  games and loaders, and DOS motor/settle delays if they run in turbo.
  Auto-1x covers tape and FDC.
* **Addition: posted I/O writes** (one-entry buffer; the CPU continues while
  the write waits for its SAM cycle; any further I/O access waits until it is
  done, so ordering holds). PRINT 12.95× → 15.57×, others +0-2 %. ~30 LUT,
  ~2 h. Risk: a write to the SAM rate/map bits takes effect up to one SAM cycle
  later than the CPU "thinks". Harmless in turbo; at 1× the buffer is off.
* **Note: DOS delay loops.** DragonDOS's own delay loop (`$C2A7` area, 80 %
  dead cycles) assumes 0.89 MHz and runs between FDC commands, when the FDC
  is not busy. With our emulated FDC, shortening it is harmless (it is a
  free speed-up). Keep auto-1x keyed on FDC busy or motor on, as speed.md
  says, and verify the dos gates in turbo.

### (b) Cycle skipping: drop dead/VMA cycles in turbo

* 31-36 % of BASIC cycles are dead or dummy (mc6809i: ~45 `*_DONTCARE`
  states, ADDR = `$FFFF`).
* **(b1) dead @1 clk:** the strobe generator issues the next CPU strobe 1 clk
  after a dead cycle (no memory access is needed) instead of 2. At 16×:
  **+15-22 %** (fp 15.9 → 18.9×, sort 15.7 → 18.5×, PRINT 12.95 → 14.9×).
  ~30 LUT, 4-8 h, no CPU change. Risk: CPU→CPU paths become single-cycle
  (35.2 ns) in turbo. mc6809i alone has 8.5 ns, but the constraint set must
  keep the CPU→SAM register-write cone (34.4 ns) multicycle, since it is only
  enabled on real SAM cycles. That needs a careful XDC change and a Vivado
  run. Below 16× the gain is smaller (8×: 7.9 → 10.5×, by running dead
  cycles at 1 clk while memory cycles take 4).
* **(b2) dead @0** (merge dead states into their neighbours): +35-55 % at
  16× (+45-55 % at 1×). Merging means more combinational work per state, i.e. a CPU
  redesign. It is the upper bound of (c).
* Compatibility: turbo only; 1× unchanged (the select is constant).

### (c) HD6309 native-mode timings as a turbo mode (M9.3)

* Measured at 1×-equivalent: for 1.13, arith 1.17, fp 1.23, print 1.14,
  str 1.14, gfx 1.15, sort 1.14. It multiplies with turbo (16× × 1.14-1.23 ≈
  18-19.6×). That is close to (b1), but the CPU needs the state skips
  (hd6309.md: "native-mode cycle removal, 38 sites, 5-8 h").
* **Use M9.3's skip logic, not native mode itself.** MD.NM also changes the
  interrupt frame (E/F stacked: 14 bytes). 6809 OS-9 L1 and any handler that
  edits the stacked frame or unwinds it with LEAS break. So: a "6309
  timings" bit that skips the same NVMA states with 6809 frames and ISA,
  only in turbo. XRoar's hd6309.c native timing is the reference for
  non-interrupt code (the DBG/bus trace tools above compare it per
  instruction).
* Cost: once M9.3 exists, ~20-50 LUT + 2-4 h. Without M9.3, (b1) is cheaper.
  (b1) and (c) combine: (c) removes cycles, (b1) runs the rest of the dead
  cycles at 1 clk.

### (d) Pipelined/prefetching 6809 with single-cycle BRAM

* Model: one memory access per clk_sys (28.4 MHz), no dead cycles. BASIC
  27.6-48.9× vs 1×, i.e. **2.1-3.1× over 16× turbo** (+16-bit fetch:
  1.3-1.5× more). Not reachable at today's clocks: the CPU address → SAM
  translation → BRAM address path is ~28 ns (speed.md). A single access per
  clk_sys needs the next address computed a cycle early (a pipelined address
  unit), i.e. a different CPU.
* Cost: a new core (~3-4k LUT) *next to* mc6809i, which 1× still needs.
  13,998 + ~3.5k = ~17.5k of 20.8k LUT (84 %), which leaves no room for M9.2/M9.3.
  150-300 agent-hours, with verification against XRoar's instruction-level
  DBG logs (registers per instruction) rather than the bus trace.
* Risk: high (a second CPU to keep correct, timing closure). Compatibility:
  turbo only, and less cycle-like than (a), so more software breaks.

### (e) Fused / superinstruction hotspot acceleration

* Fusion of adjacent pairs: the most frequent pairs are only 2-11 % of
  instructions (fp: ROR+ROR 11 %, STA+LDA 6.7 %; sort: LDA+STA 3.1 %,
  CMPA+BCC 2.4 %). A fused pair saves the second opcode fetch, ~1 cycle of
  ~9. That is **< 3 %** overall: not worth a decoder.
* A decoded-instruction cache (whole instruction per BRAM read, 72-bit wide)
  removes the fetch share (39-47 %). Model: 35-68× vs 1×, i.e. **2.7-4.3× over
  16×**. It needs the (d)-class core plus 2+ RAMB36 and write-snoop
  invalidation. CHRGET (self-modifying, in RAM, 4-7 % of BASIC time)
  invalidates its own line on every call. Same verdict as (d).

### (f) ROM routine acceleration (detected by PC)

* Targets from the profile: FP multiply (2300 cycles each, 63 % of fp), FP
  divide (25 % of arith), FP add/normalise (13-28 %), pack/unpack (2-23 %),
  scroll (32 % of PRINT), LINE/PSET (83 % of gfx).
* A hardware engine that **runs the ROM's own algorithm** (bit-serial
  shift-add over the same FPA0/FPA1 bytes in the direct page, with the same
  truncation and rounding byte) is bit-exact by construction. It replaces
  ~2300 cycles with ~40 clk.
  Amdahl, on top of any turbo step:

  | accelerated | for | arith | fp | print | str | gfx | sort |
  |---|---|---|---|---|---|---|---|
  | FP mul/div (k = 20) | 1.00 | 1.39 | **3.14** | 1.00 | 1.00 | 1.00 | 1.02 |
  | all FP (k = 10) | 1.93 | 2.24 | **6.77** | 1.54 | 1.27 | 1.08 | 1.35 |
  | + scroll/mode set (print) or line engine (gfx), k = 10 | - | - | - | 3.32 | - | 5.67 | - |
  | software: turbo-only ROM overlay, MUL-based multiply (k ≈ 4) | 1.00 | 1.04 | 1.90 | 1.00 | 1.00 | 1.00 | 1.02 |

* Detection: PC = routine entry **and** the ROM is mapped (SAM map type 0)
  **and** a known ROM (CRC at load). On the Dragon 64 in 64K mode BASIC runs
  from RAM at the same addresses. Code that enters mid-routine or patches the
  RAM hooks falls through to the normal ROM code. The engine stalls the CPU,
  uses BRAM port A for DP reads/writes, then forces PC to the routine's RTS.
* Cost: FP mul/div/add engine ~600-1000 LUT (bit-serial; no DSP needed),
  40-80 h per ROM family (Dragon 32/64; CoCo Color/Extended BASIC have the
  same Microsoft FP code at other addresses), plus randomized equivalence
  tests vs the ROM routine in XRoar (millions of operand pairs; exact
  FPA0 + rounding byte + flags compare). ROM overlay variant: 0 LUT,
  +4 RAMB36 (33.5 of 50), a patch file applied by the firmware to the user's
  ROM (no ROM shipped).
* Compatibility: turbo only. Results are bit-identical, timing is not. 1×
  never enables it.

### (g) Software JIT/translator on the Pi Zero over SPI (M8), Tube-style

* The BBC Tube works because the OS API goes through vectors. Dragon
  software pokes the PIAs, SAM and screen RAM directly. I/O rate at 1×: for
  2.8k/s, PRINT 9.1k/s, OS-9 boot 29k/s. At JIT speed (×50) that is 140k to
  1.5M round trips/s; SPI + Linux gives ~20-100k/s. So the Pi must emulate
  the PIAs, SAM, VDG memory, IRQ timing and FDC itself, i.e. run the whole
  machine (XRoar on a Pi), with the FPGA as a display. The flag liveness
  above is worth 20-30 % there, but the result is no longer the core.
* Cost: a 6809→ARM JIT (100+ h) plus full-system virtualisation. **No.**

### Other options found

* **(h) Fast media in turbo.** DOS and OS-9 commands spend 93-95 % waiting
  for the (emulated) disk's rotation and DRQ. An FDC "fast" mode (sector found
  at once, no rotational latency or step time while turbo is on) would make
  DIR/LOAD/SAVE and OS-9 disk work several times faster, which a faster CPU
  can't do. ~100-200 LUT, 6-10 h, verify with the dos/os9 gates in 1× mode.
  Risk: copy protection and OS-9 timeouts, so it is a user option. The tape
  equivalent (ROM-call traps, as XRoar's `-tape-fast`) is a separate idea.
* **SAM R1 (`POKE 65495`)** already gives ROM-only 1.78 MHz at 1× (M10.1,
  validated). It stays as is.

## 4. Recommendation

| order | what | gain (BASIC) | cost | risk |
|---|---|---|---|---|
| 1 | **M10.2 as in speed.md + posted I/O writes** | 15.7-15.9× (PRINT 15.6×) | ~180 LUT, 10-14 h | low; 1× exact by construction |
| 2 | **M10.2b dead @1 clk** | +15-22 % at 16× | ~30 LUT, 4-8 h + XDC/Vivado | medium: constraint change |
| 3 | **fast media (h)** | DOS/OS-9 several × (CPU can't) | 100-200 LUT, 6-10 h | medium: protection/timeouts, user option |
| 4 | 6309 timings bit with M9.3 (c) | +13-23 % | ~20-50 LUT after M9.3 | low |
| later | FP engine (f) or ROM overlay | fp-heavy ×1.9-6.8 on top | 0 or 600-1000 LUT, 40-80 h/ROM | exactness proof |
| no | (d) pipelined core, (e) decoded cache/fusion, (g) Pi JIT, ROM flag markup | | | |

* **M10.2 is kept, slightly redesigned:** add posted I/O writes; plan dead@1clk
  as M10.2b; keep auto-1x for tape/FDC/DOS delays. M12 doesn't replace
  it: every smarter CPU option either multiplies onto it or costs 10-30× more
  for 2-4× more.
* Risks: (1) software timing loops in turbo (accepted, as on the Next);
  (2) M10.2b timing closure; (3) fast-media compatibility; (4) (f) exactness
  and ROM-variant coverage. None of them touches 1×.

## 5. Not measured

* Games and machine-code programs (no image available). Expectation:
  FS-locked, so turbo has no effect or breaks them.
* CoCo 1/2 (same Microsoft BASIC FP code, other addresses; not profiled),
  Dragon 64 BASIC, NitrOS-9, BASIC09.
* The RTL itself: all numbers are from XRoar (bit- and cycle-matched to the
  RTL at 1× by the gates). The turbo figures are a model, not a turbo RTL run.
* 6309 native mode on DOS/OS-9 workloads (native frames break 6809 OS-9; not
  run).
* Vivado figures for the flag-free CPU and for (b1). The yosys LUT6 mapping
  above is indicative only.

## 6. Tools (tools/m12/)

* `m12.py prof DBG BUS [--win A-B] [--wait LO-HI,..] [--groups name:LO-HI+..,..]`:
  cycle classes, mix, hot routines, speed models, dynamic flag liveness,
  pairs. `m12.py static ROM@ADDR.. [--seeds=FILE]`: static flag liveness.
  `m12.py dis ROM@ADDR START N`: listing.
* `run.sh [NAME..]`: the 13 workloads (restart-safe: `out/NAME.summary`;
  traces kept in `out/NAME/` and reused). `NM=1 run.sh ...`: 6309 native
  windows → `out/nm.txt`. Needs `$D32_REF/xroar-build-m12` = `build.sh` +
  `6309-native-reset.patch` (`XREF_6309_NM=1` sets MD.NM at reset).
* `table.py`: the tables above, from the summaries (`out/tables.md`).
* Static seeds: `zcat out/*/dbg.txt.gz | awk '{print $3}' | sort -u` over the
  Dragon 32 workloads; result in `out/static.txt`. Flags-off synthesis:
  `out/flags-synth.txt`.
