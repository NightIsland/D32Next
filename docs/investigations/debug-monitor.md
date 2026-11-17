# M11 — CPU debug monitor (investigation, 31 Oct 2026)

**As built (phase 1, 1 Nov, branch m11).** Use and the board side:
docs/BOARD.md "CPU debug monitor (M11)"; register map: dragon_core.v header
("DEBUG"). Differences from the design below:
* The XRoar reference patch is **0008** (0007 is the gm0 hazard tags). Its
  edits re-run label_b (the RTL re-decides at the boundary where it stopped),
  and the hook chains to XRoar's breakpoint hook. `XREF_DBG_PC` takes
  `P@A-B` windows, edits take `=`, `&=`, `|=`.
* A debug CC write also clears mc6809i's SwiNoInt, so clearing CC.I at a
  handler's first instruction takes the pending IRQ there (as XRoar's
  re-run of label_b with its stale `*_active`).
* Map: TSTOP at 0x0A2/0x0A3 (40 bits); RDATA is one byte per access with
  auto-increment (reads and writes); the RAM window works only while
  stopped (not while merely paused); DCTL [8] cancels the one-shots and DCTL
  R [28:24] shows what is armed; 0x0B7 = machine flags + ACIA. No FDC latch
  shadow.
* Overlay ABI: the resident passes an API table (`fw/mon.h`) to the entry
  instead of `--just-symbols` (no LTO pinning); the build id is a checksum
  of the fw sources (`build/build_id.h`). Resident +0.5 KiB, overlay 22 KiB;
  the stack assert is 4 KiB (high-water < 1 KiB).
* Not in phase 1 besides phases 2/3: the `e` full-screen editor, `reset`,
  Intel HEX, symbols. Expressions need `.a .b .d .cc` for the registers
  whose names are hex digits.
* Cost (yosys): +832 LUT, +367 FF in the Dragon top (design: ~450 / ~275).

**As built (phase 2, 17 Nov, branch m11p2).** Items 1-4 of the phase-2
table; the 80-column OSD, the FB frozen frame and the `e` editor screen were
left out (LUT budget, below). Differences from the design:
* **Line assembler** `asm6809()` in `fw/dis6809.c`: it scans the
  disassembler's table by name (no second table). Its syntax is asm6809 /
  lwasm, which is also what `d` prints: decimal by default, `$` hex, `%`
  binary, `'c`, `*`, symbols; `<` direct / 8-bit, `>` extended / 16-bit; a
  plain address is extended; an indexed offset takes the size its literal
  asks for (decimal: the smallest, `$xx`: 8-bit, `$xxxx`: 16-bit), PCR the
  smallest that fits. XRoar's undocumented names (`NGC`, `NEG*`...) are
  accepted. `fcb fdb fcc`, `;` comments. Host test `sim/system/asmtest.c`
  (dbgstep scenario `asm`): every opcode of the three pages in every mode
  (all 256 postbytes of the indexed, TFR/EXG and stack modes), 28,478 lines:
  dis -> asm -> dis gives the same text; the 15,782 canonical documented
  encodings give the same bytes, and lwasm gives those bytes too (asm6809
  is not installed here; lwasm is).
* **Watchpoints**: WP0-3 at 0x098 + 2n ({last, first}) / 0x099 + 2n ({W,
  R}); checked at the CPU strobe on `cyc_addr/rnw/data` (dead $FFFF cycles
  included); the first hit since the last stop is latched (WHIT 0x0A0 =
  {wp, rnw, data, address}, WPC 0x0A1 = the PC of the last boundary before
  it) and stops at the next boundary (reason 6). The reference is XRoar's
  own watchpoint list: 0008 `XREF_DBG_WP` registers its handler with
  `bp_watchpoint_add` and logs the hit at the next hook. Gate `dbgwp`
  (screen writes, PIA reads, vectors + dead cycles, four at once on the
  stack: ~9,200 hits, all = XRoar); mutant `wpmut` (in `dbgmut`): dead
  cycles unchecked must fail.
* **Trace ring**: 512 x 32 (not 36: the register port is 32 bits), one
  RAMB18: {cycles since the previous entry (13 bits, saturating), the last
  vector fetched since then, PC}, written when the CPU reaches a boundary
  (stopped there or not; again after a register edit there), so the newest
  entry at a stop is the stop's own PC. HIDX 0x0C0 (R: write index + wrap,
  W: read index), HDATA 0x0C1 (auto-increment; the BRAM address is the
  next index, so back-to-back reads work). Cleared by a cold reset. Gate
  `dbghist`: 6 rings, 3,072 entries = XRoar's hooks (PC; cycles from the
  bus trace; vector).
* The flops loaded at the CPU strobe (dbg_wh*, dbg_wpc, dbg_h[cvw]) join
  dbg_cyc in ks3_dead1.xdc / dead1real.tcl; dbgx_hri/dbgx_hq (register
  port, any clk) fall under ce_excl's `dbgx_*`.
* Firmware: `a addr` (prompt `AAAA>`, shows the bytes written; an empty
  line or Esc ends), `w start [end] [r|w|rw]`, `wc n|*`, `hist [n]` (a
  page: PC, cycles, disassembly, `-- IRQ` between), `sym "f"` (`NAME EQU
  $1234` / `NAME = 1234`, 512 names of 15 chars; any case; symbols win over
  hex in expressions, `$beef` is the number), `d` shows label rows and
  operand names, the `io` page decodes the interrupts, sound mux/DAC, tape
  motor, VDG mode and SAM. Overlay 29 KiB code + 12 KiB bss (of 48).
* Cost (yosys, total design): Dragon +299 LUT, +232 FF, +1 RAMB18 (0.5
  tile); CoCo +312 LUT, +232 FF, +1 RAMB18. Plan was ~+115 for these two (+50 for 80 columns):
  the four range comparators (two 16-bit compares each) and the wider read
  mux cost more than estimated, so the 80-column mode and the FB freeze
  wait (phase 2b, if wanted).

**As built (phase 2b, 17 Nov, branch m11p2b).** Item 5 of the phase-2
table: the 80-column OSD, the FB frozen frame and the `e` editor screen.
* **OSD register** (helper 0x44, `HW_OSD`): [0] 80 columns, [1] frozen frame,
  [11:8] / [15:12] the 80-column fg / bg; [1:0] clear when the menu closes.
* **80 columns** as planned: the same 1024 x 16 RAMB18, a word = two
  characters (7 bits + inverse each; word = row * 40 + column / 2), global
  colours from the register, one font pixel per tick (8 x 16 output px a
  character at 576p). 24 rows, as in 40 columns (not 25: the pages keep one
  vertical layout). The firmware maps attributes to inverse where their
  background is not the global one (status, PC row, errors, the editor's
  cursor). **Not in VIDEO_FB builds**: their frame buffer keeps one colour
  per 2 ticks (dot pairs), which would drop every other font column, so the
  bit is tied to 0 there (`OSD80 = 0`) and `cols 80` says "not in this build".
* **Monitor in 80 columns** (`cols 80` / `cols 40`, kept across entries
  until power-off): registers in one row, disassembly (18 rows) and memory
  (18 rows of 8 bytes + ASCII) side by side, a 79-column message and command
  line; the full-screen pages (help, `io`, `scr`, `hist`) keep their 40-column
  layout, centred; the editor shows 16 bytes a row. A width change first fills
  the buffer with 0x2020 (blank in both widths), so no frame shows the old
  words in the new width. 40 columns: disassembly 11 rows (rows 4-14).
* **FB frozen frame**, not quite as sketched ("skip the writes while
  c_stop"): the OSD is composited before the frame buffer, so skipping the
  writes would hide the monitor too. Instead, while `c_stop` nothing rotates:
  L keeps the last machine frame, W the part of the interrupted frame, and
  the replacement stream (border colour + OSD) goes to the third buffer P
  (with its own dot accumulator, so the word at the stop position stays
  whole), which the output shows (read while written: an OSD change may tear
  for one frame). `v` sets OSD [1]: the output shows L, the frozen machine
  frame (genlock builds still show the border colour). On resume the core
  continues W where it stopped, so the next frames are F, then the
  interrupted frame whole: no frame lost, no mixed frame (better than
  before, and the F11 menu's pause gets the same). Since the monitor's OSD
  covers the whole active area, the border around it is all that shows of
  the machine while the monitor is up, in both builds. sim/board `dbgfb`.
* **Editor** `e addr`: 21 rows of 8 (80 columns: 16) bytes, hex and ASCII;
  cursor keys, PgUp/PgDn (membrane TRUE / INV VIDEO), Tab (EXTEND) switches
  the column, hex digits or characters write through `dbg_ops` poke at once
  (console `edit: AAAA=VV`), Esc or Enter ends. Unwritable bytes say so.
* tb (sim/board): `osd`/`dump` read 80 columns, the `frame` render check
  models them (`frame <name>` also writes the OSD window as palette indices:
  the help and editor pages are compared with sim/golden/mon), `peek` reads
  the core's RAM, and frame-buffer builds check the stop model (machine
  frames `mfr` without the stopped stretches; `frozen`).
* Cost (yosys, total design vs master a596b02): Dragon +39 LUT, +13 FF;
  CoCo -41 LUT (ABC noise), +13 FF; Dragon fb +30 LUT, +25 FF; CoCo fb -14
  LUT, +27 FF; 0 BRAM (plan: ~50 LUT). Where it sits: the 80-column mux is
  between the helper's OSD RAM output and the font RAMB18 address (clk_sys,
  single cycle, ~2 levels: far from the clk_sys limit); the FB parts are
  clk_sys writer-side registers (FIFO data / buffer select, rotation enable)
  and the reader's buffer choice at a frame start. Nothing in clk_pix, the
  HDMI encoder or the core's multicycle cone.

Request (user, 31 Oct): Phoebus Dokos wants CPU debugging in every core. The
user wants a full machine-code monitor, not GDB: registers and memory view/edit,
a 6809 disassembler and a line assembler for patching live code, breakpoints,
single step, and saving/loading memory blocks to/from SD. It runs outside the
Dragon's memory, on our helper or on the Pi Zero.

Sources read: dragon_core.v, mc6809i.v, sam6883.v, pia6821.v, wd2797.v (ports),
ks3_board.v (pause, OSD, hotkeys, FB layout), helper.v, fw/ (main.c, menu.c,
osd.c, link.ld, Makefile, media.[ch]), BOARD.md, MEDIA.md, ROADMAP.md,
investigations bram/speed/mmu-2mb/hd6309/next-components; XRoar 1.12.1
`mc6809/mc6809.c`, `mc6809_trace.c`, `breakpoint.[ch]`, `gdb.c`,
`dragon/dragon.c`, `hexs19.c`; AtomBusMon `firmware/` and `src/MC6809CpuMon.vhd`.

## Summary / recommendation

* **Core side: a small debug unit in `dragon_core`, which stops the whole machine
  through the existing `pause` gate (`cep`), never the CPU alone.** It stops
  exactly at an XRoar instruction boundary: the tick after the e_fall that ends
  an instruction, before the next opcode fetch's `cycle_start`. That is the
  point where XRoar calls its `instruction_hook` (mc6809.c:296-317). From the
  Dragon's view time stops, as with the menu, so the bus trace is the unstopped
  trace with the stopped clks removed. That is what the `--pause` gates already prove.
* Registers: **read through mc6809i's existing `RegData` port** (unconnected
  today, dragon_core.v:376), **written through a new write port** that works only
  while the machine is stopped at a boundary. No code injection.
* Breakpoints: 8 exec comparators on the boundary PC, plus a temporary
  breakpoint with an S qualifier (for step-over and finish), a step counter and a
  tick-count stop. Phase 2 adds 4 read/write range watchpoints (they stop at the
  next boundary, as XRoar does) and a trace ring.
* Memory while stopped: the **firmware does the CPU-view decode** (SAM map/TY/P
  from `sam_cr`, the D64 ROM select, cartridge/DOS). Access is **direct**: RAM
  through a debug window on BRAM port A, ROM/cartridge in SRAM through the
  helper's window (so ROM patches work), and I/O from side-effect-free shadow
  registers (PIA DDR/OR/CR and pins, FDC ST/TR/SR/DR, SAM CR, VDG mode). A
  monitor read never clears a PIA flag. XRoar's own debugger reads *do* clear
  them, because they go through `mem_cycle` (dragon.c:1195-1213).
* Cost: **~450 LUT, ~300 FF, 0 BRAM** (phase 1), **~650 LUT + 0.5 tile** with
  phase 2. LUT use goes from 63 % to ~66 %. Normal operation stays XRoar-identical
  by construction: with nothing armed the unit adds `& ~0` to `cep` and leaves
  the register write port disabled. All gates are run with the unit built in.
* **Monitor: option (c).** The monitor's C code works over a narrow `dbg_ops`
  interface and a binary debug protocol, `D32DBG`. The OSD monitor on the helper
  comes first (phase 1). The same C code and protocol serve a Pi terminal client
  later (phase 3, once M8 provides the SPI link).
* **Helper memory: run the monitor from SRAM (XIP overlay), not from BRAM.** It is
  ~18-22 KiB of code and data, linked at SRAM 0x114000 (pages 69-71, free in
  every build) and loaded from `0:/machines/dragon/d32mon.bin`. BRAM gets only
  a ~0.3 KiB hook. PicoRV32 runs it at ~2 MIPS from SRAM, which is plenty for
  an interactive monitor while the machine is stopped. The fallback is
  `HELPER_KB` 56 after the BRAM packing follow-up (+4 tiles, still 2 fewer than
  today's 16).
* **40x24 OSD is enough** (8 bytes + ASCII per dump line, disassembly with
  bytes in 32 columns, registers in 2 rows). An 80x25 mode in the same RAMB18
  (two characters per word, global colours, ~50 LUT) is a phase 2 option.
* **Disassembler: a compressed port of XRoar's `mc6809_trace.c` table** (GPLv3).
  It names every undocumented opcode as our CPU executes it, and
  `hd6309_trace.c` is there for M9.3. Estimated ~4 KiB of RV32IC code and data;
  AtomBusMon's `dis6809.c` measures 3.4 KiB but shows `??` for the undocumented
  ones. **The line assembler is written fresh**, sharing the same opcode table
  (~3 KiB). asm6809 is far too big for the helper, but on the Pi it can run
  natively (phase 3).
* Hotkeys: **F9 / NMI+9 = break into the monitor / go**. On the Next itself, F9
  is the Multiface NMI (freeze and inspect), and NMI+digit = F-digit is already
  our convention (ks3_board.v:410). F11 inside the monitor opens the media menu,
  and F8 stays reserved for turbo (the Next's CPU-speed key, M10). We should
  propose F9 and the D32DBG protocol to Phoebus as the cross-core convention.
* Effort: phase 1 **32-42 agent-h**, phase 2 **20-27 h**, phase 3 **12-18 h**
  (plus M8's SPI link itself).

## 1. The core-side debug unit

### 1.1 Stopping: whole machine, at an instruction boundary

**Why not freeze only the CPU.** AtomBusMon stretches only the CPU clock
(`hold`, MC6809CpuMon.vhd:305-320) because it is an ICE in a real machine, where
time cannot stop. To keep the BBC usable it even masks IRQ/FIRQ/NMI while
single-stepping (int_ctrl, :215-232). Here a CPU-only freeze would let the SAM,
VDG, PIA timers, FS IRQ, tape and FDC run on, so every stop would change what
the program sees afterwards: cycle exactness would be lost by design.
Whole-machine `pause` (dragon_core.v:287, `cep = ce & ~pause`) has the opposite
property, already gated by sim/system `--pause` (tb.cpp:51-53, `make dtp`,
recs `pause`). Nothing else is acceptable, and nothing else is needed: because
the machine's time stops, a step never floods into the 50 Hz IRQ handler (one
FS IRQ every 284 544 ticks of *executed* time).

**Where exactly.** In mc6809i the boundary is `CpuState == CPUSTATE_FETCH_I1`
(mc6809i.v:1933). Registers latch only on e_fall (:676-735), so from the clk
after the e_fall that entered FETCH_I1, `a..pc`, `cc` and `dp` hold the
architectural state, and `ADDR` (= `addr_nxt`, combinational) is `pc`. The SAM
has not started the cycle: `cycle_start = ce && at_start` (sam6883.v:256), so
gating the first tick after that e_fall leaves the SAM at `at_start` with
nothing decoded and no xm_ ROM request in flight (dragon_core.v:421, `xm_go`
follows `cycle_start`). Editing PC there changes the fetch address cleanly.

XRoar's breakpoint point is `label_b` after the interrupt check, only when no
interrupt is taken (mc6809.c:296-317). The matching condition in our core is
the FETCH_I1 branch that really fetches (mc6809i.v:1935-1990):

```
boundary = CpuState == FETCH_I1 && DMABREQLatched && !(!HALTLatched && !SkipHalt)
           && !(!SwiNoInt && (nmi_eff || firq_eff && !cc[F] || irq_eff && !cc[I]))
```

That is ~12 LUT from registers, exported as a new output `BOUNDARY`. A
breakpoint at an address where an interrupt is dispatched therefore fires when
the instruction really executes, after the RTI, exactly as in XRoar. A single
step can land on an ISR's first instruction (XRoar's gdb step does the same).

**Gating.** In dragon_core:

```
hit   = DEBUG && BOUNDARY && !skip && (brk | any_bp | step_done | tbp | fin | tick_due)
hold  = hit | stopped                  // stopped: sticky, set at the first held ce
cep   = ce & ~(pause | hold)
```

The CPU's extra-e_fall term (dragon_core.v:373, `& ~pause`) gets `~(pause |
hold)` too. `hit` is combinational from CPU registers, so it is valid in the
first clk after the e_fall. In sim/system (ce = 1) that clk *is* the
cycle_start tick, and it is gated. On the board that clk is a non-ce clk and the
next ce is gated. `stopped` makes the stop sticky: an edit that turns `hit`
off (e.g. clearing CC.I with an IRQ pending) must not restart the machine.
`GO` clears `stopped` and sets `skip`, which masks the current boundary until
the CPU's next e_fall (it leaves FETCH_I1). Path depth: CPU regs ->
`hit` (~5 levels) -> `cep` CE fan-out. This is a multicycle-2 path (70.3 ns,
BOARD.md "Timing"), so it is harmless.

**Board side (ks3_board.v:904-940).** Today `c_pause` is set at a tick the board
chooses (`h_pause && fs_seen`) and released when the replacement video stream is
back at the same position (whole frames). A debug stop is timed by the core, so:

```
wire c_stop = c_pause | dbg_stop;                // core not ticking: e_ls/e_fs/wr/wpix/bord use c_stop
if (ce && !c_pause && dbg_stop) begin c_pause <= 1; pz_x <= wx; pz_l <= wl; end   // last core-written position
release: c_pause && !h_pause && !dbg_stop && wx_n == pz_x && (wl_n == pz_l || pz_l > 311)  (as now)
```

At the first held tick the replacement stream writes the next position, and
`pz` = the core's last position. This is the same resume rule, so the stream
stays seamless and genlock/FB never see a gap. A debug stop does not wait for
`fs_seen`: a breakpoint at BASIC's entry (the first opcode fetch, tick 80) must
work. The replacement stream before the first FS is still continuous. **To check
in sim/board** (scenario "boot bp" below). The cost is one resume alignment
(<= 20 ms) per `go`/`step`, so `step N`, `until`, `next` and `finish` are done
in hardware (counter, temporary bp) with one resume each.

**Break-in with no boundary.** SYNC, CWAI, HALT and HCF ($14/$15/$CD) wait
without passing FETCH_I1. A break request that sees no boundary within one
frame (284 544 ticks) stops at the next cycle end instead (reason "mid-instr").
Registers are then readable but not writable. The PC shown is after the
SYNC/CWAI, which is architecturally right.

### 1.2 Registers: shadow port, not injection

* Read: `RegData[111:0]` = {pc, dp, cc, u, s, y, x, b, a} (mc6809i.v:171-179)
  goes into the debug read mux. It costs nothing in the CPU.
* Write: a new port `dbg_we`, `dbg_sel[3:0]`, `dbg_wd[15:0]` in the e_fall
  block (mc6809i.v:676): `if (e_fall) ... else if (dbg_we) case (dbg_sel)` for
  A, B, X, Y, U, S, PC, DP and CC. ~110 LUT (a 2:1 mux on each register's D,
  some absorbed). dragon_core enables it only while `stopped && BOUNDARY`.
* Timing: these registers are in the multicycle set, but a debug write
  happens in a clk without ce. That is safe because no core flip-flop is
  enabled while stopped, and the first `cep` after a write comes thousands of
  clks later (resume alignment). The D input from `mr_wdata` is an every-clk
  source, so it is single-cycle anyway. The sim/board ce check
  (`tools/board/ce_flops.py`) needs an exception "CPU registers may change
  while `dbg_we`", and every new every-clk FF of the unit goes in `ce_excl`.
* Injection (an LDA/STA stub run by the CPU) is rejected. It costs real bus
  cycles and time, which would break the "trace minus stopped clks" property,
  and it needs scratch RAM.
* 6309-ready: the map reserves W (E:F), V and MD plus a CPU id. M9.3 widens
  `RegData` and the write port behind `H6309`.

### 1.3 Breakpoints, steps, watchpoints

| function | hardware | stop |
|---|---|---|
| 8 exec breakpoints | 16-bit `==` against `pc` at `BOUNDARY`, enable bit (~8 LUT, 17 FF each) | at that boundary (before the instruction) |
| break request (F9) | `brk` bit | next boundary (or the mid-instr fallback) |
| step / step N | 16-bit boundary countdown | after N instructions; one resume |
| until / run-to | temporary bp (one-shot) | that boundary |
| next (step over JSR/BSR/LBSR/SWIx) | temporary bp at PC+len, qualified by `S >= S0` (recursion safe); length from the disassembler | the return |
| finish | "first boundary with `S > S0`" (one 16-bit compare) | the boundary after the RTS/PULS PC |
| frame step / run N ticks | 40-bit tick counter (since cold reset: **the same tick number XRoar's traces use**) with a stop value | next boundary at or after it |
| 4 watchpoints (phase 2) | range lo..hi, R/W mask, on `cyc_end`/`cyc_addr`/`cyc_rnw`/`cyc_data` (already outputs); hit latches {addr, data, rnw, PC of the instruction} (~22 LUT, 35 FF each) | next boundary, as XRoar (its check is in `cpu_cycle` for every cycle, NVMA $FFFF cycles included: dragon.c:1050-1056; we match that) |
| cycle counter | 32-bit e_fall counter, cleared by GO | shows the cycles each step took |
| trace ring (phase 2) | RAMB18 512 x 36: {pc, cycles since the last entry, IRQ/FIRQ/NMI-taken flag} at each boundary/vector | `hist` |

M9 MMU: the comparators get an optional 8-bit page qualifier (the MMU page of
the fetch), ~4 LUT each. Breakpoints stay logical by default.

### 1.4 Memory and I/O while stopped

* **CPU-view decode in firmware.** `S` from the address and SAM CR (port of the
  mc6883 S logic, ~20 lines). RAM index from XRoar's RAM_TRANSLATE for the
  M/TY/P bits, giving `{zcol[7]&m64, zcol[6:0], zrow}` as dragon_core.v:451
  builds it. ROM 0/1 from PIA1 PB2 (D64), and cartridge or DragonDOS
  (8 KiB mirrored). This is one C function, `cpu2phys()`, which M9 extends with
  the MMU task registers. The sim/board test checks it against backdoor reads
  in each map mode.
* **RAM**: a window in the unit: `RADDR` (16-bit index) and `RDATA`, which reads
  4 bytes per word and writes one byte, with auto-increment. Port A address mux
  (dragon_core.v:451): `ra = rclr ? .. : dbg_ram ? dbg_ra : {zcol..}`, and the
  write at :457: `else if (dbg_ram_we) ram[ra] <= dbg_wd`. It is allowed only
  while stopped or paused, when nothing else uses port A. `ram_q` is re-read
  every clk, so it is right again long before the next e_fall (cycles are
  >= 8 ticks, and the resume alignment wait is thousands of clks). +1 LUT level
  on the CPU->SAM->BRAM address path (single-cycle, ~7 ns slack in run 2:
  **check in Vivado**). Port B (VDG) is untouched.
* **ROM / cartridge / DOS**: in SRAM pages 12/15/47/13 (BOARD.md "SRAM loading").
  The helper reads and writes them directly. A write is a live ROM patch,
  because the ROM port reads SRAM in place. The monitor marks the ROM as
  patched; a ROM reload or cold start restores it. STANDALONE builds have
  their ROMs in BRAM: read-only there, or not at all (`ROM_SA`).
* **I/O, side-effect free**: PIA0/PIA1 DDR/OR/CR are already outputs
  (dragon_core.v:661 unconnected, :675 partly), and the input pin values come
  from the glue. The FDC's `st/tr/sr/dr/cr` (wd2797.v:172) and the latch need a
  new read-only output (~0 LUT, wires), plus SAM CR (`sam_cr`), `vmode` and the
  D64 ACIA stub registers. A dump of $FF00-$FFFF builds the read values in
  firmware (PRA = pins, PRB = OR&DDR | pins&~DDR, CR with flags) and never
  clears a flag. Reads in the unmapped S=7 range show `--` (the bus keeps its
  last value). The `io` command decodes everything (SAM V/F/P/R/M/TY, VDG
  mode, PIA flags, FDC state).
* **I/O writes** are not in phase 1. XRoar does them as a real bus cycle without
  time (`clock_inhibit`), with all postwrite side effects (ROM select, VDG
  mode, DAC). Our equivalent would be register-port writes into the SAM and the
  PIAs, each to be checked against XRoar's hooks. Only if users ask: patching
  code covers it.

### 1.5 Register map (dragon_core `mr_*` port, words 0x080-0x0FF)

The helper already reaches `mr_*` at 0x3000_0000 + 4 x addr, every clk and
while paused (helper.v:13-17), so **the board needs no new bus.**

| addr | name | contents |
|---|---|---|
| 0x080 | DCTL | W: [0] BRK, [1] GO (skip the current boundary), [2] STEP (count in DCOUNT), [3] TBP on, [4] TBP needs S >= TBPS, [5] FINISH (S > FINS), [6] TICK stop, [7] clear CYC. R: [0] stopped, [1] at a boundary (registers writable), [2] board paused, [7:4] reason (BRK, BP, STEP, TBP, FINISH, WP, TICK, mid-instr), [10:8] bp/wp index, [15:12] CPU id, [16] DEBUG built in |
| 0x081 | DCOUNT | [15:0] step count |
| 0x082/083 | TBP / FINS | [15:0] address, [31:16] S value / [15:0] S0 |
| 0x084-08A | D, X, Y, U, S, PC, {DP, CC} | rw (write: at a boundary only) |
| 0x08B-08F | reserved | 6309: W, V, MD |
| 0x090-097 | BP0-7 | [15:0] address, [16] enable, ([31:24] MMU page, M9) |
| 0x098-09F | WP0-3 | {hi, lo} / {enable, R, W} (phase 2) |
| 0x0A0/0A1 | WHIT / WPC | last watch hit {wp, rnw, data, addr} / its instruction's PC |
| 0x0A4-0A7 | CYC, TICK lo, TICK hi, TSTOP | counters |
| 0x0A8/0A9 | RADDR / RDATA | RAM window |
| 0x0B0-0B7 | PIA0 A/B, PIA1 A/B, SAM CR + vmode, FDC, FDC CR + latch, ACIA | shadows, read-only |
| 0x0C0/0C1 | HIDX / HDATA | trace ring (phase 2) |

The unit's registers are not reset by `reset` (like the other `mr_*`
registers), so breakpoints survive a cold reset and "break at boot" works.

### 1.6 Cost and exactness

| part | LUT | FF | BRAM |
|---|---|---|---|
| boundary, hit/hold/sticky/skip, BRK, step count, TBP + S qualifiers, tick stop | ~60 | ~110 | 0 |
| 8 exec comparators | ~70 | 136 | 0 |
| CPU register write port (mc6809i) | ~110 | 0 | 0 |
| read mux (regs, counters, shadows, status) into `mr_rdata` | ~150 | 0 | 0 |
| RAM window (address/data mux, auto-increment) | ~35 | 22 | 0 |
| ks3_board stop mirror; helper F9 key and "OSD + keys, no pause" bit | ~25 | ~5 | 0 |
| **phase 1** | **~450** | **~275** | **0** |
| phase 2: 4 watchpoints, trace ring, 80-column OSD | ~90 + ~25 + ~50 | ~150 | 0.5 |

Normal-operation exactness:

1. Idle unit means `hold` = 0, so `cep` is the same function, the CPU write
   port is never enabled and the RAM mux selects the SAM address. The
   **whole gate list runs with the unit built in** (`DEBUG = 1`, the KS3
   default). `DEBUG = 0` removes it for anyone who wants that proven
   structurally.
2. A stop is a `pause` at a boundary, so the bus trace minus stopped clks
   equals XRoar's. The new sim/system gates (§5) prove it the way `--pause`
   does now.

## 2. Where the monitor runs

| | (a) helper + OSD | (b) Pi Zero over KS3 SPI (M8) | (c) both, shared protocol |
|---|---|---|---|
| UX | Built in: F9 on any Next, no extra kit, keyboard + OSD over the frozen machine | Terminal (80x50, scrollback, copy/paste, scripts, host files, asm6809, symbol files) on a computer connected to the Pi. Needs the Pi fitted and a way to reach it (USB-gadget serial/network or Wi-Fi, if that Pi has it: to confirm with the NextPi image) | (a) for everyone, (b) for power users |
| effort | phase 1 + 2 (~52-69 h incl. RTL) | M8 link + a debug server + Pi client (~12-18 h on top of M8) | (a) + ~2 h for the `dbg_ops` split and protocol framing |
| memory | ~18-22 KiB code+data: overlay in SRAM (below) | helper only needs the ~1.5 KiB server; the Pi has no limits | as (a) |
| dis/asm code | in the overlay | on the Pi (same C sources + optionally asm6809) | one C source tree, built for RV32 and for Linux |
| status | can start now | M8 not designed yet | **recommended** |

**D32DBG** (narrow, binary, transport-neutral, CPU-neutral): `HELLO` (target
descriptor: CPU name, register list with names/widths, memory spaces cpu/ram/
rom/cart/io/sram), `STOP`, `GO`, `STEP n`, `REGS?`, `REGS!`, `MEMR space addr
len`, `MEMW`, `BP`/`WP` set/clear/list, `STATUS` (stopped? reason, tick,
cycles), `HIST`, `EVENT` (asynchronous stop notification). It maps 1:1 onto
the register map, so the helper server is ~1.5 KiB. The Pi client is the same
monitor C code with a socket/SPI transport. An optional GDB RSP bridge on the
Pi (XRoar's gdb.c register layout, `g/G/m/M/Z/z/s/c`) costs ~3-4 h if anyone
wants it. Offered to the Next team as the cross-core convention: any core with
a CPU-neutral descriptor works with the same Pi client.

### 2.1 Helper memory (bram.md, M5h)

Today: `HELPER_KB` 40, text 29 858 + data 76 + bss 4 436, stack 6 588 B
(high-water <= 1.3 KiB; link.ld asserts >= 6 KiB). There is no room in BRAM
for ~20 KiB of monitor.

* **Chosen: XIP overlay in SRAM.** `d32mon.bin` is linked at **0x114000**
  (pages 69-71, 48 KiB: code, rodata, data, bss, symbol table). It is free in
  every build. In FB builds the third frame-buffer slot (pages 64-71) only uses
  lines 0-287 of its 512 (word address {buffer, line[8:0], x[6:0]},
  ks3_board.v:318-361), so 0x112000-0x11FFFF is never written; non-FB builds
  don't use pages 48-71 at all. The MMU's 2 MB (M9) does not touch it either.
  Add it to fw/media.c's map with a static check.
  - Build: a second link with `-Wl,--just-symbols=build/fw.elf` (calls into
    resident osd/FatFs/blockdev/con functions; mark them `used` against LTO),
    plus a build id in both images. The resident loader refuses a mismatched
    overlay ("monitor not installed / wrong version").
  - Load: at start-up after `media_init` (20 KiB in ~20 ms), from the internal
    card. The SD package gains one file.
  - Speed: an instruction fetch is one word = two 16-bit SRAM reads through the
    arbiter at the lowest priority. With the machine stopped, only the FB
    reader (FB builds) competes: ~10-15 clks per instruction, ~2 MIPS. A full
    redraw (20 disassembled lines + 960 cells) takes ~12 ms. The core is never
    affected: the ROM port is top priority with a proven <= 11-clk bound.
  - Resident additions: the stop/hotkey hook and the overlay loader, ~0.3 KiB.
    The stack assert can drop to 4 KiB (the measured high-water is 1.3 KiB,
    and the monitor adds ~0.5 KiB of line buffers).
* Fallback: monitor in BRAM, `HELPER_KB` 56. This needs the pending packing
  fix (40 KiB in 10 instead of 16 RAMB36), giving 14 RAMB36 (~67 % instead
  of ~59 %). It is simpler, but it pays BRAM for a developer feature most users
  never open.
* Rejected: an I-cache (bram.md option B) is not needed at UI speed.

### 2.2 Display

* **40x24 OSD** (helper.v:9-11, ks3_board.v:979-1009), opaque:
  ```
  0  D32MON  BP2  tick 18136032  cyc 7    (status)
  1  PC=B3B4 A=00 B=12 DP=00 CC=..HI.Z..
  2  X=0400 Y=0000 U=7F00 S=7F36 [S] 8E 12
  4-15  disassembly around PC (">" current, "*" breakpoint):
        B3B4 8E 12 34    LDX   #$1234
  16-20 memory/stack pane, 8 bytes + ASCII:  0400 41 42 43 44 45 46 47 48 ABCDEFGH
  22  > command line                    23  last message / key help
  ```
  The Dragon's own monitors worked on 32x16, so this is comfortable.
* **80x25 option** (phase 2): the same 1024x16 RAMB18 holds two characters
  per word (7-bit char + inverse each), with fg/bg from a register.
  ks3_board reads one font byte per 8 ticks instead of 16, at one font pixel
  per tick (8x16 output px at 576p). ~50 LUT, 0 BRAM. It allows dis + memory
  side by side. It is readable on HDMI/VGA 31 kHz and soft on 15 kHz.
* **The Dragon's picture while stopped**: genlock builds have no frame store,
  so while paused the board shows the last frame's border colour
  (ks3_board.v:904-940). Mitigations: `scr` renders the text screen (32x16,
  from the VDG base in SAM F, with inverse) into the OSD, and `v` hides the OSD.
  In FB builds the writer could skip writes while `c_stop`, which freezes the
  last whole frame (a small FB-only change that also improves the F11 menu).
  Running a second VDG/SAM video copy during the stop was considered and
  rejected (~1-2k LUT).

## 3. Monitor commands and keys

Hex by default. Expressions take `$`/`%`/`#dec`, registers (`pc`, `x`, ...),
symbols, `+ -`, and `[e]` (the word at e). Commands can be abbreviated, as in
AtomBusMon (AtomBusMon.c:60-110), and Enter on an empty line repeats
step/next/dis/mem.

| command | function |
|---|---|
| `r [reg=val ...]` | show/set registers (CC also as flags: `cc=EFHINZVC` letters) |
| `m addr [len]`, `m addr = b b "txt"` | dump / write bytes; `e addr`: full-screen hex editor in the pane |
| `f start end b..`, `mv src end dst`, `fd start end b..|"txt"`, `cmp start end dst` | fill, move (overlap-safe), find, compare |
| `d [addr] [n]` | disassemble (XRoar mnemonics, undocumented marked `*`) |
| `a addr` | line assembler: one instruction per line (`fcb/fdb/fcc` too), blank line ends; shows the bytes written (phase 2) |
| `b [addr]`, `bc n|*`, `bd/be n` | breakpoints list/set/clear/disable/enable |
| `w start [end] [r|w|rw]` | watchpoint (phase 2) |
| `s [n]`, `n`, `u addr`, `fin`, `g [addr]` | step, next (step over), until, finish, go |
| `fr [n]`, `tk n` | run n frames / n ticks, then stop |
| `hist [n]` | last n instructions from the trace ring with cycle deltas (phase 2) |
| `io`, `scr`, `v` | I/O decode, text-screen view, hide OSD |
| `save "f" start end [exec] [raw|bin|s19|cas]`, `load "f" [addr]` | memory blocks to/from either card (below) |
| `sym "f"` | load symbols (`NAME EQU $1234` lines: asm6809 `-s`, lwasm `--symbols`) into SRAM, used by `d` and expressions (phase 2) |
| `reset [warm|cold]`, `?` | Dragon reset (bps kept), help |

* **Save/load formats**: raw; **DragonDOS BIN** ($55, type, load, length,
  exec, $AA: what XRoar's `bin_load` reads, hexs19.c:216-288); CoCo DECB
  segments; Motorola S19 and Intel HEX (XRoar reads both); and **.CAS**: a
  leader, then a type-2 machine-code namefile and data blocks, so `CLOADM`
  loads it on the Dragon itself. Paths go through the resident blockdev/FatFs
  (either card) and the media browser picks the file. Writing a file into a
  DragonDOS disk image's directory is out of scope.
* **Keys**:
  * **F9 / NMI+9**: running -> break at the next boundary and open the monitor;
    stopped -> go. The board latches the key (`p_down[8'h01] | bmf &
    mem_k[21]`); it goes to the helper as a second hotkey that sets a MON bit,
    not `menu`, so the stop happens at a boundary and not mid-instruction.
  * The monitor sets MENU with a new "no pause" bit (OSD + keys to the helper;
    the core is held by the debug unit only). Steps can then resume the core
    while keys stay with the monitor.
  * F11 inside the monitor: the media menu (mount a disk, then save), and back.
  * Esc clears the line.
  * The board's own keys keep working: F1, F2, F4/F12, F7, F10. F8 is reserved
    for turbo (M10).
  * PS/2 set 2 to ASCII with shift (UK/US like `PS2_US`), and the membrane
    with SYMBOL SHIFT legends as in BOARD.md "Keyboard" (~0.8 KiB; today's
    decoder only knows menu keys and A-Z/0-9, main.c:16-48).
  * On `go`, wait for all keys to be released before giving the keyboard back,
    so the Dragon never sees the Enter.
* A breakpoint hit with the monitor closed: the resident main loop polls DCTL
  (it already polls for write-back) and opens the monitor.

## 4. Reuse and licences

| code | licence | fit | use |
|---|---|---|---|
| XRoar `mc6809_trace.c` table (3 x 256 {mnemonic, type}) and operand formatting; `hd6309_trace.c` | GPLv3 (Ciaran Anscomb) | 6 KiB as is (pointers); ~1.5 KiB packed as {mnemonic index, type} plus a ~0.6 KiB name pool, ~2 KiB code: **~4 KiB** | **yes**: same names and undocumented ops as our reference (NGC*, XDEC*, $18, $3E...); credit in the header |
| AtomBusMon `dis6809.c` (Jerome Thoen 1998; AVR `pgmspace` I/O) | GPLv2-or-later, so it can be used under GPLv3 | measured **3.4 KiB** RV32IC -Os (code 1.9 KiB, tables 1.5 KiB); undocumented opcodes show `??` | fallback, or a cross-check in a host test |
| AtomBusMon `regs6809.c`, command set | GPLv3 | trivial | command names and the `next` = temporary-breakpoint idea (AtomBusMon.c:2283) |
| AtomBusMon VHDL (BusMonCore, cpu09l, AVR8) | GPLv3 / AVR8 unlicensed | ~2.5-3k LUT, ~6 tiles, replaces our CPU | **no** (next-components.md) |
| asm6809 2.17 (Ciaran Anscomb) | GPLv3 | a host assembler with expressions/macros/multi-pass: roughly 100-200 KiB, so not for the helper | on the Pi (phase 3): `asm` assembles a snippet natively and patches it in; keeps symbols compatible |
| line assembler | ours (GPLv3) | **~3 KiB**, sharing the disassembler table (scan 768 entries to look up a mnemonic) | **write fresh**: every addressing mode, PCR, register lists, TFR/EXG, short/long branch choice, `fcb/fdb/fcc`; host unit test: asm -> dis round trip over all opcodes |
| XRoar `hexs19.c` | GPLv3 | ~1.5 KiB | S19/HEX/BIN loaders: port the parsing |

Overlay estimate: parser + help 2, regs 0.6, memory commands 1.5, dis 4, asm
3, bp/step/hist 1.5, save/load 2, keys 0.8, server 1.5, screen/io 1 = **~18
KiB code + ~2 KiB data**. That fits the 48 KiB overlay area with room for
symbols.

## 5. Phasing, effort and verification

| phase | content | agent-h |
|---|---|---|
| **1** | RTL: mc6809i `BOUNDARY` + register write port; dragon_core unit (hold/sticky/skip, BRK, 8 bps, step count, TBP+S, finish, tick stop, counters, RAM window, shadows, map); ks3_board core-timed stop, F9, helper no-pause bit | 9-12 |
| | sim/system: tb `--dbg` script + XRoar patch 0007 + gates (below) | 6-8 |
| | firmware: overlay build/loader, `dbg_ops`, keyboard ASCII, OSD monitor (regs, mem, dis, bp, step/next/until/finish/go, frame step, io, scr), save/load raw/BIN/CAS/S19 | 12-15 |
| | sim/board `dbg.script`, Vivado check, BOARD.md/TESTPLAN | 5-7 |
| | **total** | **32-42** |
| **2** | line assembler (+ round-trip test) | 5-7 |
| | watchpoints (RTL + XRoar-compared gate) | 3-4 |
| | trace ring + `hist` | 3-4 |
| | symbols, I/O register decode polish | 3-4 |
| | 80-column OSD mode; FB frozen frame | 4-5 |
| | memory editor screen, help text, polish | 2-3 |
| | **total** | **20-27** |
| **3** (after M8) | D32DBG spec + helper server; Pi client (same C code, terminal); asm6809 on the Pi; docs for the Next team | 12-18 (GDB bridge +3-4, web UI +8-12, optional) |

**Verification.**

1. **Patch 0007 for tools/xroar-ref** (`XREF_DBG`, inactive unless set): at
   `instruction_hook` (label_b) it logs `tick DBG pc a b x y u s dp cc` for
   listed PCs (with a hit count) or for every instruction in a tick range, and
   applies scripted edits there (`pc:n:A=12,X=0400,M0400=55 AA`, poking RAM
   directly with no bus cycle). Watchpoint hits are logged from
   `bp_check_watchpoints`.
2. **sim/system gates** (tb `--dbg FILE`: the tb drives the `mr_*` port as the
   helper would; each stop is held for a random 1..20 000 clks):
   * `dbgbp`: the boot plus a BASIC program, with bps in ROM, RAM, the IRQ
     handler and just after an RTI. Checks: (a) bus trace = XRoar's (stopped
     clks removed), and no cycle ends while stopped; (b) the first cycle after
     each resume is a read at the bp address; (c) per-bp hit counts and (d)
     registers at each stop = XRoar's DBG log.
   * `dbgstep`: 2 000 single steps through cputest code (page 2/3, undocumented
     ops, SYNC, CWAI, an IRQ entry) plus `step N`/`until`/`next`/`finish`.
     Every stop's registers equal XRoar's per-instruction log. This is also a
     new instruction-level register check of mc6809i beyond the bus traces.
   * `dbgedit`: register edits (A, X, PC redirect, CC.I cleared with IRQ
     pending) and RAM edits (32K map, M=2 64K map, D64 TY=1), compared against
     XRoar applying the same edits at the same hook. Bus trace and frames must
     be identical.
   * `dbgbrk`: 50 break requests at random ticks. Every stop is at a boundary
     (or flagged mid-instr inside SYNC/CWAI), and the trace is identical.
   * `dbgwp` (phase 2): the hit address/data/rnw/PC equal XRoar's watch log.
   * Mutant: stop one tick late (after `cycle_start`). Check (b) must fail.
   * All existing gates with `DEBUG = 1` and nothing armed.
3. **sim/board `dbg.script`**: overlay loaded from the SD model. F9 opens the
   monitor; then `b`, `g` (hit), `r` edit, `m` edit, `s 10`, save to the
   virtual card (file compared), load, `g`. Also a boot bp at BASIC entry
   (before `fs_seen`). Video stays locked, resume is seamless (frame dumps),
   the ce check passes (with the debug-write exception), and the helper stack
   high-water is printed. `cpu2phys` is checked against backdoor BRAM/SRAM
   reads in every map mode.
4. Vivado: LUT delta, the `cep` and RAM port A address paths, WNS.

## 6. Risks

* **Timing.** `hit` -> `cep` is on a multicycle path. The RAM-window mux adds a
  level to the single-cycle CPU->SAM->BRAM address path (~7 ns slack, run 2;
  WNS +2.116 today). The `mr_rdata` read mux is shallow. Watch the first Vivado
  run.
* **BRAM.** 0 tiles with the overlay; 0.5 for the trace ring. The BRAM fallback
  costs 4 tiles after packing (6 before).
* **Exactness.** Idle is safe by construction and covered by the full gate
  list. The stop rules: register writes only at a boundary; RAM window only
  while stopped/paused; GO always waits for the board's alignment; skip clears
  at the CPU's next e_fall. The weak spot is a stop before `fs_seen` (to
  verify). Watchpoints are not exact to the cycle (next boundary), as in XRoar.
* **Interrupts.** A bp is only reported when the instruction really runs, as in
  XRoar. Steps can enter ISRs. Clearing CC.I while stopped takes the IRQ at
  that boundary (the sticky stop keeps the machine stopped).
* **Turbo (M10).** The hold must also gate the turbo CPU strobe (`cpu_ef`,
  speed.md §1). Stops and steps work the same. The tick counter only matches
  XRoar at 1x. Auto-1x is unaffected.
* **MMU (M9).** `cpu2phys` gains the task registers; RAM moves to SRAM (the
  helper window replaces the RAM window); bps get an optional page qualifier.
* **6309 (M9.3).** W/V/MD slots and a CPU id are reserved; mc6809i's boundary,
  `RegData` and write port widen behind `H6309`. The tables come from
  `hd6309_trace.c` (+~1 KiB). XRoar's 6309 is unverified (hd6309.md), so the
  step comparison is only as good as XRoar.
* **Stopped picture.** Genlock builds show only the border while stopped
  (`scr`, and FB builds can freeze a frame).
* **One resume per command.** Each go/step waits <= 20 ms for alignment.
  Multi-step work is done in hardware.
* **Pi.** M8 is not designed and the Pi's own connectivity is unknown, so the
  protocol is defined now and the transport later. There is no Next debug
  standard to follow (next-components.md), so we propose ours.
* **SRAM.** The overlay range relies on the FB layout's unused lines. Record it
  in media.c's map and ks3_board's FB comment so nobody grows into it.

## 7. In turbo (M10.2, added 7 Nov)

The debug unit sees the CPU's own strobe `cs` (at 1x the SAM's `e_fall`),
so it stops the machine at an instruction boundary in turbo exactly as at
1x: in the first tick after the strobe that ended the instruction, before
the opcode fetch, with `cep` holding the SAM and the turbo strobes alike.
The counters keep a defined meaning:

* **TICK** is machine time (crystal ticks), unchanged by turbo; at a stop
  it is the tick of the strobe that ended the last instruction (M10.2b,
  DEAD1: a strobe in a clk without ce counts as the tick before it).
* **CYC** counts CPU bus cycles (strobes), so in turbo it runs up to 16x
  faster than the SAM's cycles; at 1x it is the e_fall count as before.

sim/system `make turbo` (scenario dbg) steps, nexts and breaks through
BASIC's cold start and at an EXECed RTS at 16x and at 1x: 71 stops with the
same registers in the same order, and the tb's stop checks (no cycle while
stopped, TICK = the tick before the stop, the resume at PC) hold.
