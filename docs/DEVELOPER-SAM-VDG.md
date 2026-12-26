# Developer map: SAM, VDG and everything they touch

For anyone replacing the MC6847 VDG with other graphics, or prototyping a SAM
replacement, on this core.  It describes the code as it is; line numbers are
those of the commit that added this file and will drift, so search for the
signal or module name.  `core:N` means `rtl/dragon_core.v` line N, `sam:N`
`rtl/sam6883.v`, `vdg:N` `rtl/vdg6847.v`, `board:N` `rtl/board/ks3_board.v`,
`top:N` `rtl/board/ks3_top.v`.

The reference for behaviour is XRoar 1.12.1, not the datasheets
(docs/ARCHITECTURE.md, introduction).  The SAM is a port of `mc6883.c`, the VDG
of `mc6847.c` + `vdg_pal.c` (file headers).  GPLv3; ROMs and disk images are
never committed (CLAUDE.md).

## 1. Overview

```
              a, rnw          a_bus, rnw_bus           s (device select)
  mc6809i  ------------> glue (turbo, MMU) ----> sam6883 ----------------> ROM/cart/PIA mux
     ^  ^                                        |    ^
     |  |  e_fall (cs), q_fall                   |    | vdg_fetch, hs_n, fs_n
     |  +----------------------------------------+    |
     |                              zrow,zcol |  | vrow,vcol
     |                                        v  v    |
     |                              64 KiB true dual-port BRAM
     |                             port A (CPU)   port B (VDG) --vdata--> vdg6847
     |                                                                      ^  |
     | irq = PIA0 (CA1 = HS, CB1 = FS)                                      |  |
     | firq = PIA1            PIA1 PB7..3 --- vmode (ag, gm[2:0], css) -----+  |
     +----- pia6821 x 2 <------------------------------- hs_n, fs_n -----------+
                                                                               |
     pixel[3:0], pix_valid, line_start, frame_start, pix_blank  <--------------+
        |
        v  ks3_board (clk_sys): diag / OSD / border overlay -> line buffers
        |  (4 lines x 1024 x 4 bit)        or SRAM frame buffer (VIDEO_FB)
        v  clk_pix: 864x624 genlocked timing, palette, scanlines
     hd_r/g/b, syncs, de -> hdmi_tx (TMDS symbols) -> OSERDESE2 (ks3_top) -> HDMI
                         -> VGA/RGB ODDRs (ks3_top)
```

Instances: `cpu` core:766, `sam` core:775, RAM core:789 and 874-883, `pia0`
core:1134, `pia1` core:1149, `vdg` core:1513.

### Clocks and time

* One machine clock `clk` (on the board `clk_sys`, 2 x crystal) with enable
  `ce`: one `ce` = one crystal tick.  The board toggles `ce` every clk
  (`ks3_board`, `ce <= ~ce`); `sim/system` ties it high (core:9).
* 1 dot = 2 ticks, 1 VDG clock = 4 ticks, slow CPU cycle = 16 ticks, line =
  912 ticks, PAL frame = 312 lines = 284 544 ticks (docs/ARCHITECTURE.md §1).
* The core sees `cep = ce & ~(pause | dbg_hold)` (core:459).  Menu pause and
  the debug monitor stop SAM, VDG and PIAs together.
* Reset phasing: the VDG starts at tick 0, the SAM is held for that tick, its
  first cycle ends at tick 16 (core:9-12).

## 2. The SAM (`rtl/sam6883.v`)

A port of XRoar's `mc6883.c`, including the VDG address counter network and
the mode-change "glitch" behaviour from Stewart Orchard's research (file
header).  Parameter `IS_785` selects the '785; `dragon_core` leaves it 0 for
Dragon and CoCo.

### 2.1 Ports and what they drive (header sam:9-56, instance core:775-783)

| port | dir | meaning | connected to |
|---|---|---|---|
| `clk`, `ce`, `reset` | in | reset is synchronous; S/Z/V latches are not reset | `ce = cep`; reset = `reset \| ~started \| warm` |
| `a`, `rnw` | in | CPU bus, sampled on the cycle_start tick | `a_bus`, `rnw_bus` (after turbo and MMU) |
| `wa`, `wrnw` | in | address and R/W for the register-write decode | `a_sel`, `rnw_sel` (before the MMU map) |
| `s[2:0]` | out | device select ('783 table, `sdec` sam:225) | latched as `s_cyc`: ROM, cart, PIA, P2 |
| `cycle_start`, `e_fall` | out | first / last tick of a CPU cycle | glue, CPU strobe, RAM write |
| `q_fall` | out | Q falling | CPU (`q_fall`) |
| `e`, `q` | out | waveforms | not connected |
| `ram_we_n`, `ras0`, `ras1` | out | RAM control | port A write = `!ram_we_n && ras0`; `ras1` unused |
| `zrow`, `zcol` | out | translated CPU RAM address | port A address |
| `vdg_fetch` | in | one tick: take one video byte, advance the counter | from the VDG |
| `vrow`, `vcol` | out | video address, combinational in the fetch tick, held after | port B address |
| `hs_n`, `fs_n` | in | edges clear / preset the video counters | from the VDG |
| `cr[15:0]` | out | control register: V=[2:0], F=[9:3], P=[10], R=[12:11], M=[14:13], TY=[15] | `sam_cr`: debug reg 0x0B4, fast tape |
| `ta`, `trnw`, `ts`, `tras0`, `tz` | in/out | second, combinational decode + translation for turbo | CPU's `a`/`rnw`; turbo memory path |
| `sn_sh`, `sn_i`, `sn_o` | | snapshot chain | section 4.6 |

### 2.2 CPU cycle and rates

The cycle length is chosen at cycle start from the register value *before*
that cycle (sam:58-72, 249-267).  `fast_cycle = R[1] | (R[0] & !R[1] &
!(RAM | IO0))`.

| previous rate | this cycle | length (ticks) |
|---|---|---|
| slow | slow | 16 |
| slow | fast | 15 |
| fast | fast | 8 (toggles `extend_slow`) |
| fast | slow | 17, or 25 if `extend_slow` |

* `q_fall` is 5 ticks before the end (3 in an 8-tick cycle); `e` is high for
  the last 8 (4) ticks (sam:282-289).
* **Not verified:** Q timing and the E/Q waveforms.  XRoar has no Q (sam:23-28,
  docs/ISSUES.md "SAM" item 1).  IRQ/FIRQ are taken at the cycle end, not at
  `q_fall` (docs/ARCHITECTURE.md §4).
* **No DRAM refresh is modelled.**  There is no refresh logic in `sam6883.v`,
  and cycle length depends only on R, TY and the address.  Video fetches never
  stall the CPU: `vdg_fetch` only advances the video counter.

### 2.3 Register writes $FFC0-$FFDF

A write on the cycle_start tick to `$FFC0+2n` / `$FFC1+2n` clears / sets bit n
of `cr` (`reg_write`, sam:269-274).  `cr` shows the new value in the same tick.
A V change then runs XRoar's `update_from_register()` glitch sequence on the
counter network in that tick (sam:435-467).

Order within one tick (sam:58-72): (1) cycle decode with the old register, then
the register write; (2) video fetch; (3) HS-fall clear; (4) FS-rise preset.

### 2.4 Video address generation

* Counter chain B3_0 -> XDIV2/3 -> B4 -> YDIV2/3/4 -> B15_5 (`upd_*` tasks,
  sam:315-431).
* Each `vdg_fetch` reads `{b15, b4, b3}` through the M/P translation and
  increments (sam:469-475).
* HS fall clears B4..1, B3..1 or nothing, depending on V (sam:477-499).  This
  is how a text row repeats: the SAM rewinds, the VDG re-reads RAM on every
  scanline.
* FS rise clears the dividers and loads B15_5 from F (sam:501-505).
* With R1 = 1 the video address is the CPU's last Z row/column (sam:471).

### 2.5 Glue around the SAM: MMU and turbo

The CPU does not always drive the SAM's address input.

* **MMU** (M9.2, core:539-600; setting `mmu`, taken at reset).  `mmu_map`
  (core:581) gives `a_bus`.  Blocks $38-$3F are the internal 64K (the SAM gets
  `{block & 7, A12..0}`).  For other blocks and for MMU registers
  ($FF90/$FF91, $FFA0-$FFAF) the SAM is given a read of $FFFF; external RAM is
  in board SRAM through `xm_*`.  **Video only sees the internal 64K** (port B).
* **Turbo** (M10.2, core:603-645; docs/BOARD.md "CPU turbo").  The CPU runs on
  its own strobes (`cs`, core:687) with RAM/ROM served by the glue using
  `ts/tras0/tz`.  The SAM keeps its own schedule on $FFFF reads, so video,
  rate and devices stay at 1x.  Other accesses take a whole SAM cycle.
  `a_sel`/`rnw_sel` (core:727-728) pick what the SAM sees.
* Writes to $FF00-$FFDF are *posted* in turbo (buffered, the CPU goes on),
  except $FFD4-$FFDF (P, R, M, TY) and the MMU registers, because those change
  the CPU's map (`t_pst`).
* Turbo is forced to 1x while the tape motor runs, the DOS FDC is busy, a warm
  reset is pending or a snapshot is armed (`tw`, core:702).
* **+FP** (M10.4 fast FP multiply): with turbo on, BASIC ROM reads may come
  from a patched copy of the ROM page.  It is a ROM page switch, not a SAM
  feature.

## 3. The VDG (`rtl/vdg6847.v`)

MC6847 (parameter `T1` = 1: MC6847T1) with the Dragon's PAL padding circuit
inside the same module (header vdg:13-61).

### 3.1 Ports (vdg:63-99, instance core:1513-1524)

| port | dir | meaning |
|---|---|---|
| `clk`, `ce`, `reset` | in | `reset` is a full power-on reset |
| `soft_reset` | in | warm reset (`warm`): scanline 0, line re-phased, mode 0 |
| `gm[2:0]`, `ag`, `css` | in | PIA1 PB6..4, PB7, PB3 (`vmode`, core:1511) |
| `vdg_fetch` | out | combinational strobe to the SAM |
| `vdata[7:0]` | in | RAM byte, valid in the clk after `vdg_fetch` |
| `hs_n`, `fs_n` | out | syncs to SAM and PIA0 |
| `pixel[3:0]` | out | colour index, one value per tick |
| `pix_valid`, `line_start`, `frame_start`, `pix_blank` | out | stream framing |
| `burst`, `in_padding` | out | not used by `ks3_board` |
| `pal`, `pal_hs_inhibit` | in | padding present; no HS during padding (Dragon 64) |
| `sn_*`, `vb` | | snapshot chain; `vb` = safe raster window |

### 3.2 Raster and syncs

* Line: 912 ticks, position 0 = HS fall, HS rises at tick 64 (vdg:30, ISSUES
  "SAM"/"Integration").  From HS fall: sync 64, back porch 70, left border 120,
  active 512, right border 112, front porch 34 (ARCHITECTURE §6.2).
* Frame: 262 VDG lines; active lines 38..229 (vdg:122).  FS falls at the HS
  fall that starts line 230 and rises at the one that starts line 0
  (vdg:166-167).
* PAL padding: the VDG is frozen and black lines are inserted, with HS unless
  inhibited.  Dragon: 25 + 25 lines (312 total), at counted HS falls 254 and
  262 since FS rise; PAL CoCo uses 256/26 and 16/24 (core:1514-1515).  NTSC
  CoCo: `pal = 0`, 262 lines.

### 3.3 RAM fetch

* Active lines only.  32-byte modes: byte k at tick 184+16k, up to 42 bytes;
  16-byte modes: 200+32k, up to 22 (vdg:122-136).  Only the first 32 (16) are
  displayed; the others still advance the SAM counter.
* `vdg_fetch` is combinational from the PIA mode bits, so PIA register -> VDG
  -> SAM -> RAM address is one single-clk path (ISSUES "VDG" item 1).
* Port B itself reads on every clk (`vdata <= ram[...]`, core:879); the VDG
  captures the byte after its strobe.
* Attribute bits follow the Dragon wiring: A/S = D7, INV = D6, INT/EXT = GM0
  = PIA1 PB4 (vdg:197-207, 510-515).

### 3.4 Modes

`ag` = 0: alphanumeric / semigraphics, chosen per byte.

| D7 (A/S) | GM0 (INT/EXT) | display |
|---|---|---|
| 0 | 0 | internal font, 64 characters, D6 = inverse |
| 0 | 1 | "external": the RAM byte is the dot pattern, D6 = inverse |
| 1 | 0 | semigraphics 4 (colour D6..4) |
| 1 | 1 | semigraphics 6 (colour CSS set + D7..6) |

`ag` = 1 (width in dots of the 256-dot active line):

| GM2..0 | mode | bytes/line | colours | pixels across |
|---|---|---|---|---|
| 000 / 001 | CG1 / RG1 | 16 / 16 | 4 / 2 | 64 / 128 |
| 010 / 011 | CG2 / RG2 | 32 / 16 | 4 / 2 | 128 / 128 |
| 100 / 101 | CG3 / RG3 | 32 / 16 | 4 / 2 | 128 / 128 |
| 110 / 111 | CG6 / RG6 | 32 / 32 | 4 / 2 | 128 / 256 |

* Bytes per line: `is32`, vdg:261.  Colour or 2-colour is GM0.  The VDG has no
  vertical resolution; row repeat is set by the SAM's V bits.
* CSS selects the colour set: CG green/yellow/blue/red or white/cyan/magenta/
  orange; RG green/dark green or white/black (vdg:517-580).  Border: graphics =
  green or white, text = black (T1 can colour it).
* Colour indices (`vdg:101`, table in docs/BOARD.md "Video"): 0 green,
  1 yellow, 2 blue, 3 red, 4 white, 5 cyan, 6 magenta, 7 orange, 8 black,
  9 dark green, 10 dark orange, 11 bright orange.
* **Artefact colours** are not in the VDG.  `ks3_board` applies them on the
  write side, CoCo builds only (board:1234-1277).

### 3.5 Mid-line changes and glitches

* Mode changes take effect mid-line as XRoar's `mc6847_set_mode` does,
  including the CSS pipeline and row preset (vdg:588-612).
* Known difference: a 16 -> 32-byte switch mid-line.  XRoar fetches several
  bytes in one call; the RTL strobes them one per tick and drops any left at
  the next HS fall (ISSUES "VDG" item 2).
* The SAM V-change glitch is in the SAM (section 2.3).

### 3.6 Character generator

* `font[0:767]`, 5 bits wide, 64 characters x 12 rows, initialised in the
  source between `BEGIN FONT` / `END FONT` (generated by `sim/vdg/mkfont.py`).
  T1 adds `font_t1[0:1535]`.
* It is read combinationally (vdg:269-271), as is the 32-entry fetch store
  `vram`, so I infer both become LUT logic rather than block RAM.
  docs/investigations/bram.md counts the font among possible BRAM users; no
  per-module Vivado report is available to settle it.
* The internal font was checked against a die photo (ISSUES "MC6847 character
  ROM").

### 3.7 Output format

The stream is one line plus 2 ticks behind the beam, because border lines are
filled with the colour in force at the end of the line (vdg:47-55, ISSUES "VDG"
item 3).  Per line, 912 values, one per `ce`:

| index | content | `pix_blank` |
|---|---|---|
| 0..133 | blanking (value is GREEN = 0, BLACK on padding lines) | 1 |
| 134..877 | left border, active (254..765), right border | 0 |
| 878..911 | overrun tail | 1 |

`line_start` marks index 0.  `frame_start` accompanies `line_start` on the
first line handed over after FS rise.

## 4. What depends on the VDG and SAM besides drawing

### 4.1 Interrupts

* FS -> PIA0 CB1 (the 50/60 Hz IRQ); HS -> PIA0 CA1 (core:1140).  CB1 is held
  low until FS has first fallen (`fs_seen_low`, core:1122-1131).  PAL CoCo
  inverts HS.
* The PIA raises its IRQ 14 ticks after the active edge (`pia6821.v` header);
  the CPU sees the line at the cycle end.
* **So HS/FS timing is visible in the CPU bus trace.**  A replacement that
  moves an edge changes program behaviour and the traces.

### 4.2 Other users of HS/FS

* SAM: counter clear and preset (section 2.4).
* Sound feedback: FS rise is one of the events that makes the PIA1 PB1 value
  valid (core:1466-1476).
* Cassette (player, recorder, fast load) and the cartridge CART timer count
  ticks; they take no HS/FS input.
* The debug monitor gives up waiting for an instruction boundary after 284 544
  ticks, one PAL frame (`DBG_MID`, core:1625).

### 4.3 PIA1 mode bits

`vmode = {PB7..PB3 driven value, 000}` (core:1511): PB7 = A/G, PB6..4 =
GM2..0, PB3 = CSS.  GM0 doubles as INT/EXT.  The debug monitor reads `vmode`
and `sam_cr` (core:1790).

### 4.4 Overlays and stopped-machine video (`ks3_board`)

All composited on the write side in `clk_sys`, as 4-bit colour indices
(`wpix`, board:1232):

* diagnostics screen (`d_pix`), OSD menu and monitor (`o_pix`, index 15 =
  transparent, 40 or 80 columns);
* while the core is stopped (`c_stop`: pause, debug stop, warm-reset
  re-phase) the board makes its own 912 x 312 (262) stream in the border colour
  `bord`, sampled from the last frame (board:1101);
* warm reset: the board assumes the core's frames are regular again from the
  second `frame_start` of the new phase, and holds the core until the output is
  at its frame end (board:1058-1123).

### 4.5 Scanline and frame geometry assumptions

`ks3_board` assumes 912 valid pixels per line and 312 lines per frame (262
NTSC): `FL`, `VIS_L`, `v_ls`, `H_START = 150`, `V_START = 15` (CoCo 14)
(board:88-89, 1082-1098).

### 4.6 Snapshot chain (docs/investigations/snapshots.md)

A saved snapshot holds the SAM and VDG state by name: fields `sam.*` and
`vdg.*` in `tools/snap/snap_layout.h` (generated; `SNAP_ID` 0x80b7 now).

* Each module has statements
  `if (sn_sh) {f1, ..., fn, out} <= {in, f1, ..., fn};` (sam:551, vdg segments
  `sn_q[0..3]`).
* **To add a flop:** add it to both sides of a segment, or write
  `// SNAP-SKIP: name (reason)` in the module.  Every flop and written memory
  must be one or the other.
* **To remove one:** delete it from both sides.
* Then run `python3 tools/snap/chain.py` (needs yosys).  It rewrites
  `SNAP_LEN`/`SNAP_ID`/`SNAP_PAD` in `dragon_core.v` and `snap_layout.h`.
  Never edit these by hand.  Gate `sim/system:snapchain` checks them.
* **A new or renamed module** must also be added to the file list in
  `chain.py` (`main`) and connected with `.sn_i/.sn_o`.  The Dragon and CoCo
  chains must be identical.
* A new layout changes `SNAP_ID`; the firmware then loads an older snapshot by
  field name and warns "older core: may differ" (`fw/snap.c`).
* SNAP stops only when `vdg_vb` is high (`snap_ok`, core:1691).  A replacement
  must drive `vb`: high only when it holds nothing in unchained memories that a
  resumed run would need.  Stuck low, saving never succeeds.

### 4.7 CoCo build

`COCO` / `COCO_PAL` / `VDG_T1` parameters, set by the `D32_COCO`,
`D32_COCO_PAL`, `D32_COCO_T1` defines (`ks3_top.v`; build.tcl
`D32_MACHINE=coco`).  Same `sam6883` (IS_785 = 0).  Differences that matter
here: PAL padding values, HS inversion, NTSC 480p timing (858 x 524), CoCo
palettes and artefact rendering, 64K RAM (core:61-75; docs/BOARD.md "CoCo
bitstream").  Run the CoCo gates and `lint-coco` for any shared change.

## 5. Video out to HDMI

### 5.1 Path

1. **Write side, `clk_sys`** (board:1090-1288): on `wr = ce && pix_valid` the
   4-bit index goes to `lbuf` and `lbuf2`, two copies of 4 lines x 1024 ticks x
   4 bits (HDMI/31 kHz and 15 kHz VGA).
2. **Read side, `clk_pix`** (board:1350-1530): 864 x 624 timing; each input line
   is shown as two output lines; one output pixel = one tick (a dot is 2
   pixels); window 720 x 576.  `pal()` (board:1417) maps index to RGB888; F7
   scanlines dim the second line of each pair.
3. `hdmi_tx` (top:462): RGB888, `de`, active-low syncs, audio -> 3 x 10-bit
   TMDS symbols; OSERDESE2 serialisers in `ks3_top`.

### 5.2 Genlock and clocks

* `clk_pix` = `clk_sys` x 18/19 exactly (Dragon and PAL CoCo; 143/152 NTSC), so
  one 912-tick line lasts exactly two 864-pixel lines.  A frame is 624 lines,
  not 625 (docs/BOARD.md "Video").
* The first `frame_start` presets the output counters; each later one must land
  within 4 pixels of that place or they are preset again and the picture is
  black until locked (`in_tol`, board:1373-1394).  **A source whose frame is not
  exactly 312 x 912 ticks will not stay locked.**
* Two MMCM chains (Dragon 32, Dragon 64), switched by BUFGMUX_CTRL: 4 of 5
  MMCMs (top:240-330; docs/BOARD.md "Clocking").
* `VIDEO_FB = 1` is a free-running 625-line output through an SRAM triple
  buffer.  It stores one colour per *dot* (every second tick).  It is not
  shipped (docs/BOARD.md "Build variants").

### 5.3 What a replacement VDG must give the board

| need | today |
|---|---|
| pixel clock / enable | `clk_sys`, one pixel per `ce` while `pix_valid` |
| sync | `line_start` every 912 pixels, `frame_start` with `line_start` every 312 (262) lines |
| blanking | `pix_blank` (stored as black) |
| colour | 4-bit index into `pal()`; 15 is free in the video but is "transparent" for the OSD |
| stop behaviour | freeze when `ce` stops; re-phase on `soft_reset` (section 4.4) |

More colours or a finer pixel means changing `lbuf`/`lbuf2`, `wpix`, the OSD
and border overlays, `pal()` and, if wanted, the frame buffer.  A dot clock
other than one per tick means new write-side logic and new genlock arithmetic.

### 5.4 Resource headroom (XC7A35T)

| resource | used (Dragon build) | free |
|---|---|---|
| LUT | 17 307 (83 %) of 20 800 | about 3 500 |
| BRAM36 | 39.5 of 50 | 10.5 |
| MMCM | 4 of 5 | 1 |
| DSP48 | 1 of 90 | 89 |

The "used" figures were given in the brief for this document (current Dragon
build); I did not find the LUT figure elsewhere in the repository.  Device
sizes: docs/BOARD.md synthesis table.  Per-module numbers are not available.  The older tables in
docs/BOARD.md and docs/ARCHITECTURE.md show smaller, earlier builds.

### 5.5 Timing rules

* `ks3_timing.xdc` gives paths between `ce`-only flip-flops in `board/core` two
  clocks.  A new flop in the core that loads in a clk without `ce` must be added
  to `ce_excl`; every `sim/board` run checks this (docs/BOARD.md "Timing").
* BRAM and LUTRAM paths are single-cycle.
* The longest path is CPU -> SAM register-write glitch logic -> `sam.b15`
  (about 34 ns in Vivado run 2, multicycle).  Adding SAM logic there needs
  `make -C sim/board depth` and a Vivado run.

## 6. Tests

Run from the repository root.  They need the ROMs in `roms/` (not in git) and
XRoar 1.12.1 source and the patched build under `$D32_REF`
(`tools/setup-env.sh`, `tools/xroar-ref/build.sh`).

```
GATES='sim/vdg:test sim/system:cmp' sh tools/gates.sh   # chosen gates
sh tools/gates.sh smoke                                 # every branch
NOCACHE=1 GATES='sim/sam:test' sh tools/gates.sh        # ignore the cache
```

Results go to `sim/gates/gates.txt` (or `smoke.txt`), logs to `sim/gates/*.log`.
Delete the result file before a new run.

| gate | what it checks |
|---|---|
| `sim/sam:test` | `sam6883` vs XRoar `mc6883.c`, randomised, every clock, '783 and '785 |
| `sim/vdg:test` | `vdg6847` vs `mc6847.c` + `vdg_pal.c`: syncs, fetches, all 912 pixels per line |
| `sim/pia:test` | PIA vs XRoar |
| `sim/system:cmp`, `m2` | whole core vs XRoar: bus trace, frames, events |
| `sim/system:rate` | R0/R1 rate pokes (R1 lines masked in frames) |
| `sim/system:cart` | includes a mid-character-row RAM write case |
| `sim/system:tmgtest-short` | Orchard's video timing test (skips without the binary) |
| `sim/system:d64-short`, `coco-short` | Dragon 64, CoCo |
| `sim/system:snapchain`, `snap-short` | chain layout and save/load round trip |
| `sim/board:all-short`, `cocoall` | board video against the core stream and golden, keys, media, menu |
| `sim/board:synth`, `depth`, `ce-mutant`, `lint`, `lint-coco` | synthesis, logic depth, ce rule, lint |
| `sim/hdmi:all` | `hdmi_tx` against a sink model |

The area table at the top of `tools/gates.sh` says which to run.  For VDG work:
`vdg:test hdmi:all`, `board:all-short cocoall`, `system:cmp coco-short
tmgtest-short`.  For SAM work: `sam:test`, `system:rate d64-short cmp
tmgtest-short`, `board:all-short`.

**How comparison works.**  `tools/xroar-ref/` patches XRoar to write a bus
trace (`tick A R/W D` per CPU cycle) and frame dumps (912 colour indices per
line from FS rise).  The testbenches write the same formats and
`tools/tracediff` compares them (docs/ARCHITECTURE.md §7).

**What fails by design with another VDG:** `sim/vdg:test`, every frame
comparison (most `sim/system` targets), board video checks and golden frames.
Bus traces should still match if HS/FS edges are unchanged and RAM contents
behave the same; check with `python3 tools/tracediff --bus XROAR RTL`.  With
another SAM, `sim/sam:test` and any trace involving changed behaviour fail too.

**Suggestion:** keep the standard chips as a build option (a `dragon_core`
parameter selecting the module, default = today's).  All existing gates then
still prove the default build, and your variant gets its own gates.  No such
parameter exists yet.

**Testbench hooks that depend on module internals** (rename with care):

* `sim/system/tb.cpp` reads `vdg.pos`, `scan`, `pad`, `vq_on` to time scripted
  keys before FS rise.
* `sim/sam/tb.cpp` reads the SAM counters; `sim/board/tb.cpp` reads `sam.cr_q`.
* `tools/board/diag_gen.py` parses the fonts out of `vdg6847.v`
  (`sim/board/Makefile` depends on it).
* New RTL files must be listed in `sim/system/Makefile` (`RTL`),
  `sim/board/synth.ys`, `depth.ys` and `chain.py`.  `build.tcl` and the
  `sim/board` Makefile take `rtl/*.v` automatically.

## 7. Where to start

### 7.1 Replacing the VDG

1. Read `vdg6847.v`'s header, then `ks3_board` "Line buffers" and the `clk_pix`
   section.
2. Add the new module beside the old one and select it at core:1513.  First
   keep the contract: same `hs_n`/`fs_n` timing, `vdg_fetch`, `vmode` inputs,
   stream framing, `soft_reset`, `vb`, a chain segment.
3. Video RAM: you get one byte per `vdg_fetch` at the SAM's counter address
   (port B).  To address RAM yourself, replace `vrow/vcol` at core:879.  Port B
   can read once per clk (two per tick) from the 64 KiB; it cannot see MMU
   external RAM.  An address path from your logic to the BRAM is single-cycle.
4. New mode registers: PIA1 has no spare video bits, so decode new addresses in
   the glue (compare the MMU's registers, core:539-600, including how they keep
   devices and the SAM from seeing the access, and whether turbo may post the
   write).
5. Only then change the colour format or resolution (section 5.3).

### 7.2 Prototyping a SAM replacement

Knobs that exist:

| want to change | where |
|---|---|
| speed modes, cycle lengths | `fast_cycle`, `n_new` (sam:249-267); `n_q` is 5 bits; `q_fall`/`e`/`q` (sam:282-289) |
| register set, $FFCx/$FFDx decode | `reg_write`, `cr_new` (sam:269-274); `t_pst` in the core |
| CPU address translation, RAM sizes | `xlate` (sam:158), used for both `z_new` and turbo's `tz` |
| device decode | `sdec` (sam:225), used for both `s` and `ts`; `s_cyc` mux in the core |
| video address generator | counter network and `vx` (sam:276-510) |
| paging / tasks / larger memory | the MMU block and `mmu_map` (core:539-600, 727-745), `xm_*` to SRAM |
| CPU faster than the SAM | the turbo block (core:603-720) and `turbo` input |

* A separate `samx8`-style module with the same port list, selected at
  core:775, leaves the exact SAM untouched.
* The internal RAM is 64 KiB (16 RAMB36).  More memory means SRAM through
  `xm_*`: one access per CPU cycle, ack within 12 clks on the board (core,
  header "xm_*"), and not visible to video as wired today.
* docs/investigations/mmu-2mb.md §1 notes that XRoar has a `samx8.c` ("a SAM
  replacement. 8 x 16K banks, 2 tasks ...").  Whether that matches your design
  is not something this repository can say.
* Mind addresses: $FF30-$FF37 (XRoar's SAMx8 page map) lies in PIA1's
  $FF20-$FF3F range on a Dragon 32, so a register there must suppress `p1_cs`
  or give the SAM another address.

## 8. Glossary

| term | meaning |
|---|---|
| tick | one crystal period (14.31818 MHz D32, 14.218 MHz D64); XRoar's time unit |
| `ce` / `cep` | clock enable marking ticks / the same, gated by pause and debug stop |
| `cycle_start`, `e_fall` | first and last tick of a SAM CPU cycle |
| `cs` | CPU strobe: `e_fall` at 1x, own strobes in turbo |
| `warm` | warm (soft) reset applied this clk |
| turbo | CPU-only 2/4/8/16x (M10.2); video and devices stay at 1x |
| +FP | menu label: turbo also uses the fast floating-point ROM patch (M10.4) |
| posted write | turbo I/O write queued for a later SAM cycle |
| genlock | output timing locked to the machine's frame, no frame buffer |
| VIDEO_FB | the free-running frame-buffer output variant |
| PAL padding | black lines added with the VDG stopped, to make 312 lines |
| snapshot chain | shift register through the machine's flops, for save/load |
| snap-safe | instruction boundary where a snapshot is exact (`snap_ok`) |
| golden | XRoar-generated reference output |
| gate | one `dir:target` test run by `tools/gates.sh` |
| lazy fetch / HAZARD | XRoar fetches video late; affected frame bytes are masked |

## Appendix: where code and documents differ, or are unclear

* The `dragon_core.v` header (register map, "Snap-safe") says the tape motor is
  off; `snap_ok` (core:1685-1691) has no motor condition and its comment says
  the motor may be on.
* docs/ARCHITECTURE.md §6.1-6.3 list early module ports (no turbo, MMU,
  `soft_reset`, stream flags or snapshot ports).  The module headers are
  current.
* Q timing is unverified (section 2.2).
* Block RAM versus LUT use of the VDG's memories is unknown (section 3.6).
