# xroar-ref: headless XRoar reference harness

Builds XRoar 1.12.1 with no GUI, no audio and null video, plus a small patch
set that writes the reference traces the Verilator model of `dragon_core` is
compared against (ARCHITECTURE.md §7).

```
tools/xroar-ref/build.sh                 # -> $D32_REF/xroar-build/src/xroar (~15 s)
tools/xroar-ref/run.sh --frames 10 --out sim/out/boot      # Dragon 32 PAL cold boot
tools/xroar-ref/run.sh --frames 150 --keys '66:PRINT 1+1\n' --ppm --out sim/out/kbd
tools/xroar-ref/frame2ppm.py sim/out/boot/frames.bin /tmp/f --all --crop --ydouble
```

| file | what |
|---|---|
| `build.sh [SRC [BUILD]]` | copies pristine source (default `$D32_REF/xroar-1.12.1`) to BUILD (default `$D32_REF/xroar-build`, wiped), applies `0*.patch`, configures with every UI/audio driver off, builds. Needs only gcc + make. zlib/libpng are used if present. |
| `0001-configure-headless-without-opengl.patch` | XRoar 1.12.1's `configure` has no `--without-opengl` option and fails without GL headers. This patch forces `with_opengl=no`. |
| `0002-xref-trace-instrumentation.patch` | The trace hooks: `src/xref.h` (new), `dragon/dragon.c` (most of the code), `mc6847/mc6847.c` (fetch timing and line number), `mc6883.[ch]` (exposes the VDG address counter). When no `XREF_*` variable is set, behaviour is exactly stock. |
| `0003-xref-scripted-cpu-lines.patch` | Test stimulus for the 6809 coverage tests (`sim/system make cputest`): `XREF_IRQ/FIRQ/NMI/HALT` drive the CPU lines from tick-interval scripts (below), in `dragon.c` only. Inactive unless one of those variables is set. |
| `0004-xref-soft-reset-cart-trace-keydown.patch` | `XREF_SOFT_RESET` scripted soft reset (the reset button), `XREF_SOFT_RESET_VDG`, and `CART` events (cartridge FIRQ line), in `dragon.c` only. Inactive unless set; CART events only go to the event trace. |
| `0005-xref-dragondos-fdc-events.patch` | DragonDOS debugging: with `XREF_EVENTS`, the event trace also gets `FDC s=<state> CR ST TR SR DR` (every wd279x state-machine step), `FDCW`/`FDCR <reg> <data>` (register accesses), `INTRQ <l> en=<nmi enable>`, `NMI <l>` (cartridge NMI line), `LATCH <d>` ($FF48 writes) and `IDX <l> hp=<head_pos>` (vdrive index). No effect on emulation. |
| `0006-xref-tape.patch` | Tape trace, `dragon.c` only: `MOTOR` (XRoar's tape motor state: PIA1 CA2 at each control postwrite, 0 after a reset) and `TAPE` (cassette input level as PIA1 PA0 sees it) events, logged on change. Event trace only. |
| `0007-xref-gm0-late-fetch-hazard.patch` | (M9.1) `dragon.c` only, event trace only: VDG fetches made inside `dragon_update_vdg_mode` when GM0 (¬INT/EXT) changed are marked `HAZARD gm0`. `mc6847_set_mode` renders the line so far and XRoar's lazy fetch then tags those bytes with the new GM0; on hardware and in the RTL they were fetched (and tagged) before the change, so tracediff masks them like the other late fetches (ISSUES M9.1). |
| `0008-xref-debug-monitor.patch` | (M11) Debug monitor reference for `sim/system make dbg*`, `dragon.c` + `mc6883.[ch]`: with `XREF_DBG` set, a hook on the CPU's `instruction_hook` (label_b with no interrupt taken: the RTL's `BOUNDARY`) logs the registers at listed PCs or tick intervals and applies scripted register/RAM edits there, and logs watchpoint hits through XRoar's own watchpoint check (phase 2; below). It chains to XRoar's breakpoint hook (and stays installed when breakpoints change). Inactive unless `XREF_DBG` is set. |
| `0009-xref-immunity.patch` | (M9.2) i-MMU-nity reference for `sim/system make mmu / mmuoff / os9l2`: `immunity.c` gets upstream commit 8c7d3751 (only the $FFxx page of block $3F is the board's RAM: `A & 0x1f00`); `XREF_EXTMEM_SET` fills the board's RAM with $FF at the hard reset (not random); `dragon.c` traces iMMUnity's cycles and `immunity.c` calls its pre-transfer hooks (IRQ events, RAM write ticks for the HAZARD tags): it replaces `cpu_cycle`, so the 0002 hooks saw nothing. `run.sh --mmu immunity` = `-machine-opt immunity` (`-ram 2048` on dragon64 leaves the video and the XREF RAM dump without RAM in 1.12.1). |
| `run.sh` | Wrapper: `--machine dragon32\|dragon64 --rom F --frames N \| --ticks N --ram-init pattern\|clear\|set --keys SPEC --cart FILE [--cart-autorun] --soft-reset T --dos ROM --disk IMAGE --disk1..3 IMAGE --tape FILE --gzip --ppm --out DIR`. Passes ROMs explicitly (`-extbas`), points `-rompath` at an empty temporary directory (so no DOS cartridge is picked up automatically) and adds `-no-machine-cart -tv-type pal -ram 32 -no-ratelimit -ui null -ao null`. `run.sh --help` lists every option. |
| `frame2ppm.py` | Frame dump to PPM (P6). `--crop` keeps ticks 134..877, `--ydouble` doubles lines, `--frame N\|--last\|--all`. |

Headless invocation without run.sh:
`XREF_BUS=bus.txt XREF_STOP_FRAMES=10 xroar -ui null -ao null -no-ratelimit -default-machine dragon32 -extbas roms/d32.rom -no-machine-cart`

## Environment variables (patch interface)

| var | meaning |
|---|---|
| `XREF_BUS=file` | bus trace |
| `XREF_FRAMES=file` | frame dump |
| `XREF_FRAMES_FROM_RESET=1` | frame dump also contains the 287 lines before frame 0 |
| `XREF_EVENTS=file` | event trace |
| `XREF_RAMDUMP=file` | RAM bank contents right after the (last) hard reset |
| `XREF_STOP_FRAMES=N` | exit at the end of the CPU cycle in which the FS rise that starts frame N happens. That gives frames 0..N-1 complete. |
| `XREF_STOP_TICKS=N` | exit at the end of the first CPU cycle whose end tick is >= N |
| `XREF_KEYS="F:TEXT[;F:TEXT]"` | scripted typing. Each character is pressed at the FS rise that starts frame F, held for `XREF_KEY_HOLD` frames (default 3) and released for `XREF_KEY_GAP` frames (default 3). Letters are typed unshifted, which gives upper case on a Dragon. Escapes: `\n` = ENTER, `\e` = BREAK, `\c` = CLEAR, `\;` = `;`. |
| `XREF_IRQ`, `XREF_FIRQ`, `XREF_NMI`, `XREF_HALT` `="A-B[,A-B...]"` | (0003) scripted CPU lines: sorted tick intervals [A,B) in which the line is asserted, evaluated at the end of every CPU cycle (where XRoar collects IRQ/FIRQ from the PIAs). IRQ/FIRQ are ORed with the PIA outputs. NMI and HALT are driven like a cartridge drives them (`MC6809_NMI_SET`/`MC6809_HALT_SET` on a level change only), so NMI is edge-like (XRoar clears `cpu->nmi` at dispatch). Changes are logged as `tick NMI l` / `tick HALT l` events. `sim/system/tb.cpp` takes the same specs (`--irq/--firq/--nmi/--halt` or the same variables). |

| `XREF_SOFT_RESET="T[,T...]"` | (0004) soft reset: at the end of the first CPU cycle ending at or after tick T the CPU run loop is stopped, so the current `mc6809_run()` step (an instruction, or an interrupt entry's stacking) completes; then `dragon_run()` calls `dragon_reset(soft)` exactly as `xroar_soft_reset()` does between UI run slices. Logged as `<t> RESET soft ...` with t = end tick of the last cycle before the reset. The time base and frame counters continue. |
| `XREF_KEYDOWN="F-G:SCAN[,SCAN...][;...]"` | (0004) Dragon matrix keys (DSCAN code = row·8+col, decimal or 0x hex) pressed together at the FS rise that starts frame F and released at the one that starts frame G, with no shift chords: for ghosting tests (`sim/system make ghost`). Logged as `KEYS` like `XREF_KEYS`. |
| `XREF_SOFT_RESET_VDG=0` | (0004) the soft reset skips `mc6847_reset()` (a real MC6847 has no reset pin; see docs/ISSUES.md). Default 1 = stock XRoar. |
| `XREF_DBG=file` | (0008) debug log: `<tick> DBG <pc> <a> <b> <x> <y> <u> <s> <dp> <cc>` (hex; tick = end of the last cycle, as the bus trace) at the instruction hooks selected by the next two variables, and `<tick> EDIT <edits>` |
| `XREF_DBG_PC="P[@A-B][,...]"` | (0008) log the hooks at PC P (hex), optionally only while A <= tick < B |
| `XREF_DBG_TICKS="A-B[,...]"` | (0008) log every hook with A <= tick < B (sorted intervals) |
| `XREF_DBG_EDIT="P:N:E[,E...][;...]"` | (0008) at the N-th hook with PC = P apply the edits E: `A` `B` `D` `X` `Y` `U` `S` `PC` `DP` `CC` with `=`, `&=` or `|=` (hex) and `Maddr=bb bb ..` (RAM from CPU address addr, through the SAM's RAM translation, no bus cycle, no time; must be RAM bank 0). Then label_b runs again, as the RTL re-decides at the boundary where it is stopped (an interrupt the edit enabled is taken there); that second hook is not counted, logged or edited. `run.sh --dbg-pc/--dbg-ticks/--dbg-edit` set these with `XREF_DBG=DIR/dbg.txt`. |
| `XREF_DBG_WP="L-H:r\|w\|rw[@A-B][,...]"` | (0008, M11 phase 2) watchpoints n = 0, 1, ... on CPU addresses L..H (hex), registered with XRoar's own watchpoint list (checked in `cpu_cycle` for every cycle, dead $FFFF cycles included), for the cycles whose end tick t has A < t <= B: the first hit since the last hook (the lowest n within its cycle) is logged at the next hook, `<tick> WP <n> <R\|W> <data> <addr> <pc of the previous hook>`, followed by that hook's DBG line (where the RTL stops). `run.sh --dbg-wp`. |

`run.sh --dos ROM` adds `-cart d32next-dos -cart-type dragondos -cart-rom ROM
-no-cart-autorun` (XRoar's DragonDOS cartridge: WD2797, DRQ -> CART, INTRQ -> NMI).
`--disk IMAGE` copies the image to `DIR/disk.<ext>` and adds `-load-fd0` with
that copy (inserted after the start-up reset, so the first index pulse is at
tick 2 872 576); XRoar writes the changed image back to the copy on exit.
`--disk1`..`--disk3 IMAGE` do the same for drives 1-3 (`-load-fdN`, copy
`DIR/diskN.<ext>`).

`run.sh --cart FILE` adds `-cart d32next-cart -cart-type rom -cart-rom /abs/FILE`
and `-cart-autorun` (with `--cart-autorun`) or `-no-cart-autorun`. XRoar's
autorun model toggles CART every `EVENT_MS(100)` = 1 431 818 ticks from
machine creation (= tick 0 of the trace), first to 0: rising edges at
2·1 431 818·k (`CART` events).

`run.sh --tape FILE` adds `-load-tape /abs/FILE -no-tape-fast
-no-tape-pad-auto -no-tape-rewrite`.  XRoar 1.12.1's defaults are
tape-fast **on** and tape-pad-auto **on** (xroar.c `private_cfg.tape`), both
ROM-call breakpoint traps that skip CPU emulation (fast loading) or the motor
delay / leader sync (padding of short-leader CAS files); tape-rewrite is off
by default and set off explicitly.  `-load-tape` attaches the tape without
autorun (no auto-typed `CLOAD`, no `CSRDON` "press play" trap); the
Dragon's tape deck starts in the playing state (`default_paused = 0`), so the
motor alone controls it.  `-tape-pan`, `-tape-hysteresis` and `-tape-ao-rate`
only affect audio-file tapes.  Tape timing facts: see docs/ISSUES.md (TAPE).

XRoar's own `-type` / `-load-text` are **not** used: they inject text by
intercepting ROM calls with breakpoints, so the bus trace would not be
reproducible on hardware. `XREF_KEYS` works on the keyboard matrix only, and
every matrix change is logged (`KEYS`) so a testbench can replay it at the
same tick.

## Formats

Every **tick** is a crystal tick (XRoar event tick) counted from the last
machine reset. XRoar hard-resets twice at start-up, at the same instant, and
nothing runs between the two resets.
Each tick belongs to the CPU cycle that ends on or after it: cycle *K* covers
ticks `(end[K-1], end[K]]`.

**Bus trace** (`bus.txt`): one line per CPU bus cycle, in the order the cycles happen.
```
<tick> <A> <R|W> <D>        e.g.  "80 b3b4 R 31"
```
`tick` = decimal tick at the **end** of the cycle. `A` = 4 lower-case hex
digits. `D` = 2 lower-case hex digits: the byte actually transferred.
For a read with no device selected (SAM S=7, or a PIA-decode hole), D is
the previous value on the CPU data bus, because XRoar leaves `CPU->D` unchanged.
NVMA/dead cycles appear as `ffff R` reads, which return ROM `$BFFF` = `b4`.
Debugger or "speed-up" accesses made with `clock_inhibit` are not logged.

**Frame dump** (`frames.bin`): raw bytes, **912 per output line**. Each byte is
the value passed to the VDG `render_line` delegate: one byte per tick,
`enum vdg_colour` index 0..11:
GREEN, YELLOW, BLUE, RED, WHITE, CYAN, MAGENTA, ORANGE, BLACK(8),
DARK_GREEN(9), DARK_ORANGE(10), BRIGHT_ORANGE(11).
Lines are dumped in output order, starting with the first line rendered after
the first FS rising edge. The line rendered at the instant of the FS rise
belongs to the previous frame. PAL padding lines are included, so a Dragon 32/64
PAL frame is **312 lines = 284 544 bytes**. A line is rendered (and dumped)
when it *ends*, at the HS fall: byte *x* of a line describes tick
`HSfall_start + x`.
* VDG lines: bytes 0..133 (HS + back porch) and 878..911 (front porch) are
  never written by XRoar and hold **0 (GREEN)**. Bytes 134..253 are the left
  border, 254..765 the active area, and 766..877 the right border.
* Padding lines (`vdg_pal.c`) are **all 912 bytes = 8 (BLACK)**.

**Event trace** (`events.txt`): one event per line, sorted by tick:
```
0 RESET hard sam=0000 vdgline=0
<t> HS <0|1> vdgline=<VDG scanline> pad=<1 if generated by vdg_pal padding>
<t> FS <0|1> frame=<frame index; -1 before the first FS rise>
<t> LINE <n> frame=<f> vdgline=<s> pad=<0|1>     render_line call n (n from reset)
<t> SAM <ffc0-ffdf> reg=<SAM register after the write, gdb layout: V2..0 | F<<3 | P<<10 | R<<11 | M<<13 | TY<<15>
<t> VMODE <xx>       PIA1 PB7..3 -> VDG mode (bits as mc6847_set_mode, bit7 = A/G ... bit3 = CSS)
<t> IRQ <0|1> pia0a=<> pia0b=<>    CPU IRQ input changed (value set at end of cycle t)
<t> FIRQ <0|1>
<t> VF lt=<tick> vdgline=<s> k=<byte#> V=<SAM V15..0> phys=<RAM bank index> D=<byte> [HAZARD wt=<tick> old=<xx>]
<t> CART <0|1>       (0004) cartridge FIRQ line change
<t> MOTOR <0|1>      (0006) tape motor (tape_set_motor value, or 0 at a reset)
<t> TAPE <0|1>       (0006) tape level changed: 1 = level >= 0.5 (PA0 pulled low;
                     also no tape / end of tape, level 0.5), 0 = level 0.0
<t> RESET soft sam=<reg> vdgline=<s> vdg=<0|1>   (0004) scripted soft reset
<t> KEYS <c0> .. <c7>   keyboard column masks after a scripted change (bit r clear = key at col c,row r down)
<t> END frames=<n> lines=<n> hazards=<n> visible=<n> in_dumped_frames=<n>
```
`VF` is one VDG byte fetch. `lt` is the tick at which the real VDG fetches the
byte (HS fall + 184 + 16k in 32-byte modes, + 200 + 32k in 16-byte modes);
this is the tick the RTL should use. The leading `<t>` is when XRoar actually
fetched it, see "lazy fetch" below. `HAZARD` marks a byte that the CPU wrote at
or after `lt` but before XRoar's fetch, so XRoar displays the newer value
(`old` is what real hardware would fetch, assuming one write in the window).

**RAM image** (`ram_init.bin`): RAM bank 0 (then bank 1), indexed as in
`ram.c`: `index = row | (col & col_mask) << 8`. On a Dragon 32 (32Kx1 org)
that is `{Zcol[6:0], Zrow[7:0]}`. With SAM M=2 this is simply CPU address & $7FFF.

## Timing facts measured from XRoar (Dragon 32, PAL, cold boot)

### Reset and the CPU-to-VDG phase
* Reset vector `$B3B4`. The first CPU cycle **ends at tick 16**. Reset sequence:
  `16 ffff R` (NVMA), `32 fffe R b3`, `48 ffff R b4`, `64 ffff R` (NVMA),
  then the first opcode fetch `80 b3b4 R 31`.
* SAM R=0 throughout the boot, so **every cycle is 16 ticks**: cycle ends are at
  16·k, k ≥ 1 (1 261 238 cycles checked in the golden run).
* VDG scanline at reset = **0** (VBLANK start). `scanline_start` = reset tick.
* **HS fall at tick 912·n, n ≥ 1, forever**, with no phase jump across PAL
  padding (padding HS falls also come every 912 ticks).
  Since 912 = 57·16, every HS fall is exactly the end tick of CPU cycle 57·n
  in slow mode, and so is processed in that cycle.
  The first HS fall (912) makes VDG scanline 1.
* **HS rise at 64 + 912·n, n ≥ 0.** The rise at 64 has no preceding fall: it
  comes from `mc6847_unpause()` at machine creation, not from reset. (Quirk:
  a reset at a later time re-phases HS fall but not HS rise. Only a cold
  boot is defined here.)
* FS: first fall at **209 760** = 230·912. First rise (start of frame 0) at
  **261 744** = 287·912: 262 VDG lines plus 25 padding lines. After that,
  FS rise at 261 744 + 284 544·k and FS fall at 209 760 + 284 544·k.
  The run stops at the FS rise that starts frame 10, at tick **3 107 184**:
  this is the M1 window.
* VDG fetches (32-byte modes) at logical tick HSfall + 184 + 16k, k = 0..41,
  on scanlines 38..229 only. This was confirmed for all 572 544 fetches. 184 = 11.5 cycles, so each
  fetch is 8 ticks before a slow-cycle end.

### PAL padding (vdg_pal.c, Dragon 32 values confirmed from output)
* stop/delay: **254/25 and 262/25**. Padding is triggered on the 254th and
  262nd *VDG* HS fall since the last FS rise. Padding HS falls are not
  counted, and the counter (`pal_scanline`) is 0 at power-on and is **not**
  cleared by machine reset. The 262nd VDG HS fall is also the one that raises FS,
  so its 25 padding lines come straight after the FS rise.
* Output lines of a frame, numbered from the FS rise:
  | frame lines | content |
  |---|---|
  | 0-24 | padding |
  | 25-278 | VDG scanlines 0-253 (active area = scanlines 38-229 = lines 63-254) |
  | 279-303 | padding |
  | 304-311 | VDG scanlines 254-261 |
* While padding, the VDG is frozen (no fetch, no line advance). **HS is
  generated during padding on Dragon 32**: a fall every 912 ticks (`pad=1` in
  the event trace) and a rise 64 ticks later, 3 525 of each in 70 frames.
  Dragon 64 sets `pal_hs_inhibit`, and run.sh with `--machine dragon64` shows
  no padding HS. FS does not change during padding.

### Interrupts (src/mc6809/mc6809.c + dragon.c `cpu_cycle`)
Order inside one CPU cycle K (ticks `(end[K-1], end[K]]`):
1. Before the bus access: `irq_latch = cpu->irq`, `firq_latch = cpu->firq`,
   `nmi_latch |= nmi_armed && cpu->nmi`. These are the values set at the end of cycle K-1.
2. SAM decode, SAM register write, cycle length.
3. All events with tick ≤ end[K] run (VDG/HS/FS, PIA IRQ delay, padding...).
4. `cpu->irq = PIA0.irqa | PIA0.irqb`; `cpu->firq = PIA1.irqa | PIA1.irqb`.
5. Data transfer, including PIA side effects such as clearing a flag by reading
   PRx or enabling with a CRx write. **Side effects in cycle K reach
   `cpu->irq` only at step 4 of cycle K+1.**
6. When an instruction finishes (after its last cycle L), `irq_active =
   irq_latch`. That is the value latched at the start of L, so it is the
   IRQ level at the **end of cycle L-1**. The next instruction boundary takes
   the interrupt if `irq_active && !CC.I` (NMI > FIRQ > IRQ). Entry sequence:
   two dummy reads of PC, then one NVMA, then the pushes, then NVMA,
   vector hi, vector lo, NVMA, first handler opcode.
   * Rule: an interrupt is taken after instruction *I* if the PIA output
     is asserted by an event at tick ≤ end of the **penultimate** cycle of
     *I*, and not cleared again in time. If it is asserted during the last
     cycle, the next instruction runs first. In RTL terms: register the IRQ/FIRQ
     inputs at every `e_fall`, using the PIA outputs *before* that cycle's own
     access, and decide at instruction end from the value registered at the
     `e_fall` **before** the last cycle.
   * CWAI/SYNC copy latch to active on each of their dead cycles.
* **PIA (mc6821.c):** on an active Cx1 edge the flag (CRx bit 7) is set
  **immediately**. If Cx1 IRQ is enabled, the IRQ output is raised by an event
  **14 ticks later** (`EVENT_US(1)`, truncated), unless one is already
  pending. A CRx write that enables the IRQ while the flag is set raises the
  output immediately, in step 5. Reading PRx clears the flags and the output immediately.
* Example from the golden trace: FS falls at 18 136 032, which is a cycle end.
  PIA0 CB1 sets the flag in that cycle and the output rises at
  18 136 046. `cpu->irq`=1 is set at the end of cycle 18 136 048, the last
  operand byte of `JSR $A93A`. JSR's remaining cycles are 064 (NVMA),
  080, 096, 112, and 128 (last). The latch at 128's start sees 1, so
  the interrupt is taken: `144/160 a93a R`, 176 NVMA, 12 pushes 192..368,
  384 NVMA, `400 fff8`, `416 fff9`.
* The Dragon ROM enables PIA0 CB1 on the FS **falling** edge (CRB=$B5). PIA0
  CA1 (HS) stays disabled during the boot.

### Power-on state
* **SAM**: register = 0 (V=0, F=0, P=0, R=0, M=0 i.e. 4K, TY=0), vcounters as
  after an FS rise (all 0, B15_5 = F>>5 = 0), `running_fast=0`,
  `extend_slow_cycle=0`, `Vprev` = V (no glitch on the first write).
* **VDG**: mode 0 (VMODE 00 = alpha, CSS=0, GM=0), scanline 0, row 0, address 0,
  pixel buffer all 0, first HS fall at 912 (see above).
* **PIAs**: CRA=CRB=DDRA=DDRB=PRA=PRB=0; flags and IRQ outputs 0; CA2/CB2 out
  high; **Cx1 input latch = 0**. An edge is only recognised when the level
  changes, so FS (CB1) and HS (CA1) count as low at reset. The first CA1 event
  is the rise at 64 (inactive edge for CRA=0). The first FS fall at 209 760
  is **not an edge** for the PIA, because CB1 is already 0.
* **RAM**: XRoar's default `-ram-init pattern` fills each bank in 4-byte groups:
  with `G = index >> 2`, a byte is `$FF` if `(G - ceil(G/64))` is odd, else
  `$00`. That is `00×8, FF×4, 00×4, …`, restarting the toggle phase at each 256-byte page. The
  exact image is in `ram_init.bin`. `run.sh --ram-init clear` (XRoar's
  `-ram-init clear`) gives all zeros. Boot timing is the same either way
  because the ROM's memory test is data-independent.
* SAM register writes apply at cycle start (before the events of that cycle).
  `V` and `M` writes (`$FFC0-$FFC5`, `$FFDA-$FFDD`) first render the VDG up
  to that point. The cycle **length** of the write cycle itself uses the
  **old** R (rate) value.

### Lazy VDG fetch: a known XRoar vs hardware difference
XRoar does not fetch at `lt`. It fetches the bytes up to "now" only when it
renders: at HS fall, at a SAM V/M write, and at a PIA1 mode change. A CPU RAM
write that lands between `lt` and that point is shown by XRoar but would not
be shown by hardware (or by an RTL that fetches at `lt`). The event trace
flags these as `HAZARD`. In the golden boot there are 32 hazards, 8 with
changed data. 22 hazards fall in dumped frames, and **3 have changed data**:
frame 62, VDG scanline 42, k=0 and k=32 (k=32 is a dummy fetch that is never displayed),
and frame 63, VDG scanline 62, k=19.
The 10 frames of the M1 window have **no hazards**. See docs/ISSUES.md.

## Golden: `sim/golden/d32_boot/`
`run.sh --frames 70` from a cold boot with the default pattern RAM. The banner and `OK`
are complete from frame 64. Frames 0-9, which are bus-trace lines with tick ≤ 3 107 184,
make up the M1 comparison window. Files: `bus.txt.gz` (1 261 239 cycles),
`events.txt.gz`, `frames.bin.gz` (70 × 312 lines), `ram_init.bin`,
`last_frame.ppm` (frame 69, cropped to ticks 134..877, 744×312), `cmdline.txt`,
`md5sums.txt` (of the uncompressed files). The run is deterministic:
repeated runs are byte-identical.
