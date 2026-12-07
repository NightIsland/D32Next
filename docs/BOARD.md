# D32Next on the KS3 (ZX Spectrum Next, PCB issue 5)

Board layer for milestone M3: everything between the xc7a35tcsg324-2 pins
and `rtl/dragon_core.v`. Owner: board agent. Spec: ARCHITECTURE.md.

| file | what |
|---|---|
| `rtl/board/ks3_top.v` | Top level. Port names are those of the official `zxnext_top_issue5.vhd`. It holds clocking, the I/O primitives (ODDR, OSERDESE2 TMDS serialisers, OBUFDS, ICAPE2 via flashboot), the HDMI encoder instance, the official VHDL blocks and the pin tie-offs. |
| `rtl/board/hdmi_tx.v` | Our HDMI transmitter (GPLv3): TMDS 8b/10b, control/preamble/guard-band periods, data islands (TERC4, BCH) with audio sample, ACR, AVI and Audio InfoFrame packets. Tested in `sim/hdmi`. |
| `rtl/board/ks3_board.v` | All board logic in plain Verilog, simulated in `sim/board`: SRAM loader, video (scan-doubler, genlock, palette, HDMI/VGA streams), keyboard map, PS/2 receiver, joysticks, audio mixer, buttons, and the `dragon_core` instance. |
| `rtl/board/sd_dac.v` | Our first-order sigma-delta audio DAC (GPLv3), one per jack channel; replaced the official `dac.vhd` bit for bit (`sim/board make dac`). |
| `rtl/board/sram_ctl.v` | Byte or 16-bit word port onto the 2M×16 SRAM, one request at a time. |
| `rtl/board/diag_rom.v` | Diagnostics screen template and 8×8 font, **generated** by `tools/board/diag_gen.py` (edit that). |
| `rtl/board/next/*` | Official ZX Next files, unmodified: `membrane.vhd`, `md6_joystick_connector_x2.vhd`, `flashboot_256.vhd` (GPLv3 headers kept). |
| `rtl/board/ks3.xdc` | Official `zxnext_pins_issue5.xdc` with the pins, I/O standards and bitstream/SPI configuration unchanged. It drops the Next core's `CLK_i0/1` route lines and its 16.9 ns clock. |
| `rtl/board/ks3_timing.xdc` | Clock and asynchronous-group constraints, false paths for the asynchronous pins, and the multicycle-2 constraint between dragon_core's ce-only flip-flops (see Timing). |
| `tools/vivado/build.tcl` | Non-project Vivado build that produces the bitstream. |
| `tools/next/core.cfg` | The Next firmware's per-core configuration file. |
| `tools/next/package.sh` | Assembles the SD-card tree `machines/dragon/` from a bitstream and a local ROM directory. |
| `tools/board/diag_gen.py` | Layout of the diagnostics screen; writes `rtl/board/diag_rom.v` and the testbench's reference header. |
| `tools/board/xroar_palette.c` | Derives the RGB palette from XRoar's code. |
| `tools/board/ce_flops.py` | Lists dragon_core's flip-flops (yosys) and the multicycle exclusions (from `ks3_timing.xdc`) for the sim/board ce check. |
| `sim/board/` | Verilator testbench (`make`), yosys synthesis check (`make synth`). |

## Architecture

```
 50 MHz ─ MMCM1 (D64) ─┬─ 28.4375 ──┐
        ─ MMCM3 (D32) ─┼─ 28.6376 ──┴ BUFGMUX_CTRL (clk_d64) ─ clk_sys ─┬─ dragon_core (ce = clk/2 = one tick)
                       │                                               ├─ SRAM loader ─┐
                       │                                               ├─ media port ──┼─ arbiter ─ sram_ctl ─ SRAM pins
                       │                                               ├─ frame buffer ┘ (VIDEO_FB: writer FIFO, line reader)
                       │                                               ├─ helper SoC (PicoRV32, SD, OSD)
                       │                                               ├─ membrane.vhd ─┐
                       │                                               ├─ PS/2 rx ──────┼─ key map ─ keys[55:0]
                       │                                               ├─ md6 joystick ─┴─ joy_axis/joy_fire
                       │                                               ├─ sound.c mixer ─ sd_dac.v ─ audio pins
                       │                                               ├─ EAR conditioning ─ cas_in; DAC bit ─ MIC
                       │                                               ├─ diagnostics screen (replaces the pixel stream)
                       │                                               └─ line buffers (write: 4 lines x 1024 x 4 bit, x2)
                       ├─ 284.375 ─ MMCM2 (D64) ─┐ 3 x BUFGMUX_CTRL (clk_d64)
                       ├─ 71.217  ─ MMCM4 (D32) ─┴─┬─ clk_pix 26.9408 / 27.1303 ── 864x624 timing, genlock,
                       │                           │                     read pipes, palette, scanlines
                       │                           │      ├─ hdmi_tx.v (+audio) ─ 4 x OSERDESE2 10:1 ─ TMDS
                       │                           │      └─ VGA: 31 kHz copy or 15 kHz + csync ─ ODDR
                       │                           ├─ clk_pix5 = 5 x clk_pix (OSERDESE2 CLK, DDR)
                       │                           └─ clk_pix_ph (+3.0 ns, ADV7125 RGB ODDRs)
                       └─ 14.21875 (MMCM1) ─ flashboot_256 (ICAPE2 IPROG → slot 1)
```

## Clocking

The constraint is an exact rational relation between the pixel clock and the
core clock (no drift), a 5× TMDS clock, and a core clock close to 2 × the
machine's crystal. The user's boards (31 Oct, docs/ROADMAP.md "XRoar
upstream check"): **Dragon 32 14.31818 MHz**, **Dragon 64 and Dragon 200
14.218 MHz** (PAL CoCo 2 14.237534 MHz, for M7). One MMCM can't produce all
three: 18/19 needs a VCO of 28.436 × 36 MHz, and 5× then needs a /7.6
divider. So the parameters were brute-forced over a two-MMCM chain under the
xc7a35t-2 limits: MMCM VCO 600–1440 MHz, PFD 10–450 MHz, M ≤ 64 in steps of
0.125, fractional divide only on CLKOUT0. There are two such chains, one per
crystal (pkg2):

| Chain A, **Dragon 64** (M3..M6 chain) | value | check |
|---|---|---|
| MMCM1 | 50 MHz × 22.750 / 1 → **VCO 1137.5 MHz** | PFD 50 MHz |
| clk_sys | VCO / 40 = **28.4375 MHz**; tick = 14.21875 MHz | **+52.8 ppm** vs 2 × 14.218 MHz (best of all chains searched) |
| clk_x | VCO / 4 = 284.375 MHz → MMCM2 | BUFG ≤ 628 MHz |
| clk_icap | VCO / 80 = 14.21875 MHz (both machines) | ICAPE2 < 20 MHz |
| MMCM2 | 284.375 / 19 × 63 → **VCO 942.93 MHz** | PFD 14.97 MHz |
| clk_pix5 | VCO / 7 = 134.704 MHz | OSERDESE2 CLK: TMDS 269.4 Mb/s per lane (DDR, 10:1 with CLKDIV = clk_pix) |
| clk_pix | VCO / 35 = **26.940789 MHz** = clk_sys × **18/19 exactly** | −0.219 % vs CEA 27 MHz (±0.5 % allowed) |
| clk_pix_ph | VCO / 35, phase 29.571° = +3.05 ns | as the official `CLK_28_PH` |

| Chain B, **Dragon 32** (pkg2) | value | check |
|---|---|---|
| MMCM3 | 50 MHz × 54.125 / 2 → **VCO 1353.125 MHz** | PFD 25 MHz |
| clk_sys | VCO / 47.25 = **28.637566 MHz**; tick = 14.318783 MHz | **+42.0 ppm** vs 2 × 14.31818 MHz (best of all chains searched, below) |
| clk_x | VCO / 19 = 71.217 MHz → MMCM4 | |
| MMCM4 | 71.217 / 3 × 40 → **VCO 949.561 MHz** | PFD 23.74 MHz |
| clk_pix5 | VCO / 7 = 135.652 MHz | TMDS 271.3 Mb/s per lane |
| clk_pix | VCO / 35 = **27.130326 MHz** = clk_sys × **18/19 exactly** | **+0.483 %** vs CEA 27 MHz (±0.5 % allowed: 0.017 % margin) |
| clk_pix_ph | VCO / 35, phase 29.571° = +3.03 ns | |

The Dragon frame is 284 544 ticks: Dragon 64 49.9703 Hz (crystal: 49.9677
Hz, the same +52.8 ppm), Dragon 32 **50.3218 Hz** (crystal 50.3197 Hz,
+42 ppm). The output frame period equals the Dragon frame period exactly
(below). Search for chain B: 10 parameter sets within 60 ppm, all with
MMCM3 M = 54.125 and +42.0 ppm (they differ in VCO and in where the 18/19 is
taken); the chosen one has the highest MMCM3 VCO and a low clk_x. A chain
whose MMCM2 is shared with chain A (same 63/19, /7, /35) would need clk_x =
10 × clk_sys from MMCM3, which leaves ≥ 1240 ppm. 

**Machine switch (pkg2).** Both chains run all the time (4 of the 5
MMCMs; VIDEO_FB: 3, MMCM2 is its 27 MHz one and there is no MMCM4). Four
`BUFGMUX_CTRL`s (clk_sys, clk_pix5, clk_pix, clk_pix_ph; VIDEO_FB only
clk_sys) select a chain with ks3_board's `clk_d64` (0 = Dragon 32 = I0 =
power-on). BUFGMUX_CTRL switches on its S pins, which it resynchronises to
each input, so S may change at any time and the output never glitches: it
stays low until the new clock's next low phase (one stretched low phase). So
the board, the helper and the SRAM controller keep running through a switch;
the helper is the one that triggers it and notices nothing. `clk_d64`
follows `m64` (dragon_core `d64`), which changes only at the helper's ROM
reload (rom_go), i.e. inside the cold reset that changes the machine:

* `ck_t` counts 512 clks from the change of `m64`; `clk_d64` takes `m64` at
  63; `vid_hold` covers the whole count (genlock builds), `core_reset` too
  (the loader already holds it far longer: a 32 KiB ROM copy).
* `vid_hold` holds the TMDS serialisers in reset (ks3_top `ser_rst`, 16
  clk_pix after its release): their CLK and CLKDIV muxes switch at different
  instants. Nothing else needs a reset: the clk_pix logic is free-running and
  the genlock re-acquires at the first frame start after the cold reset, as
  after any cold reset (the HDMI sink sees a new 50.32 / 49.97 Hz signal and
  re-syncs; VGA likewise).
* Power-on: Dragon 32 clocks (BUFGMUX_CTRL I0; the loader's power-on
  default). If d32next.cfg says `machine=d64`, the helper's reload before the
  core's release switches to chain A, and the core still starts once (M6
  single cold start); `por` returns `m64` and so the clocks to the Dragon 32.
* Why not MMCM DRP: reprogramming the chain stops clk_sys for the relock
  (~100 µs incl. MMCM2), so the helper (the one triggering it) would need its
  own clock or a stop/resume, plus a DRP state machine with hand-computed
  lock/filter tables (XAPP888) that only hardware could check. A second
  chain costs 2 MMCMs (5 available, nothing else uses them) and lets Vivado
  compute and check every parameter. Details: ISSUES.md pkg2.

**Timing.** `ks3_timing.xdc` keeps clk_sys, clk_icap and the video clocks
asynchronous groups; chain A and chain B clocks are logically exclusive (they
meet only in the muxes); the BUFGMUX_CTRL S pins are false paths. Vivado
times both chains; chain B (34.92 ns clk_sys, multicycle 69.8 ns) is the
tighter one. The ce multicycle set is cell-based and applies to both.
build.tcl writes `timing_d32.rpt` / `timing_d64.rpt` (clk_sys of each chain).

**HDMI audio.** `hdmi_tx` keeps CTS = 26941 for both genlock chains: it takes
a sample every 128·CTS/N pixel clocks, so 128·fs·CTS = f_pix·N stays exact
and the sink's regenerated clock matches the samples, but on a Dragon 32 fs
is 48.32 kHz (+0.70 %) against the 48 kHz in the channel status. Board audio
is resampled to it (snapshot every 512 clk_sys), so only the rate changes.

## Build variants

One source tree, four bitstreams, chosen by variables of
`tools/vivado/build.tcl`: environment variables in batch mode, or Tcl
variables of the same names for the Vivado GUI (below). It writes
`d32_build.vh` into the build directory; `ks3_top` passes the values to
`ks3_board` as parameters. Every variant has the same machine: Dragon 32,
DragonDOS cartridge with one drive (disk image from the SD card), CAS tape
player, ROM cartridges, EAR/MIC.

| variant | how | output | use |
|---|---|---|---|
| **default** (firmware, genlock) | `vivado -mode batch -source tools/vivado/build.tcl` | `build/ks3/` | First choice. The helper loads the ROMs named in d32next.cfg from the boot card C: (M5d; romsimp: no default names, core.cfg has only `resource=d32next.cfg,15`). 576p with 624 lines. |
| **HDMI fallback** | `D32_FB=1 vivado ...` | `build/ks3-fb/` | Not shipped (user, 1 Dec: known faults, docs/ISSUES.md "VIDEO_FB builds fail"; release.sh builds no fb folders). The RTL and its sim gates stay. Standard 625-line 576p50 at 27.000 MHz. |
| **standalone** | `D32_ROM=/path/d32.rom [D32_DOS=/path/ddos10.rom] vivado ...` | `build/ks3-sa/` | If the firmware can't start third-party cores, or loads it without the ROM (JTAG, other firmware). BASIC (and DragonDOS) are in the bitstream. |
| **standalone + fallback** | `D32_FB=1 D32_ROM=... vivado ...` | `build/ks3-fb-sa/` | Both problems at once. |

* **Standalone** copies the ROM from a BRAM initialised at build time
  (`$readmemh` of `rom.hex`/`dos.hex`, which build.tcl converts from the
  binary files and checks for 16 384 / 8 192 bytes) into the core instead
  of reading SRAM page 12; the SRAM loader is skipped for the ROMs. The
  config block is still read if the firmware wrote one (else defaults),
  and a cartridge, disk or tape the firmware loaded still works. **The
  bitstream then contains the ROMs: never commit it or the build directory,
  and give it only to the tester who owns the ROMs.** The diagnostics
  screen says `STANDALONE` and shows the ROM's CRC-32.
* `D32_DOS_LOAD=0|1` (firmware builds): copy the DragonDOS ROM from page 13
  into the cartridge port when no cartridge is loaded, and tell the core
  (`cart_dos`). Default: 1 when `dragon_core` has the DragonDOS ports.
* build.tcl also defines `D32_CORE_MEDIA`, `D32_CORE_DOS`, `D32_CORE_TAPE`
  from the core's source (historic; since M5c `ks3_board` always connects the
  M5b media ports and ignores them). It reads every `rtl/*.v`.
* `D32_DEAD1=1` (M10.2b; output directory suffix `-d1`): turbo dead cycles
  in 1 clk (`dragon_core` `DEAD1`, "CPU turbo" below). The CPU then strobes
  in any clk_sys clk while in turbo, so build.tcl reads
  `rtl/board/ks3_dead1.xdc` after `ks3_timing.xdc`: it gives the CPU and
  its strobe-driven flops one clk (overriding the 2-clk set). 1x is the same machine in both builds; only the
  timing constraints differ. Default 0 until a Vivado run confirms timing.
* The diagnostics screen's second line names the variant.
* **Vivado GUI** (Tools > Run Tcl Script..., with no project open): the GUI
  can't set environment variables. Either edit the `gui(...)` lines at the
  top of build.tcl (e.g. `set gui(D32_FB) 1`), or type the variables in the
  Tcl console before running the script: `set D32_FB 1`; `set D32_ROM
  /abs/path/d32.rom; set D32_DOS /abs/path/ddos10.rom`. Console variables
  stay set for the session (`set D32_FB ""` clears one). Precedence:
  `gui()` > Tcl variable > environment > default. `D32_OUT` sets the output
  directory. The same works in the Tcl console with
  `source <repo>/tools/vivado/build.tcl`.

## CoCo bitstream (M7)

The same tree builds a **Tandy CoCo 1/2** bitstream (`D32_MACHINE=coco` in
build.tcl, or `set gui(D32_MACHINE) coco`): ks3_top/ks3_board/dragon_core
parameter COCO = 1 (docs/ISSUES.md M7).  Options: `D32_COCO_PAL=1` (PAL CoCo),
`D32_COCO_T1=1` (MC6847T1, CoCo 2B), `D32_FB=1` (HDMI frame-buffer fallback).
Output directories: build/coco, build/coco-fb, build/cocopal, build/cocot1...
SD card: `MACHINE=coco tools/next/package.sh build/coco/ks3_top.bit <romdir>
<out>` makes `machines/coco/` (extbas11.rom, bas13.rom, disk11.rom; core.cfg
with `resource=d32next.cfg,15`; d32next.cfg there).

| | NTSC CoCo (default) | PAL CoCo (option) |
|---|---|---|
| crystal tick | 14.31818 MHz (XRoar) | 14.237534 MHz (the user's board) |
| MMCM3 | 50 / 2 x 55.125 = 1378.125 MHz | 50 x 25.625 = 1281.25 MHz |
| clk_sys | /48.125 = **28.636364 MHz** (exact) | /45 = **28.472222 MHz** (-99.9 ppm) |
| clk_x -> MMCM4 | /19 = 72.533 MHz, x39/3 = 942.93 MHz | /19 = 67.434 MHz, x60/3 = 1348.68 MHz |
| clk_pix5 / clk_pix | /7 134.70 / /35 **26.940789 MHz** = 143/152 clk_sys | /10 134.87 / /50 **26.973684 MHz** = 18/19 |
| clk_pix_ph | +29.571 deg (+3.05 ns) | +29.7 deg (+3.06 ns) |
| VDG frame | 262 x 912 ticks, 59.923 Hz, no padding | 312 lines (padding 16/24, 256/26), 50.04 Hz |
| HDMI | 720x480p, 858 x **524** genlocked (CEA 525), VIC 2, 31.40 kHz | 720x576p 864 x 624 as the Dragon |
| FB fallback | 858 x 525 at 27.000 MHz (59.94 Hz) | 864 x 625 at 27.000 MHz |
| VGA 15 kHz | 1716-px lines, 262 lines, csync | as the Dragon |
| visible input lines | 240 from line 14 | 288 from line 14 |

480p timing (clk_pix): hsync hc 16..77 (62 px), active hc 138..857; vsync vc
9..14; active vc 44..523 (FB 45..524).  Genlock as the PAL path: an input line
= two output lines, the frame periods are equal.  NTSC artefact colours:
XRoar's simple 2-bit renderer on the write side (ks3_board "Artefact colours";
menu row "Artefacts": off / KBRW / KRBW, default KBRW on NTSC, off on PAL);
palettes: XRoar "ideal" with the CoCo's 100 deg lead/lag.

**Keyboard (CoCo).** The board's PS/2 and membrane tables are the Dragon's
(both keyboards have the same legends; XRoar uses the same chord table):
`keys[]` stays in Dragon scan codes and dragon_core wires them to the CoCo
matrix (XRoar dkbd.c: CoCo row = (Dragon row + 4) mod 6).  So every key in the
Keyboard tables below types the same character on the CoCo: Esc = BREAK, Home
= CLEAR, arrows, Caps Lock = SHIFT+0 (upper/lower case on a T1).

**Disk (CoCo).** RS-DOS cartridge (disk11.rom in page 13, WD2793 at $FF48,
latch $FF40, NMI and HALT): JVC/.DSK (35/40/80 tracks, headerless or with a
JVC header) and VDK images; DSKINI formats through the write-track path.
Menu, write-back, New disk (.DSK) as for the Dragon.

## Timing: multicycle paths in the core

`ce` is high in every other clk_sys clk, and the core advances only on
`ce`. A flip-flop that loads only in ce clks therefore changes only on the
edge that ends a ce clk, and the next edge on which another such flip-flop
loads comes two clks (70.3 ns) later. `ks3_timing.xdc` gives every path
between two of them `set_multicycle_path 2 -setup` / `1 -hold`. The set is
every FD* cell under `board/core` (CPU, SAM, PIAs, VDG and glue) except the
`ce_excl` list, which holds flip-flops that load in clks without ce:

| excluded | why |
|---|---|
| `kin`, `r_low`, `c_low`, `row_lo`, `col_lo`, `col_src` | keyboard ghosting matrix, one step per clk |
| `warm_req` | follows the board's `reset_warm` in any clk |
| `ram_q`, `vdata`, `rom_q`, `cart_q` | RAM/ROM read registers, read every clk (BRAM output registers; with the ROM port, M5h, `rom_q`/`cart_q` take its answer); `vdata` is captured in the clk after the SAM's VDG fetch |
| `xm_*` | ROM port (M5h): the request goes out in the clk after `cycle_start`, the answer comes in any clk |
| `vdg/fv`, `vdg/vram` | VDG fetch capture, written in the clk after `vdg_fetch` |
| `pia*/side_*/{data,control}_postwrite` | one-clk hook strobes (unused, removed by synthesis) |
| `fdc/{dsk_*, q_st, h, h_i, h_pres, h_rem, f_q, f_done, g_*}` | wd2797's disk-port sequencer, which runs every clk against the board's media port |
| `tape/{rbyte, rvalid, rbusy, rdrop}` | the CAS player's media-port side (loads on `dsk_ack` / `dsk_req` in any clk) |
| `dbgx_*` | the CPU debug unit (M11): a register write from a clk without ce, held for the next ce clk, and the RAM window index. Its other flops (`dbg_*`: stop state, breakpoints) change only in ce clks and stay in the set, so `hit` -> `cep` (into the SAM cone) is multicycle. Its write port changes the CPU registers (in the set too) only while the machine is stopped, thousands of clks before the next ce; the sim/board check allows exactly those changes, in clks with `dbg_we` |

Memories (BRAM, LUTRAM, SRL) are not FD* cells, so they keep single-cycle
timing, e.g. the CPU -> SAM -> RAM port A/B address paths (7 ns slack in
run 2). The critical path of Vivado run 2 (`cpu/Inst1_reg[1]` -> SAM
register-write glitch cone -> `sam/b15_reg[8]`, 34.4 ns, 55 levels, WNS
+0.633 ns) is in the set, so it now has 70.3 ns.

One glue change makes the CPU ce-only: on a warm reset the extra CPU
`e_fall` used to come in the clk after the reset, which has no ce on the
board. It now comes in the next ce clk, which is also the SAM's next cycle
start, with the SAM address held at $FFFF until then (`warm_d`). With ce = 1
(sim/system) nothing changes.

**Simulation check.** Every sim/board run (`make` and each target) checks,
after every clk_sys edge, every dragon_core flip-flop and small memory listed
by `tools/board/ce_flops.py` (yosys `proc; flatten` of the RTL, 248
variables, Verilator public signals, `build/ce_check.h`): a variable in the
multicycle set (227) may change only on an edge that ends a ce clk. The
exceptions are power-on, before the first cold reset, and cold-reset clks,
provided the next edge is still in reset. The run prints which excluded
variables changed on edges without ce. In the full `make`, all of them
except `vdata` and `col_lo` did. `make ce-mutant` rebuilds with the old
warm-reset strobe (extra `e_fall` in the clk without ce) and runs `buttons`.
The check must fail it, and it does: `cpu.CpuState` and `cpu.rnRESET` change
on an edge without ce.

**Depth** (`make depth`, yosys proxy, LUT levels): logic is unchanged by the
constraint. CPU -> `sam.b15` is 79.75, CPU -> `sam.vin` 45, CPU -> RAM port B
address and `sam.vcol_q`/`vrow_q` 44, and everything else is <= 35. All of these except the BRAM address are now multicycle paths.

## Video

**Line/frame relation.** One Dragon line is 912 ticks = 1824 clk_sys =
1728 clk_pix = **two 864-pixel 576p lines**. So each input line becomes
exactly one pair of output lines. A frame is 312 × 2 = **624 output lines**,
not the CEA 625: one back-porch line is dropped. This is deliberate. With
625 lines the line pairs would slide against the input and need a frame
buffer, or a pixel clock that is not a small rational of the core clock.
With 624 the output frame period is *identical* to the Dragon's (Dragon 32
50.32 Hz, Dragon 64 49.97 Hz): no frame is ever dropped or repeated and the
latency is fixed. The cost is a 576p signal with 624 lines and a 27.13 /
26.94 MHz pixel clock. Line rate is 31.40 / 31.18 kHz (CEA: 31.25 kHz). Most HDMI sinks accept this; some strict ones
might not. Only hardware will tell.

**Timing.** hsync hc 12..75 (64 px), active hc 144..863 (720), vsync vc 5..9,
active vc 48..623 (576). Both syncs are negative, as CEA 576p. The AVI
InfoFrame says VIC 17 (4:3), RGB, full range. Audio is sent in HDMI data
islands at 48 kHz with N = 6144 and CTS = 26941: `hdmi_tx` takes a sample
every 128·CTS/N pixel clocks (an accumulator), so 128·fs·CTS = f_pix·N
holds exactly and fs = 47 999.6 Hz (Dragon 64; Dragon 32: 48.34 kHz, see
"Clocking").

**HDMI encoder (`hdmi_tx.v`).** Video, syncs and audio go through a 10-clk
delay, so the video preamble (8 clks, CTL0..3 = 1,0,0,0) and guard band (2)
can be placed before `de`. One data island per line, at 20..95 clks after the
HSYNC fall: preamble (CTL = 1,0,1,0), guard band, two packets, guard band.
Packet 0 carries the queued audio samples (up to 4; about 1.54 per line), or
is a null packet. Packet 1 is an ACR packet every 31 lines (~1 kHz), else the
AVI and then the Audio InfoFrame once per frame (after the VSYNC fall), else
null. Packet headers and subpackets carry BCH parity (x^8+x^7+x^6+1); channel
0 bit 3 is 0 on each packet's first clk. Audio is L-PCM, 16-bit samples in
24-bit words, IEC 60958 channel status "consumer, PCM, 48 kHz". The TMDS
symbols are serialised in `ks3_top.v` by four OSERDESE2 master/slave pairs
(10:1 DDR, CLKDIV = clk_pix, CLK = clk_pix5, bit 0 first; lane 3 is the
clock, `0000011111`), held in reset for 16 clk_pix after lock.

**Genlock.** The output counters free-run. The first input `frame_start`
(toggle, 2-FF synchronised) presets them to vc = 16, hc = 1. That puts output
vc 48 (the first active line) at the start of input line V_START + 1.
Every later frame start is checked against that position (±4 px for
synchroniser jitter). If it is off, the counters are preset again and the lock
flag drops for a frame. The picture is black until locked. In simulation
the lock is taken once and never lost (sim/board, 230 frames).

**Line buffer.** Writes are indexed by input line mod 4 and tick
(4 × 1024 × 4-bit colour index, one RAMB18). Output pair k reads input line
V_START + k during input line V_START + k + 1, a full line after it was
written, so there's a margin of more than a line either way. A second copy of
the buffer feeds the 15 kHz VGA path.

**Crop/centring.** One output pixel = one crystal tick = half a dot, so
every dot is exactly 2 px wide; 720 px = 360 dots. Window: ticks
`H_START = 150` .. 869 after `line_start` (active area 254..765 → 104 px
of border each side) and input lines `V_START = 15` .. 302 after
`frame_start` (active 63..254 → 96 output lines above and below). Both are
`ks3_board` parameters. Blank/padding pixels (`pix_blank`) are shown as
BLACK.

**Palette.** XRoar 1.12.1 default for a Dragon: palette **"ideal"**
(`vdg_palette.c`) through `vo_render.c` `update_cmp_palette()` with
XRoar's default brightness 52, contrast 52, saturation 50, hue 0, PAL
colourspace, as computed by `tools/board/xroar_palette.c`:

| idx | colour | R G B | idx | colour | R G B |
|---|---|---|---|---|---|
| 0 | GREEN | 29 170 29 | 6 | MAGENTA | 255 70 255 |
| 1 | YELLOW | 255 255 131 | 7 | ORANGE | 255 92 29 |
| 2 | BLUE | 27 22 107 | 8 | BLACK | 5 5 5 |
| 3 | RED | 107 15 27 | 9 | DARK GREEN | 0 16 0 |
| 4 | WHITE (buff) | 255 255 255 | 10 | DARK ORANGE | 46 3 0 |
| 5 | CYAN | 29 152 113 | 11 | BRIGHT ORANGE | 255 255 131 |

(XRoar's "ideal" BRIGHT ORANGE clips to the same RGB as YELLOW.
`tools/xroar-ref/frame2ppm.py` uses older approximate values, so its PPMs
look brighter.)

**HDMI fallback (`VIDEO_FB = 1`).** If a sink rejects the 624-line,
26.94 MHz signal, this build sends standard CEA 720×576p50 (VIC 17): 864 ×
**625** lines (front porch 5, sync 5, back porch 39, active vc 49..624) at
**exactly 27.000 MHz** from its own MMCM setting (50 MHz × 27 / 50), so the
output is not locked to the core (50.000 Hz against 50.32 Hz from a Dragon
32, 49.97 Hz from a Dragon 64; only clk_sys switches with the machine). Frames go
through SRAM:

* *Writer (clk_sys).* The visible window (288 lines × 720 ticks) is stored at
  one 4-bit colour per **dot** (2 ticks): the VDG renders in dot pairs
  (XRoar's `beam_pos` moves in steps of 2, and every tick pair of the golden
  boot is equal), so nothing is lost. 4 dots per 16-bit word, 90 words per
  line, through a 32-entry FIFO into buffer W.
* *Triple buffer.* Three 288-line buffers at word stride 64 Ki (SRAM pages
  48..71, outside everything the firmware uses). At each input frame start W
  becomes the newest complete frame L and the writer moves to the buffer that
  is neither L nor R, the one being shown. When the output starts a frame it
  takes R = L. So the output always shows one whole input frame. Dragon 64
  (output 0.06 % faster): one frame is shown twice about every 34 s (a 20 ms
  hiccup in motion, never a tear); Dragon 32 (core 0.64 % faster): one frame
  is dropped about every 3.1 s. sim/board covers both directions (`fbfast`:
  repeats, `fbslow`, `fbrate`: drops, `fb` / `fb64`: both nominal rates).
* *Reader.* For output line pair j (input line j of the window), clk_pix asks
  (toggle + line number) two line pairs ahead; clk_sys reads the 90 words into
  a 4-line read buffer (one RAMB18), which clk_pix reads like the line buffer.
* *SRAM bandwidth.* A word read takes 4 clks of sram_ctl, a write 6, so the
  frame buffer needs 900 of the 1820 clk_sys per output line pair (49 %). The
  arbiter serves the media port first, then the writer when its FIFO is half
  full or the reader is idle, then the reader; a media access waits at most
  one frame-buffer access (latency 9 clks max in sim).
* *Trade-offs.* A line-locked scheme with only BRAM can't work here: the
  output and input frame periods differ, so the output's lag behind the input
  drifts through a whole frame every 3-34 s and a small line ring would run
  dry; you need a frame of storage (or a pixel clock locked to the core,
  which is what the default build is). Costs: about one frame more latency
  (20-40 ms instead of ~1 line), an occasional repeated frame, no 15 kHz VGA
  (VGA carries the same 31 kHz 625-line signal), and ~49 % of the SRAM
  bandwidth (the media port is unaffected). HDMI audio uses CTS = 27000.

**Scanlines.** In the 31 kHz streams (HDMI and VGA) the second line of each
pair is scaled to 75 / 50 / 25 % (weights 1..3). The default comes from
config byte +4, and F7 cycles it.

**VGA/RGB (issue 5, 4:4:4 DDR).** This is the same arrangement as the
official top. The ADV7125 takes the upper nibble on `vgaclk_o`, the
74ALVC574 the lower nibble on `vgaclkn_o`. RGB is registered on the falling
edge of clk_pix into ODDRs clocked by clk_pix_ph (+3 ns hold). The syncs are
delayed two clks for the ADV7125 pipeline. The scan-doubled mode carries the
31 kHz stream with separate H/V sync. With the scandoubler off (config byte
+1 = 0, toggled with F2) it carries 15.6 kHz RGB: 1728-px lines, 1440 px active
(4 px per dot), 288 lines, 312-line non-interlaced 50 Hz frames, composite
sync on `hsync_o` and `vsync_o` high, as the official top does without the
scandoubler. HDMI stays at 576p either way.

## Keyboard

The Next membrane is read by the official `membrane.vhd`, with the extended
keys not folded into the 8×5 matrix (`i_cancel_extended_entries = 1`). A
PS/2 keyboard is decoded by a small receiver in `ks3_board.v` (device→host
only: no LED or typematic commands). Both map onto the Dragon matrix
`keys[r*8+c]` = XRoar DSCAN code. Mapping is **symbolic**, as XRoar's
translated keyboard: a key may force Dragon SHIFT on or off. SHIFT is then
the forced value if any pressed key forces it, else the physical shift. The
membrane and joystick inputs (`mem_keys`, `mem_ext`, `joy_l`, `joy_r`) are
registered once more in `ks3_board` (M5h): one clk_sys of latency on a human
input, and in Verilator the key-map and joystick logic is no longer
re-evaluated as input logic at every eval (sim/board ~1.6x faster).
A sequential scan builds the matrix every 313 clks (11 µs).

**PS/2 (UK legends by default, `PS2_US = 1` for US):**

| PC key | Dragon | PC key | Dragon |
|---|---|---|---|
| A–Z, 0–9, Space, Enter | same | Shift (either) | SHIFT |
| Esc | **BREAK** | Home | **CLEAR** |
| ← ↑ → ↓ (cursor keys) | arrows | Backspace | ← |
| Caps Lock | SHIFT+0 (upper/lower case) | Shift+6 `^` | ↑ |
| `-` | `-` | `=` / Shift `+` | SHIFT+`-` / SHIFT+`;` |
| `;` / Shift `:` | `;` / `:` | `'` / Shift `@` (UK) | SHIFT+7 / `@` |
| `,` `.` `/` (+Shift) | same, `< > ?` | `#` / Shift `~` (UK) | SHIFT+3 / SHIFT+`@` |
| `[` / `]` | SHIFT+↓ / SHIFT+→ (XRoar's `[` `]`) | `\` (UK key left of Z) | SHIFT+CLEAR |
| Shift+digits | PC legends: `! " # $ % & * ( )` | keypad digits . + - * / Enter | same characters |
| **F1** | reboot into the Next (slot 1) | **F2** | VGA scandoubler on/off |
| **F4**, **F12** | Dragon reset | **F7** | scanline weight |
| **F10** | diagnostics screen on/off | **F9** | CPU debug monitor (M11): break in / go |

**Next membrane:**

| Next key | Dragon |
|---|---|
| letters, digits, SPACE, ENTER | same |
| CAPS SHIFT | SHIFT |
| SYMBOL SHIFT + key | that key's red legend if the Dragon has it: Z `:` C `?` V `/` B `*` N `,` M `.` J `-` K `+` L `=` H `^`(↑) O `;` P `"` R `<` T `>` I/2 `@` A `~` D `\` F/G `[` `]`, 1/3–9 `! # $ % & ' ( )` |
| cursor keys, DELETE | arrows, ← |
| BREAK | **BREAK** |
| EDIT | **CLEAR** |
| CAPS LOCK | SHIFT+0 |
| `;` `"` `,` `.` keys | same characters |
| NMI (multiface) button + 1 / 2 / 4 / 7 / 9 | F1 / F2 / F4 / F7 / F9 (the digit is not passed to the Dragon) |
| NMI held while the core starts (first 2 s), or NMI + D | diagnostics screen (NMI + D toggles it) |
| RESET button | short press: Dragon reset; held ≥ 1 s: reboot into the Next |
| EXTEND, GRAPH, TRUE/INV VIDEO, DRIVE button | unused |

## Joysticks

The official `md6_joystick_connector_x2` reads both ports (Atari or MD pads).
Next **left** connector → Dragon **right** joystick (port 0, fire = PA0, the
one most games use). Next right connector → Dragon left joystick (port 1,
fire = PA1). Directions put the axis at the extremes (XRoar 0 / 65535).
Centre is 32767, which is XRoar's "no joystick" value, so an unplugged port
reads as XRoar does. Fire = B, C or A.

## Audio

XRoar `sound.c` levels (measured on a Dragon, scaled so 4095 = 4.70 V):

* mux on: `source × gain[src][sbs] + offset[src][sbs]`, with sbs = SBS
  disabled / enabled-low / enabled-high, and DAC = PA7..2/63.
* mux off: with single-bit sound enabled, its offset (0 / 3.90 V); with it
  disabled, the bus keeps its last level.

The tape mux source is XRoar's idle 0.5 level. Cartridge and AY give 0.
The 12-bit result drives our first-order sigma-delta `sd_dac.v` (12 bits,
one output bit per clk_sys clk, reset to mid-scale; the same bit stream as
the XAPP154-style `dac.vhd` it replaced, checked by `sim/board make dac`), one
per jack channel (left also feeds the internal speaker). It also reaches HDMI
as `{0, level, 000}` (a non-negative signed sample, as the Next core does),
through a snapshot and toggle handshake at 55.5 kHz. HDMI audio follows
config byte +6. Left and right are equal except on the diagnostics screen,
which plays a square-wave test tone: **500 Hz left, 1000 Hz right**.

## Tape I/O (EAR / MIC)

* **EAR → `cas_in` (PIA1 PA0).** The official issue 5 top's conditioning
  (`zxnext_top_issue5.vhd`: `debounce` + `symmetric_relaxation`, by Alvin
  Albrecht, GPLv3), rewritten in Verilog: 2-FF synchroniser, pulses shorter
  than 2 samples at 1.78 MHz (~1.1 µs) rejected, and a level held for 64 ×
  18 µs = 1.15 ms relaxed to 0 (a Dragon's 1200/2400 Hz tones have half
  periods <= 0.42 ms, so only silence relaxes). `cas_in = !relaxed`, so an
  idle input gives `cas_in = 1`, XRoar's "no tape" level; the Dragon ROM's
  cycle timing does not depend on the polarity.
* **MIC ← DAC.** XRoar's tape output is the 6-bit DAC (PIA1 PA7..2); the MIC
  pin is one bit, so it carries DAC >= 32 (mid-scale), a square wave of the
  CSAVE sine.
* The motor relay (PIA1 CA2), EAR pin, conditioned EAR, `cas_in` and MIC are
  on the diagnostics screen. CAS files from the SD card (media menu) are
  played by the core's tape player (`rtl/cas_player.v`, see "Helper SoC");
  its level is ANDed with `cas_in`, so EAR and a CAS tape can't both drive
  PA0 at once in practice (EAR idles at 1).

## Diagnostics screen

A board-level status screen for hardware testing, independent of the
Dragon's own video: hold **NMI while the core starts** (any time in the
first 2 s after configuration), or press **NMI + D** or **F10** at any time
(they toggle it). It replaces the pixel stream before the line buffers, so it
appears on HDMI and VGA (31 or 15 kHz) in every build. The Dragon keeps
running but gets no keys. Layout (`tools/board/diag_gen.py`): 45 × 36 cells of
the MC6847's own 8×8 font, one font pixel = 2 ticks × 1 line (16×16 output
pixels per cell); header yellow, labels white, live hex values green, bits
green (0) / yellow (1). Contents:

* the build variant; colour bars of all 12 palette entries with their index
  (8 = BLACK is the background colour, 1 and 11 look the same);
* MMCM lock, video lock (genlock, or frame buffer valid) and its loss
  counter; input and output frame counters (both must count; in the
  fallback build OUT gains on IN by one frame every 34 s on a Dragon 64 and
  loses one every 3.1 s on a Dragon 32);
* loader: config block found, cartridge / DragonDOS / disk / tape flags,
  **CRC-32 of the ROM as loaded** (E3879310 = Dragon 32 BASIC) and of the
  16 KiB cartridge-port image (DragonDOS 1.0 mirrored twice = 6DB4B13A; a
  16 KiB cartridge = the CRC-32 of its file; 00000000 = nothing loaded), the
  config bytes (VGA 31 kHz, scanlines, HDMI sound);
* the raw Next membrane matrix (8 half-rows × 5 bits, key nearest the edge
  first), the 16 extended-key bits, the last 6 PS/2 bytes (E0/F0 included),
  both joysticks' 12 bits (MODE X Z Y START A C B U D L R);
* tape: EAR pin, conditioned EAR, `cas_in`, MIC, motor relay;
* buttons RESET, NMI, DRIVE; the test tone.

## Reset and reboot

* Power-on: clk_sys waits for both MMCMs to lock, then 255 clks. The core is
  held in reset while the loader runs and for 1023 clks after it, and (M5d)
  until the helper has read the ROM choice from the card and loaded it
  (`hold`, below): one cold start, already as the chosen machine/DOS (the
  start only moves later: ~34 ms in sim with the defaults, ~0.4 s with a
  ROM to load; the helper's cap is 1.5 s with a known firmware ROM). Release is
  synchronous; the first ce clk after release is tick 0 (core reset contract).
* Every cold reset (power-on, ROM reload, cartridge change) lasts >= 33 791
  clks and clears the Dragon's RAM to XRoar's power-on pattern
  (`dragon_core` `RAM_CLEAR`), as XRoar's hard reset (`ram_clear`): BASIC
  then cold-starts (the program is gone, a new DOS or cartridge initialises
  itself) and the bus trace from the reset equals XRoar's cold boot. In
  hardware this also replaces the BRAM's power-up zeros by that pattern.
* Dragon reset (RESET short press, F4, F12, NMI+4): the core's **warm reset**
  (`reset_warm`), i.e. XRoar's soft reset: CPU, both PIAs, the SAM and the
  VDG (`mc6847_reset`: the line restarts, so the picture loses sync for a
  frame, as a real Dragon whose SAM reset stops the VDG clock) are reset at
  the end of the current CPU cycle; RAM, ROMs, cartridge and the CART timer
  keep running, so BASIC warm-starts (program and variables kept). F4/F12 held keep the CPU in its reset sequence until released.
* Reboot into the Next: F1, NMI+1, or RESET held ≥ 1 s. The official
  `flashboot_256` issues ICAPE2 IPROG to flash slot 1 (the ZX Next core), as
  the Next core's own hard reset does.

## SRAM loading: what the firmware must put where

The Next firmware (tbblue `src/firmware/app/src/cores.c`, extra cores) reads
`machines/<core>/core.cfg` before it boots a core. It loads files into SRAM
in **16 KiB pages**: in config mode it maps nextreg 0x04 page P at Z80
0x0000–0x3FFF, and the Next core forms the SRAM byte address
**S = P × 16384 + offset** (`zxnext.vhd`: `sram_pre_A21_A13 = nr_04 & cpu_a(13)`).
The issue 5 top drives `ram_addr_o = S[21:1]`, with even S on D7:0 (LB) and
odd S on D15:8 (UB). `sram_ctl.v` uses the same mapping. The PCB's A10/A18
swap is in the wiring, and both cores drive the same pins, so it is invisible.

The firmware loads only the settings file and the config block, into pages
14–15 of the first 256 KiB block (the only one guaranteed to survive a core
reboot, see below): `config=14,0` and `resource=d32next.cfg,15` (romsimp,
21 Nov). The helper loads the ROMs named there from the boot card into
pages 12, 13 (and 15 for a Dragon 64, below).

**Home card and settings (romsimp, 21 Nov).** The boot card is a fixed chip
select: the Next's boot ROM and TBBLUE.FW only ever select the zxnext core's
logical SD0 (port 0xE7 = 0xFE, no fallback: boot ROM images of the MiSTer
port and ZEsarUX, fbelavenuto/TBBlue diskio.c, the 2.06H distro's
src/firmware), and the issue 5 core (3.02.03, "NR 0x0A bit 5 to swap sd0
and sd1") maps that to the KS3's CS1 (first hardware, ISSUES 2026-11-20;
the 3.02.03 source was not reachable to see the bit's reset value).
`fw/board_cfg.h`: FatFs volume 0 = CS1 = C:, volume 1 = CS0 = D:. Nothing is
searched: the family folder `0:/machines/dragon/` (CoCo `.../coco/`, also
the fb builds) holds the ROMs, d32next.cfg and d32mon.bin; D: is mounted
when the menu first opens (or a saved medium on it is opened). At start-up
the helper compares the config block's core path (+32, `"/MACHINES/<DIR>/"`,
case-insensitive, trailing `/` optional) with the family folder: equal ->
the settings text is the firmware's copy in page 15, else (an fb build,
whose core.cfg has no resource= line) it reads d32next.cfg from the family
folder. The text (up to 4 KiB, ending at the first byte that is not text)
is copied to the menu-entry area (0x039000) for media_init's two passes,
and page 15 is cleared as it is copied, so a shorter file next time ends
at a 0 (the firmware clears nothing after a resource). Writes go to the
family folder's d32next.cfg as before. The firmware stops with "ERROR" if a
resource file is missing (tbblue cores.c loadResource), so the package ships
a d32next.cfg with no ROMs chosen. Disks, tapes and cartridges are **not** firmware userfiles any
more (M5c): the helper SoC loads them from either SD card into the SRAM
regions below while the Dragon runs ("Helper SoC and OSD menu").

| page | content | core.cfg / owner | used by |
|---|---|---|---|
| 0–2 | tape recorder ring (48 KiB, 4-byte records) | helper (`fw/media.c`) | written by the core's recorder (`med_*`), drained by the helper (M5f) |
| 3 | recorder work area: CUE list (512 entries), pulse buffers | helper | `fw/caswr.c` |
| 4–11 | the .CAS file being recorded (≤ 128 KiB) | helper | `fw/caswr.c`, written back to the SD card |
| 12 | Dragon 32 ROM `d32.rom` (16 KiB, BASIC at $8000) | the helper (`rom=`) | the core's ROM port (read in place, M5h); loader CRC (STANDALONE: none, BRAM) |
| 13 | DragonDOS ROM `ddos10.rom` (8 KiB) | the helper (`dos=`) | the core's ROM port (mirrored) when no cartridge is loaded (`DOS_LOAD`); loader CRC |
| 14 | config block (256 B at offset 0); from 0x800 the helper's buffers (M5h: transfer buffer 2 KiB at 0x038800, menu entries at 0x039000-0x03BFFF) | `config=14,0`; helper (`fw/media.h`) | loader (power-on only); helper |
| 15 | at start-up `d32next.cfg` (`resource=d32next.cfg,15`; read and cleared by the helper before any ROM load), then the Dragon 64 IC18 ROM `d64_2.rom` (16 KiB, M6; IC17 `d64_1.rom` goes to page 12) | firmware, then the helper (`machine=d64`) | helper (`fw/main.c`); the core's ROM port (ROM 1, only once the helper has loaded it); loader CRC |
| 22–46 | tape image (.CAS) + its CUE table (M5g), ≤ 400 KiB | helper (`fw/media.c`) | the core's tape player (`med_*`) |
| 47 | cartridge image (16 KiB; 8 KiB images written twice) | helper | the core's ROM port (CART register); loader CRC |
| 48–71 | frame buffer (VIDEO_FB builds; the third buffer uses only 0x100000-0x111FFF) | ks3_board | video |
| 68–71 from 0x112000 | CPU debug monitor overlay `d32mon.bin` (56 KiB: code, data, bss; M11; snap2: from 0x112000, was 48 KiB from 0x114000; room: also the New disk / New tape form, `fw/newmedia.c`) | helper | the helper CPU (runs in place) |
| 52–55 from 0x0D2000, 60–63 from 0x0F2000 | snap2: frame buffers 0 and 1 use only lines 0–287 too: the monitor's symbol table (9 KiB at 0x0D2000), the snapshot work areas (`fw/snap.c`; snap3: all of 0x0F2000-0x0FFFFF, 56 KiB: file buffers, quick-save bitmap, the Load list) | helper | the overlay |
| 72–255 | drives 1–4: 46 pages (736 KiB) each from page 72 + 46 d | helper | the core's WD2797 (`med_*`), written back by the helper |

16–21 are left alone (firmware pages).

Config block (`cores.c`): +0 timing mode, **+1 scandoubler** (VGA 31/15 kHz),
+2 50/60 Hz (ignored: this is a PAL Dragon), +3 PS/2 mode (ignored: keyboard
on the PS/2 port), **+4 scanline weight**, +5 internal speaker (ignored),
**+6 HDMI sound**, +16+i "userfile i selected" (ignored), +32 core path
`"/MACHINES/<DIR>/"`. The loader takes the block as valid only if
+32..+41 reads `/MACHINES/`. Otherwise (e.g. the bitstream was loaded by
JTAG) it uses the defaults: scandoubler on, no scanlines, HDMI sound on. The
ROM page is copied regardless; if it holds no known ROM (e.g. a JTAG-loaded
core) the helper loads the ROMs from the SD card before the core starts.

**Page choices (M3 review decision).** The changelog (3.01.06) says only
*even multiples of 256 KiB* survive a core reboot (the HSWAPEN pin sits on an
SRAM address line); pages 16–31 are the first odd block and 16/18/21 are
firmware pages. So the ROMs and config stay in pages 12–14. Media don't need
to survive a reboot: the helper reloads them from the SD card (d32next.cfg).

**Media port.** `ks3_board` serves the core's `med_*` port (WD2797 and tape
player, arbitrated in the core) from SRAM **in every state, also while
loading** (the core reads disk headers at any time): a one-clk `med_req`
with `med_we`, `med_addr[21:0]` (SRAM byte address = medium base + offset,
added in the core) and `med_wdata` is latched, goes through the arbiter
(media first) and `sram_ctl` as a byte access, and is answered by a one-clk
`med_ack` with `med_rdata`, 4..13 clks later (one request at a time; < 64
required).

**ROM port (M5h).** In firmware builds (not STANDALONE) the core has no ROM
BRAM: it reads BASIC (page 12; Dragon 64 ROM 1: page 15) and the cartridge
(page 47 = CARTBASE, 16 KiB aligned) or DragonDOS (page 13, 8 KiB
mirrored) from SRAM in place, one byte per CPU cycle with S = 1-3
(`dragon_core` `xm_*`, XROM = 1). The request goes out in the clk after
`cycle_start` and is the arbiter's top priority: at most one access is in
flight before it, so the byte arrives <= 11 clks after `cycle_start`,
3 clks before the `e_fall` of the shortest (8-tick) cycle, whatever the
media, frame buffer and helper traffic (sim/board checks every read:
`rom port: ... 0 late`; `make fbrate` with the SAM at R1 and the frame
buffer). The loader still reads the pages at each load for ROMCRC/CARTCRC,
so the core starts at the same time as before. The helper rewrites a page
the core runs from only with the core paused (`fw/media.c` `core_stop`),
then reloads it (cold reset); an unchanged file (the firmware's own ROM)
is not rewritten. This frees the 12 RAMB36 of the ROM and cartridge BRAMs. The core's register port `mr_*` (per-medium CTRL/STAT/BASE/SIZE,
dirty bitmap) belongs to the helper.

**DragonDOS.** With `DOS_LOAD` (default in Vivado builds once the core has the
DragonDOS ports), when no cartridge is loaded the core reads page 13 as its
cartridge (8 KiB, mirrored at $E000 as on the real cartridge; STANDALONE:
the loader copies it into the core's cartridge BRAM) and the board sets
`cart_present`, `cart_dos` and no autorun. A
cartridge loaded from the menu replaces the DOS (the drives then look empty
to the core, as in XRoar); removing it brings the DOS back. "No DOS" (M5d,
`dos=none`): the loader leaves the cartridge port empty instead.

**Machine ROMs from the SD card (M5d).** The helper keeps the BASIC and DOS
ROM in pages 12/13 itself (`fw/media.c` "Machine ROMs"): files in
`0:/machines/dragon/`, chosen by `rom=` / `dos=` in d32next.cfg or the
menu. Board side (`ks3_board` loader, helper register ROM): after the
power-on load the core waits (`hold`) until the helper releases it, reloads
the ROMs (`rom_go`: BASIC from page 12, then DOS from page 13 unless
`rom_nodos`, or the ROM cartridge, with a cold reset), traps, or 2^27 clks
(4.7 s) pass, so a dead helper never stops a core that used to boot. The
loader's CRC-32s of what it copied (the diagnostics values) are readable
(ROMCRC, CARTCRC), so the helper can tell a known ROM already in the page
(SRAM kept over a core reboot) from none, and whether the files on the card
differ from it. The helper holds the core until it has read d32next.cfg:
nothing chosen with a known ROM in the page releases it at once; a choice
is loaded first and started by `rom_go` (one cold start), or released
without a reset if the pages already hold it. A known ROM in the page caps
the wait at 1.5 s after the helper starts (`fw/sd.c` HOLD_CAP, checked on
every SPI byte): a slow card starts that ROM and reloads later (one
restart, as before). With no ROM chosen and none known the core is
released running whatever is in the page, and the menu opens on the ROM
page (romsimp). The STANDALONE build has no hold and ignores the ROM choice.
**Dragon 64 (M6).** `machine=d64` (d32next.cfg, menu row "Machine") makes the
helper load `d64_1.rom` (IC17; `d64rom1=`, romsel) into page 12 and
`d64_2.rom` (IC18; `d64rom2=`) into page 15 and write ROM with bit 3 set along with the reload: the board's `m64`
(dragon_core `d64`) is set, the ROM step copies 32 KiB (page 12, then
ROM2_PAGE 15), ROMCRC is the CRC-32 of both, the cold reset lasts >= 66 559
clks (64K RAM clear); ROM bit 5 reads it back.  Power-on is always a Dragon 32
(the loader reads page 15 only with m64 set); a Dragon 64 choice is a reload, as a DOS
choice is.  STANDALONE: dragon_core D64 = 0.

**Cartridge.** `dragon_core` reads the cartridge (S=3, $C000–$FEFF, A13..0)
from page 47 through the ROM port (M5h; STANDALONE: its own 16 KiB BRAM).
The helper writes the image to page 47 and strobes the CART register: the
loader reads 16 KiB from there (CARTCRC; STANDALONE: copies them) while it
holds the core in reset, so a cartridge change is a cold reset, as in XRoar. It behaves as
XRoar's plain ROM cartridge: S=3 reads return the ROM, S=3 writes put the ROM
byte on the bus (unexpanded Dragon 32), P2/S=6 is not decoded and EXTMEM is
never asserted. `CART_AUTORUN = 1` (default): the CART line on PIA1 CB1
toggles as XRoar's autorun model does (every 100 ms of XRoar event time =
1 431 818 ticks from the cold reset), so autostart cartridges start; a
non-autostart cartridge can still be run with `EXEC 49152`.

**Tester (27 Oct):** the KS3 runs firmware 1.45, which supports multicore
on the KS3 (with larger bitstream slots). No JTAG is fitted on the test board,
so everything is installed through the firmware.

**Unknowns (need firmware or hardware).** The public firmware refuses
multicore on boards other than issue 2 (`cores.c`: "Only supported on issue
2!"). KS2 uses a forked firmware (QL core: 1.44db), and v1.46 is to rework
this. So which firmware runs the KS3, whether it accepts pages > 31, and the
bitstream file name it expects are all unconfirmed. Every firmware page
number is a `ks3_board` parameter (`ROM_PAGE`, `DOS_PAGE`, `CFG_PAGE`,
`CFG_OFFSET`, plus `CART_AUTORUN`); keep them in step with core.cfg. The
media regions are in `fw/media.c`.

## Helper SoC and OSD menu (M5a, M5c; docs/MEDIA.md)

`rtl/board/helper/helper.v` (instance `board/hlp`): PicoRV32 at clk_sys plus
peripherals; firmware in `fw/` (C, `make -C fw` -> `fw/helper_fw.hex`, which
is committed and read by `$readmemh`; build.tcl passes it as `D32_FW_HEX`).

* **CPU: RV32IC** (`COMPRESSED_ISA`, no MUL/DIV, no IRQ, no counters). The
  helper is I/O-bound (SPI bytes, FatFs bookkeeping); C saves ~25 % of code
  BRAM, and the few divides go to libgcc. M (PCPI mul + div) would add
  ~1k LUT for no visible gain. Illegal/misaligned accesses trap (halt).
* **Memory map**: BRAM `0x0000_0000` (`HELPER_KB`, 40 KiB = 10 RAMB36 since
  M5h, code + data + stack; pkg2: ten explicit 1K x 32 banks, as Vivado made
  16 RAMB36 of one 10K-word array; `FW_HEX_bb.hex` per bank, split from
  `fw/helper_fw.hex` by build.tcl / sim/board); registers `0x1000_0000` (console, timer = clk counter, SPI
  data/control, key FIFO, menu, pause, cartridge, reboot, test); OSD buffer
  `0x2000_0000`; dragon_core media register port `0x3000_0000` (word i =
  `mr_addr` i); SRAM window `0x4000_0000` (4 MiB, byte address, through the
  arbiter). Details in the header of helper.v and `fw/hw.h`.
* **SRAM**: arbiter client 4, lowest priority (loader, media, frame-buffer
  write, frame-buffer read first), so a media request still waits at most one
  other access. A word load is two 16-bit SRAM reads, stores follow the byte
  strobes. Nothing in M5a's firmware uses SRAM except the window test.
* **SD**: SPI mode 0 master, SCLK half period = (div + 1) clks (firmware: 395
  kHz init, 7.1 MHz after; div 0 = 14.2 MHz), MISO sampled at the rising
  edge straight from the pin, CS0/CS1 from SPICTL. Reading the data register
  stalls the CPU until the byte is done. Pins `sd_*` of ks3_top are now
  driven (false paths in ks3_timing.xdc). Volume/CS/label table:
  `fw/board_cfg.h` (volume 0 = CS1 = "C: boot card", volume 1 = CS0 = "D:
  other card"; romsimp, above).
* **Keys**: **F11** or **NMI + M** toggles the menu (M is masked from the
  Dragon while NMI is held). While open: the OSD is shown, the Dragon gets no
  keys, `pause` is requested, and a 16-entry FIFO queues raw PS/2 bytes and
  membrane key press/release events (mem_eff index) for the firmware.
* **Pause** (`pause` = menu | PAUSE register): `ks3_board` raises the core's
  `pause` (ce gated in the whole machine) at the next tick and keeps the
  video going by itself: its write side runs on at the Dragon's cadence
  (912 ticks x 312 lines, `e_ls`/`e_fs`) with the border colour of the last
  frame and the OSD on top, so the picture holds steady and genlock (or the
  frame buffer) never sees a gap; the menu is opaque and covers the active
  area. When the request ends, the core resumes only once this stream is
  back at the position where it paused (a whole number of frames, <= 20 ms
  later), so the stream it continues is seamless. PAUSE bit 1 reads back
  whether the core is paused.
* **Core media registers** (`0x3000_0000`): a bridge to dragon_core's
  `mr_*` port (map and insert/eject semantics in the dragon_core.v header):
  the CPU waits for `mr_ack` (2 clks for a register, <= 6 for the dirty
  bitmap; an unanswered address reads 0 after 15). `ks3_board` snoops CTRL
  for the diagnostics screen (`DRIVES`, `TAPE`).
* **Cartridge** (CART, CARTBASE): W CART [0] = 1 starts a change: [1] = 1 a
  ROM cartridge, 16 KiB from SRAM at CARTBASE, 0 = none (DragonDOS where
  built in); the loader copies it and cold-resets the core; R [0] = loader
  busy.
* **ROMs** (M5d; ROM, ROMCRC, CARTCRC): R ROM [0] the core waits for the
  helper (power-on hold), [1] loader busy, [2] STANDALONE, [3] DragonDOS
  built in, [4] no DOS; W [0] = 1 release, [1] = 1 reload the ROM pages
  (then the DOS page unless [2] = 1, or the ROM cartridge) and cold-reset the
  core (also releases it). ROMCRC / CARTCRC: CRC-32 of the BASIC ROM / the
  16 KiB cartridge port image as last loaded (the diagnostics values).
* **Reboot to the Next** (F1, NMI+1, RESET held): the board raises REBOOT
  [0]; the firmware writes back dirty disk sectors, then writes REBOOT = 1
  and the board reboots. Without an answer the board reboots after 2^28
  clks (9.4 s) anyway.
* **OSD**: 40 x 24 cells, 16 bits each (char, inverse, fg, bg; bg 15 =
  transparent), one RAMB18, dual port. Overlay in ks3_board like the
  diagnostics screen, before the line buffers (so HDMI, VGA 31/15 kHz and the
  frame buffer all show it): one font pixel = 2 ticks x 1 input line (16 x 16
  output px per cell), centred (output 80..719 x 96..479). Font: ASCII from
  the MC6847T1 set (upper and lower case), generated with the diagnostics
  font by `tools/board/diag_gen.py` into `rtl/board/helper/osd_font.v`
  (RAMB18). Diagnostics screen wins over the OSD.
* **Firmware**: `crt0.S`, `link.ld`, `sd.c` (CMD0/8/55+41/58/16/17/24,
  SDSC byte and SDHC block addressing), `diskio.c` (FatFs glue, two
  volumes), `blockdev.h` (narrow open/read/write/size/list back-end
  interface; `blockdev_fatfs.c`; `blockdev_stub.c` if `fw/fatfs/` is empty),
  `osd.c`, `menu.c` (main screen + browser, below), `media.c` (media
  manager, below), `main.c` (mount, remount, key decoding, test hooks, main
  loop: write-back poll, menu).
* **Menu** (`fw/menu.c`): the main screen lists `Drive 1`..`Drive 4`,
  `Tape`, `Cart` with their files (`RO` = never written back), `Rewind
  tape`, `New disk`, `Record` (M5f: the .CAS being recorded to) and `New
  tape`; Enter on a slot opens the browser (card list -> directories/files,
  dirs first, sorted; up/down/page, enter, back; starts on the external card,
  then where it was), Enter on a file mounts it on the slot; Back on a slot
  ejects it; Esc / F11 closes. Results show on row 22. **ROMs** (M5d): the
  BASIC and DOS ROM in use (a short summary); Enter opens the **ROM page**
  (romsel, 14 Nov): three lines with the chosen files, Dragon `Dragon 32`
  (16 KiB, `rom=`, makes the machine a Dragon 32), `Dragon 64` (IC17 + IC18,
  16 KiB each, `d64rom1=` / `d64rom2=`, makes it a Dragon 64), `DOS ROM`
  (8 KiB, `dos=`); CoCo `Color BASIC` (`rom=`), `Ext. BASIC` (`ext=`), `DOS
  ROM` (`dos=`), 8 KiB each. Enter on a line lists (DOS: `none` and) the
  files of that size in the family's ROM
  directory; Enter on one saves it in d32next.cfg, reloads the ROMs with a
  cold reset and returns to the page; Back returns to the main screen. The
  IC18 file is the chosen IC17 name with its last `1` made `2` (`d64_1.rom`
  -> `d64_2.rom`, `ED64_1.ROM` -> `ED64_2.ROM`; a name without a `1` has no
  partner: "missing", the Dragon stays a Dragon 32; another pair can be set
  by hand in d32next.cfg). Names are the card's 8.3 names: a bare name in the
  family folder, "/SFN/SFN" elsewhere on C:, "1:/SFN/SFN" on D: (shown as
  "D:<name>"). There are no default names (romsimp): blank = not chosen. Row
  21 shows the ROM status (not chosen / missing / wrong size / unknown CRC);
  with no usable BASIC ROM the menu opens by itself on the ROM page with
  "Choose your ROM files". **New blank disk**
  (M5e): a form (name typed A-Z/0-9 on PS/2 or the membrane, Back deletes;
  Enter cycles tracks 40/80, sides 1/2, drive 1-4; Create) writes
  `<NAME>.VDK` (XRoar's VDK header, all data 0) to the external card's root
  and mounts it.  **New tape** (M5f): the same form with the name only;
  creates an empty `<NAME>.CAS` in the external card's root and records to
  it.  Enter on `Record` picks an existing .CAS instead (XRoar's rules: a
  file with a CUE trailer is appended to, a plain CAS is zeroed at the first
  sample); Back stops recording and writes the file back.
* **Media manager** (`fw/media.c`): images are loaded whole into SRAM
  (regions in "SRAM loading"). Disks: VDK (`dk` header; its write-protect
  flag is honoured) or JVC/raw (header = size % 128 <= 4 bytes, whole
  256-byte sectors after it); anything else, or larger than the 736 KiB
  slot, is refused with a message. The rest of the slot is zeroed (a format
  may grow the image into it: dragon_core GEOM, M5e). Insert: eject
  the old image (write-back first; CTRL present 0, STAT clears), copy the
  file, clear the slot's dirty bits, BASE/SIZE, CTRL present (+ write protect
  for a read-only file or VDK flag), wait for STAT inserted or not loadable
  (100 ms; without DragonDOS the drive stays set but the core sees no disk).
  Tapes (.CAS, <= 400 KiB): a CUE trailer (XRoar's, or one we recorded) is
  parsed at mount into a table after the image (M5g, `fw/caswr.c cw_table`,
  CUE register; cas_player.v), so the tape plays with XRoar's silences and
  bit timing; present 0 -> 1 rewinds in the core, but the core
  only sees a change at a tick, so after an eject while paused the
  re-insertion (swap, `Rewind tape`) waits until the core has run again
  (when the menu closes). Cartridges: 8 KiB (written twice) or 16 KiB, then
  the CART register (reset); Back = none (DragonDOS), reset. A disk swap
  while paused is seen by the FDC as the new disk at the next tick.
* **Write-back**: every 50 ms the firmware reads the dirty-bitmap words of
  each writable mounted drive; when they have not changed for 2 s, or before
  an eject / swap / reboot to the Next, it clears the set bits (W1C) and then
  writes those 256-byte blocks (runs of up to 16, clipped to the image) to
  the image file at offset (address - base). Clearing first means a write
  during the flush is caught next time. Read-only files and write-protected
  VDKs are never written. An image a format grew (GEOM grown) is written
  back whole instead, as XRoar saves it (new header and geometry, side 1
  from the split layout; docs/ISSUES.md M5e).
* **Tape recording** (M5f): the file is loaded whole into pages 4–11 and
  opened for writing as XRoar does (`fw/caswr.c`, a port of XRoar's
  tape_cas.c writer); the core's recorder is armed (CTRL [5], ring
  RBASE/RSIZE/RWP/RRP, dragon_core.v header) and writes pulse records into
  the ring, which the firmware drains every 50 ms into caswr.c.  Write-back
  of the changed part (the whole file, re-created, after a zeroing) 2 s
  after the last record with the motor off, before an eject (which first
  disarms with the core paused: XRoar's tape_close_writing) and before a
  reboot to the Next.  Read-only files and a file mounted on the Tape slot
  are refused; data beyond 128 KiB or a ring overrun is reported ("Recording:
  data lost").
* **Persistence**: `0:/machines/dragon/d32next.cfg` (`BOARD_CFG_PATH`, the
  internal card) holds `rom=<file>` and `dos=<file>|none` (M5d, read first;
  romsel: Dragon `d64rom1=` / `d64rom2=`, CoCo `ext=`:
  the ROMs before the media) and one line per slot, `drive1=<path>|<name>` ...
  `tape=`, `cart=`, `record=` (empty = none), rewritten after each mount / eject; at
  start-up every listed medium is mounted again (a cartridge resets the
  Dragon once more). The tape position is not kept (the core does not
  report it).
* **FatFs R0.16** (ChaN; licence `fw/fatfs/LICENSE.txt`), vendored unmodified
  in `fw/fatfs/` except `ffconf.h`: FAT12/16/32, LFN (static buffer, code
  page 437), read/write, 2 volumes, no RTC (timestamps 27 Oct 2026). No exFAT:
  it adds 4.8 KiB code + 0.6 KiB data and then no longer fits 32 KiB (the
  Next's cards are FAT anyway). Firmware (M5c): 21.0 KiB code, 16.7 KiB
  data/bss (FatFs, 4 KiB transfer buffer, slot table), ~9.4 KiB left for the
  stack, so `HELPER_KB = 48` (12 RAMB36; fw/Makefile `MEM_KB`).  M5f: 29.0 KiB
  code + data, 16.2 KiB bss, 3.5 KiB stack (M6: text 32 588, data 76, bss 11 376,
  stack 5 112 B with the transfer buffer cut to 2 KiB; link.ld asserts >= 3 KiB; the
  deepest call chains use < 1 KiB); the recorder's large buffers live in
  SRAM page 3, its float arithmetic is integer code (no soft-float).
  **M5h: `HELPER_KB = 40`** (-2 RAMB36): `-flto -msave-restore` (text 32 768 ->
  29 858 B), the menu's entry list (5 KiB, sorted through a 96-byte index)
  and the 2 KiB transfer buffer in SRAM page 14 (`fw/media.h`; disk, tape and
  cartridge images are read from the card straight into their SRAM slots):
  text 29 858, data 76, bss 4 436, **stack 6 588 B** (link.ld now asserts
  >= 6 KiB).  crt0.S paints the stack area at start-up and sim/board prints
  its high-water mark at the end of every run (`helper: stack high-water`):
  see docs/progress/m5h.md for e2e/rec/roms.
  M5d: 31.0 KiB code + data, 13.1 KiB bss, 4.0 KiB stack: FatFs
  `FF_FS_TINY` (the files share the volume's sector buffer: -1 KiB) and
  d32next.cfg read a line at a time (-1 KiB) pay for the ROM code.

## CPU turbo (M10.2)

The helper menu's last row, **Turbo**, cycles 1x / 2x / 4x / 8x / 16x (0.9 /
1.8 / 3.6 / 7.1 / 14.2 MHz). The setting is the helper's TURBO register
(0x3C, `fw/hw.h` `HW_TURBO`), saved as `turbo=N` in the family's
`d32next.cfg` and restored at power-on, and it drives `dragon_core`'s
`turbo` input directly (no reset). Only the CPU is faster: the SAM, VDG,
PIAs, FDC and tape keep 1x time, so the picture, the 50 Hz IRQ, TIMER,
and disk and tape timing are unchanged. The core drops to 1x by itself
while the cassette motor runs or the FDC is busy (RS-DOS: also while its
HALT is armed), and during a warm reset. Software timing loops (SOUND,
PLAY, timed loaders, games without a VSYNC wait) run fast, as with the
Next's own turbo.

* **How** (`dragon_core.v` "CPU turbo", design in
  docs/investigations/speed.md): RAM, BASIC ROM and cartridge reads and
  RAM writes are done by the glue at the CPU's own strobes, 16 >> turbo
  ticks apart, with the SAM's address translation of the CPU address (a
  second decoder in `sam6883`). Everything else (PIA, FDC, SAM registers)
  takes the next whole SAM cycle, as at 1x. Writes to $FF00-$FFDF (not
  the SAM's P/R/M/TY bits) are posted: up to 4 in a queue (M10.2c), the
  CPU goes on while they wait for their SAM cycles; any later I/O access
  waits for the queue to drain, so the devices see the CPU's order.
* **ROM cache** (firmware builds: the ROMs are read from SRAM, which is too
  slow for a 2-clk bus cycle): 32 K x 9 bits of BRAM (8 RAMB36), indexed by
  CPU address $8000 + A14..0, filled by every ROM/cartridge read of a 1x
  (or slow turbo) cycle, cleared during a cold reset; the Dragon 64's ROM 1
  is not cached (its reads take SAM cycles). Standalone builds read their
  BRAM ROMs directly.
* **1x**: with turbo = 0 the CPU strobe is the SAM's `e_fall`, every new
  path selects the 1x signal and every gate runs that way; switching on
  and off happens only at SAM cycle boundaries, so a SAM cycle is never
  shortened.
* **Debug monitor**: stops in turbo at an instruction boundary as at 1x.
  TICK stays machine time (crystal ticks); CYC counts CPU bus cycles, so in
  turbo it runs up to 16 times faster than the SAM's cycles.
* **Timing**: every turbo flop loads only in ce clks, so the multicycle set
  is unchanged. The SAM's address input selects the CPU address only at
  1x; in turbo a waiting access reaches it from registers (`tq_a`), so the
  CPU -> SAM and ROM-cache -> SAM paths gain no depth (yosys: CPU -> RAM
  address 44.25 levels, 43.75 before; CPU -> `sam.b15` 80.75, multicycle).
* **M10.2b** (`D32_DEAD1=1`): a $FFFF read (the 6809's dead/VMA cycles)
  is answered from a register holding the vector byte, 1 clk after the
  previous strobe; memory cycles keep their (32 >> turbo) clks. The CPU
  then changes in clks without ce, so it, `tclk`, `fq`, the posted-write
  buffer, `dbus` and the debug window flops leave the multicycle set; the
  CPU -> SAM paths through `a_bus`/`rnw_bus` (kept nets) keep 2 clks (at 1x
  the CPU changes only on ce edges; in turbo `a_bus` never selects the
  CPU), and the posted-write buffer reaches the SAM through ce copies
  (`pq_*`). New single-cycle path: CPU / debug window -> breakpoint hit ->
  `cep` -> SAM register-write cone, yosys 53 levels (the `pause` -> `cep` ->
  cone path, single-cycle and met today, is 45.5).  These overrides are
  `rtl/board/ks3_dead1.xdc`, read by build.tcl only for a D32_DEAD1 build
  (earlier a cell-name test, then a Tcl variable in the xdc: neither
  applied in Vivado).  The SAM's
  register-write decode takes `a_sel`/`rnw_sel` (kept nets, in the same
  2-clk exception as `a_bus`/`rnw_bus`).
* **Fast disk** (M10.3): the menu row after MMU toggles fast media (helper
  TURBO bit 3, saved as `fastdisk=`). With turbo on, the FDC finds a read
  or write sector's sector without waiting for the disk to turn (wd2797.v
  "fast media"); at 1x it has no effect.

## CPU debug monitor (M11)

A machine-code monitor on the OSD over the stopped Dragon (or CoCo):
registers, memory, a 6809 disassembler with XRoar's mnemonics and a line
assembler, 8 breakpoints, 4 read/write watchpoints, step / next / until /
finish / go, frame and tick steps, a 512-instruction trace ring, symbols,
an I/O view, the text screen, and memory blocks saved to / loaded from
either SD card. Design and rationale: docs/investigations/debug-monitor.md
(phases 1, 2 and 2b are built: 2b = the 80-column OSD, the FB frozen frame
and the `e` editor screen; the Pi server is phase 3).

* **Core**: the debug unit in `dragon_core` (`DEBUG = 1`, register map in
  its header, "DEBUG") stops the **whole machine** through `cep`, exactly at
  XRoar's `instruction_hook` point: mc6809i's `BOUNDARY` (FETCH_I1 fetching
  an opcode, interrupt check passed), in the first tick after the e_fall
  that ended the previous instruction, before the SAM starts the opcode
  fetch. From the Dragon's view time stops, as with the menu's pause: the
  bus trace is the unstopped one with the stopped clks removed (sim/system
  `make dbg*`). Registers are read from mc6809i's `RegData` and written
  through a write port only while stopped at a boundary; RAM through a
  window on port A (only while stopped); ROM and cartridge bytes are read
  and written (live patches) in SRAM; I/O comes from side-effect-free
  shadows, so a monitor read never clears a PIA flag. With nothing armed
  the unit is idle: `cep`, the CPU and the RAM port are unchanged (every
  gate runs with it built in). **Watchpoints** (phase 2) compare every CPU
  cycle (dead $FFFF cycles too) against 4 ranges and stop at the next
  boundary, latching the first hit; the **trace ring** (one RAMB18, 512 x
  32) takes {PC, cycles since the last entry, vector fetched} at every
  boundary (sim/system `dbgwp`, `dbghist`: = XRoar's watchpoint check and
  hooks). The flops loaded at the CPU strobe are in ks3_dead1.xdc's set.
* **Snapshots, phase 1** (snap1; docs/investigations/snapshots.md): the
  core's device state (CPU, SAM, both PIAs, VDG, FDC, tape player, MMU
  registers, cartridge timer, sound, ACIA, TICK: 1,824 bits) is one **state
  chain** that moves only while the machine is stopped by **SNAP** (DCTL
  reason 9, armed by SCTL 0x0C4 [2]) at a snap-safe boundary (1x, vertical
  blank, FDC quiet, tape motor off, no warm reset, recorder disarmed, Becker
  queues empty). SCTL [0] shifts it 32 bits through SDATA 0x0C5, [1] with
  rotate (a read: the bits re-enter, the machine is unchanged). It shifts in
  ce clks only and after the media port is idle, so its flops stay in the
  multicycle set and no answer arrives mid-shift. With SNAP not armed
  nothing differs. The RAM goes through RADDR/RDATA as for the monitor, the
  MMU RAM through the helper's SRAM window. `tools/snap/chain.py` checks
  that every flop is chained or listed as `SNAP-SKIP` with a reason, and
  writes the layout (`tools/snap/snap_layout.h`: field name, id, offset,
  width; dragon_core's SNAP_LEN/SNAP_ID); `tools/snap/snapfile.h` is the
  `.D32S` chunk code (named CORE fields) the tb uses and phase 2's firmware
  will. sim/system `snap` / `snap-short`: save at random ticks, load into a
  fresh run, continue = the uninterrupted run (bus, frames, events, RAM),
  plus mutants. The helper's MENU register has the quick keys already:
  [3] **F5 / NMI+5** (quick save), [4] **F6 / NMI+6** (quick load), set by
  the press edge whether the menu is open or not, write 1 to clear. Phase 2
  (the Snapshots page, slots, files) is firmware only.
* **Board**: `dbg_stop` is high in the first held ce clk already; `c_stop =
  c_pause | dbg_stop` takes over the write-side stream there, `c_pause` is
  set with the core's last written position and released by the usual
  alignment rule after GO, so a stop and a resume are seamless (genlock /
  frame buffer never see a gap; one alignment, <= 20 ms, per go / step). A
  debug stop does not wait for `fs_seen` (a breakpoint at the first
  instruction, tick 64, works). **Known limitation:** such a stop before the
  first frame since a cold reset runs the stream from the write side's stale
  position (frozen through the reset), so the output relocks to it, and once
  more at the core's first frame after go: one extra picture roll at boot
  (sim/board allows exactly that relock and says so, and does not compare
  the frames just after that resume: depending on where the stale position
  meets the core's first frame, the output relocks or shows one mixed
  frame; phase 2's firmware timing gave the latter). Fix to consider: keep
  the write-side counters running while the core produces no pixels after
  a cold reset, so the stream stays in phase.
* **Helper**: MENU [1] is set by **F9 / NMI+9** (press edge), [2] "no
  pause": with [0] the OSD and keys go to the helper but the board does not
  pause (the debug unit holds the core, and a step can run it while the
  keys stay with the monitor). OSD (0x44, phase 2b): [0] **80 columns**
  (two characters a cell word, one font pixel per tick, colours [11:8] /
  [15:12] for all; tied to 0 in VIDEO_FB builds, whose frame buffer keeps
  one colour per 2 ticks), [1] **frozen frame**; both clear when the menu
  closes.
* **Frame buffer while stopped** (VIDEO_FB, phase 2b): nothing rotates
  while `c_stop`; L keeps the last machine frame, W the interrupted one,
  and the replacement stream (border + OSD) is written to the third buffer
  P, which the output shows (OSD [1]: L, the frozen frame). The resume
  continues W, so no frame is lost or mixed (the F11 pause too). Logic:
  clk_sys only (writer FIFO data / buffer select, rotation enable, the
  reader's buffer choice at a frame start), not in clk_pix nor the core.
* **Firmware**: the monitor is an overlay, `fw/d32mon.bin` (~29 KiB, +12 KiB bss),
  linked at SRAM 0x112000 (snap2; was 0x114000) (`fw/mon.ld`, `fw/mon.h`) and loaded at start-up
  from `0:/machines/<dragon|coco>/d32mon.bin` (the SD package has it); the
  resident firmware (BRAM) gets only the loader and the hook (~0.5 KiB)
  and refuses an overlay of another build (`build_id.h`). It runs in place
  from SRAM (~2 MIPS). The monitor code (`fw/mon.c`) works only through
  `struct dbg_ops` (`fw/dbg.h`; `fw/dbg_hw.c` over the core's registers),
  so a Pi client can reuse it; `fw/dis6809.c` is a compressed port of XRoar's
  `mc6809_trace.c` table (`tools/helper/distab.py`), and its `asm6809()`
  assembles one line by scanning the same table (sim/system `asmtest.c`:
  the round trip over every opcode and mode, = lwasm's bytes).

**Use.** F9 (or NMI + 9) stops the machine at the next instruction and opens
the monitor; F9 again (or `g`) resumes. A breakpoint hit opens it too.
Screen: status (reason, tick, cycles of the last run), registers, 11 lines
of disassembly (`>` = PC, `*` = breakpoint), 5 lines of memory (8 bytes +
ASCII), the command line and a message line. `cols 80`: registers in one
row, 18 lines of disassembly beside 18 of memory (not in VIDEO_FB builds).

| command | function |
|---|---|
| `r [reg=v ...]` | show / set registers (`x y u s pc dp a b d cc`; `cc=EFHINZVC` as 8 letters or dots) |
| `m a [= b b "text"]` | memory pane at a / write bytes |
| `e a` | memory editor: 21 rows of 8 (80 columns: 16) bytes, hex + ASCII; cursor keys, PgUp/PgDn (TRUE/INV VIDEO), Tab (EXTEND) = the other column; writes at once; Esc / Enter ends |
| `cols 40\|80` | OSD width (kept until power-off) |
| `f s e b..`, `mv s e d`, `fd s e b..`, `cmp s e d` | fill, move (overlap-safe), find, compare |
| `d [a]` | disassemble from a (PC); with symbols: label rows, operand names |
| `a a` | line assembler at a (asm6809 / lwasm syntax: decimal, `$` hex, `<` `>`; `fcb fdb fcc`); an empty line ends |
| `b [a]`, `bc n\|*`, `bd n`, `be n` | breakpoints: list / set, clear, disable, enable |
| `w s [e] [r\|w\|rw]`, `wc n\|*` | watchpoints: list / set (stop after the access), clear |
| `s [n]`, `n`, `u a`, `fin`, `g [a]` | step n, next (over JSR/BSR/LBSR/SWIx), until, finish, go |
| `fr [n]`, `tk t` | run n frames, run to tick t (XRoar's tick numbers) |
| `hist [n]` | the last n instructions (trace ring): PC, cycles, disassembly, interrupts |
| `sym "f"` | symbols from a file (`NAME EQU $1234`: asm6809 `-s`, lwasm `--symbol-dump`) |
| `io`, `scr`, `v` | I/O registers (no side effects), the Dragon's text screen, hide the OSD (VIDEO_FB: shows the frozen frame) |
| `save "f" s e [x] [raw\|bin\|s19\|cas]`, `load "f" [a]` | memory to / from a file (volume 1, the external card, unless `0:/...`): raw; BIN = DragonDOS (CoCo: DECB); Motorola S19; CAS for CLOADM |
| `?` | help |

Numbers are hex (`$` hex, `%` binary, `#` decimal); registers `x y u s pc dp`
(and `.a .b .d .cc`), symbols, `[e]` = the word at e, `+ -`. Enter on an empty line
repeats `s`, `n`, `d`, `m`. Esc clears the line, Up recalls the last one,
F11 opens the media menu (and returns). PS/2 keys use the US layout; on the
membrane, SYMBOL SHIFT gives the red legends (`" : ; , . / ? = + - * < >`
...), CAPS + 0 = delete. On `g` the monitor waits until all keys are up, so
the Dragon never sees the Enter.

## Becker port and Pi UART (P1/P2, 17 Nov; in development)

DriveWire to the accelerator Pi (plan and as-built notes:
docs/investigations/pi-storage-network.md).

* **Core** (`dragon_core` input `becker`): XRoar's Becker port on the DOS
  cartridge (DragonDOS $FF49 status / $FF4A data with the A3 = 1 mirrors;
  RS-DOS $FF41/$FF42, A3 = 0); two 1 KiB byte queues in one RAMB18; the
  latch then decodes A1..0 = 0 only, as XRoar. Off (the default) = the
  machine exactly as before.
* **Helper**: register BECKER (0x50): [0] on, [3:1] UART rate (0..6 =
  115200, 230400, 460800, 921600, 1M, 1.5M, 2M; power-on 921600 off). Menu
  row "Becker" off / Pi (`becker=` in d32next.cfg), at once, no reset.
* **Pi UART** (`ks3_board` "Pi UART"): 8N1 on the Pi header, while on:
  `accel_io[14]` in (Pi GPIO 14 TXD0), `accel_io[15]` out (GPIO 15 RXD0),
  `accel_io[16]` out = our RTS (the Pi's CTS0, GPIO 16: high while the
  receive queue has < 16 bytes free), `accel_io[17]` in = our CTS (the Pi's
  RTS0, GPIO 17; undriven it reads low = go, the Pi's default pull-down).
  Off: every Pi pin released (Z), as before. Fractional bit timing (24-bit
  accumulator per direction, rate / clk_sys of the running machine clock),
  sampling at bit middles; a byte with a bad start or stop bit is dropped.
  The Pi's PL011 must use the same rate with CTS/RTS on (`stty crtscts`),
  or with flow control off if the server never sends faster than the core
  takes (DriveWire never has more than 263 bytes in flight).
* **Tests**: `sim/system make becker` (decode = XRoar bus trace; NitrOS-9
  over DriveWire, Dragon 64 and CoCo, transactions and x0 = XRoar's),
  `sim/board make becker` (the same D64 boot through the menu setting, the
  UART at 921600 against a PL011 model at 923077 baud and our DriveWire
  server, tools/dw/dwserver.h).

## Build and install

1. **Bitstream** (Vivado 2023.1 or later, free edition; part xc7a35tcsg324-2):
   ```
   cd D32Next
   vivado -mode batch -source tools/vivado/build.tcl
   D32_FB=1 vivado -mode batch -source tools/vivado/build.tcl          # HDMI fallback
   D32_ROM=$HOME/roms/d32.rom D32_DOS=$HOME/roms/ddos10.rom \
     vivado -mode batch -source tools/vivado/build.tcl                 # standalone (private!)
   ```
   Output: `build/ks3[-fb][-sa]/ks3_top.bit` (see Build variants). Reports are in the same directory
   (`timing.rpt`, `utilization.rpt`, `clock_interaction.rpt`, `drc.rpt`,
   `check_timing.rpt`, `power.rpt`: see Power estimate below).
   The script prints WNS/WHS at the end. Implementation directives mirror the
   official Performance_ExploreWithRemap strategy. Bitstream options (SPI ×4,
   32-bit address, 40 MHz, fall edge, no fallback) come from `ks3.xdc`.
2. **SD card:** `tools/next/package.sh build/ks3/ks3_top.bit <romdir> <outdir>`
   makes `<outdir>/machines/dragon/` with:
   * the bitstream with a short .bit header as `core3.bit` (System/Next 26.11 firmware picks the file
     by board: issue 2/3 `core.bit`, issue 4 `core2.bit`, issue 5 `core3.bit`,
     and refuses a bitstream for another FPGA). Only `core3.bit` (user, 21
     Nov): no `core.bit` and no `core2.bit`, so an issue 2/3 or issue 4
     board running older or newer firmware is never offered a KS3 bitstream;
     package.sh fails if either is in a core folder.
     The header (KS3 first hardware, ISSUES 2026-11-20): Vivado 2026.1's
     field a ("ks3_top;UserID=...;Version=...;SW_CRC=...;SW_HDR_SHA256=...")
     puts the sync word at byte 502, which the Next firmware does not take,
     and the firmware files a flashed core under the design name in field a.
     package.sh rewrites field a to `d32_<dir>;UserID=0XFFFFFFFF`
     (d32_dragon, d32_dragonfb, d32_coco, d32_cocofb: never rename them),
     keeps Vivado's part/date/time fields and the configuration data byte for
     byte (sync word at ~395), and fails if any core in the package has the
     sync word past byte 512, a missing or duplicate name, or changed data;
   * `tools/next/core.cfg`, `d32next.cfg` (the ROM names when the package
     has the ROMs, else none chosen; only in the family folder: the fb
     folders get neither it nor the resource= line), a `README.txt`;
   * `d32.rom` (16 KiB, CRC-32 E3879310) and `ddos10.rom` (8 KiB, B44536F6)
     from `<romdir>` (`roms/` is not in git; sizes and CRCs are checked), and
     `ddos12a.rom` (D4041F0A) if it is there;
   * `carts/`, `disks/`, `tapes/` with our test media: `TESTAUTO.ROM`,
     `TESTEXEC.ROM`, `TEST.DSK`, `TEST.CAS` (docs/TESTPLAN.md). Any
     directory on either card works: the media menu browses both.
   Copy `<outdir>/machines` to the card's root.
3. **Flash and run:** hold **C** during a hard reset (F1) to enter the
   firmware's extra-cores menu. Pick a slot 8–31, press SPACE to choose
   "Dragon 32" and flash it, then ENTER to run. The firmware loads `d32next.cfg`
   into page 15 (the core's helper then loads the ROMs from the card),
   writes the config page and reboots into the core
   (core.cfg has no userfiles: media come from the core's menu, F11). From
   NextBASIC, `.CORE DRAGON` starts it.
4. **Back to the Next:** F1, NMI+1, or hold RESET for a second (pending disk
   writes are saved to the card first).

For bench testing without the firmware, load `ks3_top.bit` over JTAG.
The helper then reads d32next.cfg from C:'s machines/dragon/ (no config
block: not the family folder) and loads the ROMs named there, or the ROM
left in SRAM page 12 by an earlier launch is used when none is chosen
(pages 0–15 survive a core reboot); or use a standalone build.

### Power estimate

The RC1 Dragon build's own post_route.dcp (build.tcl flow; the user's
report_power, 20 Nov): **Total On-Chip Power 0.769 W** (dynamic 0.694 W,
static 0.075 W), junction 28.7 C at Vivado's default environment (25 C
ambient, theta-JA 4.8 C/W: a medium heat sink and 250 LFM airflow; the KS3
has neither, so expect roughly 10-15 C more), confidence Low (vectorless).
By component: MMCM 0.483 W (four MMCMs), I/O 0.149 W, BRAM 0.031 W, clocks
0.012 W, signals 0.010 W, logic 0.009 W.

A reviewer's "105.165 W, junction 125 C" (and 105-130 W in other runs)
came from his own Vivado project, not from our flow: MMCM 27.7 W and I/O
42.6 W there point at a clock mis-specified in that project (a period far
too short makes MMCM and I/O power scale with it).

build.tcl writes `power.rpt` (summary, per clock, hierarchy) and
`check_timing.rpt` after routing, with `set_operating_conditions -heatsink
none -airflow 0` (the KS3: no heat sink, no fan) so the junction figure is
not optimistic. For an existing build, `tools/vivado/power.tcl` writes them
from `build/<dir>/post_route.dcp` (`set dcp <path>; source
tools/vivado/power.tcl` in the Tcl console). Read:

1. power.rpt section 1: Total On-Chip Power (about 0.8 W), Junction
   Temperature, Confidence Level (Low is normal for a vectorless estimate).
2. On-Chip Components: MMCM and I/O should dominate, as above. Watts in
   MMCM or I/O mean a wrong clock frequency.
3. Clock Domains: every clock with its frequency, as in clocks.rpt: clk50
   20 ns, c1_x 3.516 ns (284 MHz, only mmcm1 -> mmcm2's input), clk_pix5
   ~134.7 MHz, clk_sys ~28.4 MHz. A missing clock, or one far faster, is the
   cause of a runaway figure.
4. check_timing.rpt: no_clock registers, unconstrained_internal_endpoints,
   loops; the report_power log's "[Power 33-332]" message names a net with
   implausible activity.

On the hardware the menu shows the XADC's die temperature and supplies
(helper.v registers XADC0/1, 0x48/0x4C; formulas there and in fw/hw.h;
sim: `make xadc`, the testbench's DRP model, tb.cpp --xadc).

## Verification

`sim/board` (Verilator, `make`; about 25 minutes in all on an idle
machine). The two clocks run at exactly 18:19 (fallback tests: 28.4375 or
28.6376 and 27.000 MHz, unrelated); the machine clock switch is modelled
(tb.cpp "Machine clocks": Dragon 32 periods at power-on, Dragon 64 periods
while `clk_d64`, both clocks' next edges delayed at unrelated instants; the
tb fails a switch outside a core reset or, genlocked, without `vid_hold`,
and prints `clock: N machine clock switches`), and a behavioural SRAM is preloaded the way the
firmware does it. `make CORE_REV=<commit>` builds against the machine RTL of
that commit instead of the working tree (for gates while another agent edits
the core). Every run also checks the loader's CRC-32 and flags as the
diagnostics screen shows them, and MIC = DAC bit 5.

* `video` (70 frames): the loader copies all 16 384 ROM bytes once each, in
  order, and parses the config. Output timing is exact: 864 px/line, 624
  lines, 720×576 active, 64-px hsync, 5-line vsync. Lock is taken once and
  never lost. **Every output frame equals, pixel for pixel, the input frame
  it shows** (69 frames, so no tearing and no dropped or repeated frames).
  The core's pixel stream, with `ce` = every other clk, **matches the
  XRoar golden boot** (tracediff, 70 frames), and so does its bus trace
  (1.26 M cycles). Every run with the firmware's ROM checks that the core
  starts within the helper's 1.5 s cap (it prints the delay after the loader).
* `scan`: scanline weight 2 from the config, and the 15 kHz VGA stream
  (1440×288, csync shape, content) checked frame by frame.
* `nocfg`: no config block, so defaults are used. The pixel clock starts at a
  different phase.
* `keys`: 32 PS/2 and membrane cases, including shift forcing, E0 codes,
  keypad and extended keys; release; both joysticks' axes and fire; F7, F4
  (reset), F1 (reboot).
* `buttons`: RESET short press gives a Dragon reset, long press a reboot.
* `sound`: types `PRINT 1+1` and `SOUND 100,5` over PS/2 after boot. BASIC
  prints 2, and the mixer matches a C model of `sound.c` on every clk while
  the DAC plays (level 0..4094).
* `media`: 4 000 random byte reads/writes through the board's media port
  (the arbiter path of `med_*`; random gaps, some back to back) at the drive
  1 slot (page 72) while the video runs, each checked against a model;
  latency 1..63 clks (max 6); at the end the SRAM equals the model there and
  is unchanged everywhere else. In every run, each core media request
  (DragonDOS, tape) must return / write the SRAM model's byte.
* `fb`, `fb64`, `fbfast`, `fbslow` (VIDEO_FB build, DragonDOS loaded from page 13,
  diagnostics screen on so that every input frame differs, 3 000 media
  accesses meanwhile): 625-line timing; **every output frame equals one whole
  complete input frame, in order**; at the nominal clocks (`fb`: Dragon 32
  chain, `fb64`: Dragon 64 rate, pkg2) no frame is repeated or dropped over
  the run; with clk_pix 8 % fast / slow, frames are
  repeated / dropped (2 each in 30 frames) and still never torn. Media
  latency max 9 clks. A mutant that reads the buffer being written (tearing)
  fails the check at the first frame.
* `standalone`: STANDALONE build, no ROM in SRAM: the ROM comes from BRAM
  (16 384 bytes, CRC-32 E3879310) and the boot **matches the XRoar golden**
  (tracediff, 70 frames). `sados`: with DragonDOS in BRAM, the cartridge
  port gets it mirrored (16 384 bytes).
* `diag`: NMI held at power-on → diagnostics screen; membrane, extended
  keys, joysticks and 6 PS/2 bytes applied; the live values equal the
  stimulus; every checked frame equals a C++ render of `diag_gen.py`'s
  template with those values (counters and tape pins skipped); test tone half
  periods exactly 28 438 / 14 219 clks (500.0 / 1000.0 Hz); F10 leaves.
  `out/diag/diag.ppm` is the picture.
* `tape`: EAR → `cas_in` (square wave followed, glitch ignored, both levels
  relax to the idle `cas_in` = 1 after 1.15 ms).
* `dac`: `sd_dac.v` bit for bit against a C model of the XAPP154 DAC it
  replaced (every level, square, sine, random input, resets; 24M clks).
* `dbg` (M11; slow, not in `all`): `dbg.script` with the `mkcards.py` cards
  and `fw/d32mon.bin` on the internal card: the overlay loads; F9 breaks
  in; a breakpoint (`b bbcc`, `g`) re-opens the monitor; register and memory
  edits (the poke is checked in the core's RAM), disassembly, `s 10`, `n`,
  `fin`, `u`, `fr 2`; `save` in BIN, S19, CAS and raw, `load` back and
  `cmp`; phase 2: `sym` (a symbol file on the external card), `a` with
  symbols, `d` with labels, a watchpoint hit while stepping the new code,
  `hist`; the I/O and text-screen pages; `g`, then the Dragon takes keys
  again (`?1+1`); NMI + 9 breaks in, F9 resumes; a breakpoint at $B3B4
  after a power cycle (the core stops at tick 64, before the board's
  `fs_seen`). Every frame checked as in `video` (seamless stops and
  resumes), the ce check with the debug-write exception, the helper's
  stack high-water printed. On the host: the four files (mtools) against
  the ROM (`tools/helper/dbgfiles.py`), `fsck.fat -n` clean. The core-level
  checks against XRoar are sim/system `make dbgbp dbgstep dbgedit dbgbrk
  dbgmut dbgwp dbghist` (see its Makefile: patch 0008, `tools/dbgcheck.py`).
* `e2e` (= `dos` = `cas`; slow, not in `all`; DOS_LOAD build, `--no-ce`):
  `e2e.script` with the `mkcards.py` cards: F11, Drive 1, browse to
  `TEST.DSK`, mount; `DIR`, `LOAD"HELLO"`, `RUN` (`LOADED OK`), `SAVE"NEW"`
  -> the firmware writes back after 2 s idle; `SAVE"NEW2"` and an eject at
  once -> written back before the eject, remount; `SAVE"NEW3"` and F1 ->
  written back before the board's `reboot`; tape `TEST.CAS` via the menu,
  `CLOAD"HELLO"`, `RUN` (`TAPE OK`); cartridge `TESTAUTO.ROM` (loaded into
  the cartridge port byte for byte, reset, autostarts); power cycle -> the
  firmware remounts all three from `d32next.cfg`. Every frame is checked as
  in `video`, also while the menu pauses the core. On the host: mtools
  copies `TEST.DSK` off the card, its DragonDOS directory lists NEW, NEW2,
  NEW3 and it **equals XRoar's image** after the same commands; the core's
  WD2797 accesses (bus trace at $FF40-$FF43, status reads aside) equal
  XRoar's; `d32next.cfg` holds the three mounts; `fsck.fat -n` is clean on
  both cards.

* `roms` (M5d, slow, not in `all`; DOS_LOAD build, `--no-ce`; cards from
  `mkcards.py --roms`): `romfw` firmware ROMs in pages 12/13 and the same
  files on the card: no reload, bus trace from the cold reset = XRoar's
  d32 + DragonDOS 1.0 boot (110 frames, past the DOS start at frame ~63);
  `romsd` no firmware ROMs: the core waits, the helper loads both, the same
  bus trace; `rom12a` d32next.cfg `dos=ddos12a.rom`: reload with a cold reset
  (RAM cleared), bus trace from it = XRoar's d32 + DragonDOS 1.2a boot; then
  the menu: ROMs row, the ROM page's DOS line (default, none + 8 KiB files), an unknown 8 KiB
  file (warning, its mirrored CRC as loaded), `none` (bus trace = the golden
  plain boot), d32next.cfg saved; `romnone` no ROMs anywhere: the menu opens
  with "No BASIC ROM ... d32.rom: missing" and still works; `rom64`
  machine=d64 start, menu Machine -> Dragon 32; `romsel` (romsel) the ROM
  page with copies of the ROMs under other names made in the card image:
  Dragon 32 `MYBASIC.ROM` (bus = XRoar d32 boot), Dragon 64 `ED64_1.ROM` +
  partner `ED64_2.ROM` (= XRoar dragon64), Dragon 32 default; d32next.cfg
  keeps `d64rom1=` / `d64rom2=`; a second power-on with machine=d64 loads
  that pair at once (= XRoar dragon64). `romcoco` (tidy, 15 Nov) the CoCo ROM page on a
  COCO = 1 DOS_LOAD build (NTSC): `0:/machines/coco/` with the CoCo ROMs and
  copies `MYBAS.ROM` (= bas13.rom) and `MYEXT.ROM` (= extbas11.rom) made in
  the card image; the page's lines Color BASIC / Ext. BASIC / DOS ROM and
  the chooser (default + the 8 KiB files); Color BASIC -> `MYBAS.ROM`, Ext.
  BASIC -> `MYEXT.ROM`, Color BASIC -> default, each a cold reset; the
  power-on boot and all three resets = XRoar cocous + RS-DOS 1.1 (bus
  trace, 1.96 M cycles; after a menu reset Color BASIC's first CRA / CRB
  reads, $FF1D / $FF1F, may show the IRQ flag of an HS / FS edge from
  before the reset, which XRoar's mc6821_reset keeps too: those two values
  are masked); d32next.cfg ends with `rom=bas13.rom`,
  `ext=MYEXT.ROM`, `dos=disk11.rom`. No tick pinning: no disk, and the
  keys go to the menu, not the machine.

* `fmt` (slow, ~3 h, not in `all`; DOS_LOAD build, `--no-ce`): `fmt.script`:
  menu "New blank disk" `FMT` (40 x 1) on drive 1, `DSKINIT1,2` (the core
  grows the image to 40 x 2), the firmware writes the grown image back
  after 2 s idle. On the host: the card's `FMT.VDK` equals XRoar's image
  after DSKINIT1,2 on the same blank VDK, the WD2797 accesses equal XRoar's,
  fsck.fat is clean.

* **Machine-tick pinning** (tb `tick <n>`: wait until the core has run n
  ticks since its last cold reset, FAIL if already past; fmt 8 Nov, `os9`,
  `os9-short`, `fmt-short`, `e2e` 14 Nov). A disk script's outcome can
  depend on the disk rotation phase and on when keys reach the Dragon
  (DragonDOS 1.0 DSKINIT1,2 fails at some phases, in XRoar too), and both
  used to follow the firmware's board-clock timing. Now F11 is sent at a
  fixed tick, so the menu pause, and with it the insertion (the FDC sees the
  disk at the next tick), is at 3 revolutions (2 872 576 ticks each), the
  disk phase of XRoar's start-up insertion: F11 at **8 611 572** on the
  Dragon 32, **8 611 612** on the Dragon 64 (XRoar's D64 phase is 40 ticks
  later; found with a private XRoar rotation-shift build); e2e's remount
  (eject + insert in one pause) at 102 revolutions (F11 at 292 996 596).
  Each key change goes in at the middle of the gap between the two $FF00
  reads around the matching XRoar `KEYS` change (run.sh --keys, the
  Makefile's), minus the PS/2 time to the matrix (1 byte ~6300 ticks, 2
  bytes ~15 000; an open gap with no polling: XRoar's own tick), so the
  Dragon sees XRoar's keyboard. The values come from XRoar runs of the same
  images (events + bus trace). os9 types DIR at XRoar frame 2000 as well
  (XRoar 2300 frames). Proof: with board-clock perturbations (sleep 37 ms
  after `wait ready`, 53 ms before the keys) the board's bus trace equals
  XRoar's default one cycle for cycle (os9-short to tick 100.7 M, 6.29 M
  cycles; fmt-short: all of XRoar's 260 frames, the whole format). Not
  pinned (no rotation or XRoar timing involved): menu (no Dragon disk I/O),
  rec (tape), e2e after the F1 reboot (tape, cartridge, power cycle).

* `helper`: two SD cards on the SPI pins (`sdcard.h`: SPI-mode model,
  internal = SDSC v1 superfloppy, external = SDHC with MBR; FAT32 images from
  `tools/helper/mkcards.py`, mtools). `menu.script`: the firmware mounts both,
  runs a FatFs write test (3200 bytes, long name, in a long-named directory),
  an SRAM window test (byte/half/word, checked in the SRAM model too) and a raw
  CMD24/CMD17 block test; then F11 (main screen), PS/2 cursor keys, Enter,
  Backspace, Esc, membrane DOWN/ENTER/LEFT and NMI+M drive the menu through
  both cards (a file that is no disk image is refused with a message); OSD
  rows and cursor attributes are checked, and 4 frames must equal a C++
  render of the OSD buffer with the OSD font over the picture
  (`out/helper/osd_N.ppm`). Afterwards mtools reads the written file back
  (byte-exact), the raw block is checked and `fsck.fat -n` passes on both
  images. About 0.4 s of machine time, a few minutes.

`sim/hdmi` (`make`, 3 frames, seconds): `hdmi_tx` against an independent sink
model. Every symbol must be legal for its period (control codes, preambles of
exactly 8, guard bands of exactly 2, TERC4, 8b/10b); decoded RGB equals the
input for every pixel (latency 10 clks); HSYNC/VSYNC recovered from control
codes and TERC4 equal the input at every blanking clk; disparity stays within
±8; every packet's header and subpackets pass a BCH check by polynomial
division; ACR carries N = 6144, CTS = 26941 at least every 1 ms; one AVI and
one Audio InfoFrame per frame with valid checksums and fields; every audio
sample arrives in order and equals the input at the transmitter's sample clock
(fs = f_pix·N/(128·CTS) = 47 999.625 Hz), with IEC 60958 parity, channel
status bit 25 and B flags every 192 frames. A mutation check (wrong BCH
polynomial, bit 3 rule, InfoFrame checksum, channel status bit) makes it fail.

`make depth` reports the logic depth of every register endpoint of
`dragon_core` (yosys netlist, tools/board/logic_depth.py), a proxy for the
c1_sys timing paths. `make ce-mutant` checks the ce-only check (see Timing).
Every sim/board run also performs that ce-only check.

`make synth` (yosys + GHDL plugin, `synth_xilinx -family xc7`) synthesises
the whole top, VHDL included (stub: `flashboot_256`, which needs unisim). It completes with no errors or latches. It needs `-abc9`:
the default `abc` mapper did not finish on the `dragon_core` glue partition
(the keyboard-ghosting network) in 40 minutes.

| (yosys estimate, default build, merged core: wd2797 + cas_player, 801195c) | whole design | board layer only | xc7a35t |
|---|---|---|---|
| LUT (+SRL) | 10 080 + 30 (48 %) | 2 280 + 30 (ks3_board 1 480, diag_rom 93, hdmi_tx 560 + 27, sram_ctl 40, top 85) | 20 800 |
| FF | 4 240 (10 %) | 1 770 (incl. hdmi_tx 670) | 41 600 |
| BRAM36 equiv. | 26 = 24 RAMB36 + 4 RAMB18 (52 %) | 1.5 = 3 RAMB18 (line buffers, diagnostics template) | 50 |
| DSP48 | 1 (audio gain; wd2797 uses adds) | 1 | 90 |
| MMCM / BUFG | 4 / 8 (pkg2: 2 chains; 4 of the 8 are BUFGMUX_CTRL; VIDEO_FB 3 / 6) | | 5 / 32 |
| OSERDESE2 | 8 (4 lanes x master/slave) | 8 | 150 |

Variants add: HDMI fallback 1 RAMB18 (read buffer), a 32 x 34 LUTRAM FIFO
and ~150 LUTs of frame-buffer control; standalone 4 RAMB36 (BASIC ROM) + 2
RAMB36 (DragonDOS), i.e. at most ~33 of 50 BRAM36. wd2797 (DOS agent) is
~2 250 LUTs and 258 CARRY4. synth.ys sets `abc9.D` to a relaxed 200 ns:
with the default target yosys-abc aborted (ifMap.c assertion) while
mapping wd2797; it only affects the estimate.

The core's BRAM is mostly its 64 KiB RAM array (16 RAMB36), of which a
Dragon 32 uses 32 KiB, plus the 16 KiB ROM and the 16 KiB cartridge (4 RAMB36 each). Vivado's numbers
will differ somewhat (LUT packing, SRL inference).

**Only Vivado or hardware can verify:** timing closure (notably the
core at 28.4 MHz, and the clk_pix5 serialiser), MMCM lock with these
parameters (and the fallback's 27 MHz setting), Vivado's elaboration of the
official VHDL and of the build-variant defines/`$readmemh`, the SRAM pin
timing (now also 16-bit frame-buffer words), ADV7125 colour/sync alignment,
HDMI sink acceptance of a 624-line 576p at 26.94 / 27.13 MHz (50.32 Hz) and of our encoder
(data-island details are checked only against our reading of the HDMI 1.3
spec), PS/2 keyboards that need host commands, the membrane row/column
polarity, the firmware loading protocol on KS3 (pages, userfiles 1/2,
`resource` on page 13, load order with large images), the EAR input's levels
and polarity with real tapes, MIC levels, and the reboot to slot 1.

## Licences

The project is GPLv3. Our own HDMI encoder (`hdmi_tx.v`, plus the serialisers
in `ks3_top.v`) replaced the official ZX Next HDMI files (`hdmi.vhd`,
`encoder.vhd`, `hdmidelay.vhd`, `hdmidataencoder.v`: "non-commercial use"
notice; `hdmi_out_xilinx_a7.vhd`: BSD 2-clause), which are no longer in the
tree. Remaining official files: `membrane.vhd`, `md6_joystick_connector_x2.vhd`
and `flashboot_256.vhd` are GPLv3 (header notices). The official `dac.vhd`
(no licence or copyright notice, after Xilinx XAPP154) was replaced by our
own `sd_dac.v` (GPLv3) with the same output, and removed.
