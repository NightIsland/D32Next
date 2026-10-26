# D32Next on the KS3 (ZX Spectrum Next, PCB issue 5)

Board layer for milestone M3: everything between the xc7a35tcsg324-2 pins
and `rtl/dragon_core.v`. Owner: board agent. Spec: ARCHITECTURE.md.

| file | what |
|---|---|
| `rtl/board/ks3_top.v` | Top level. Port names are those of the official `zxnext_top_issue5.vhd`. It holds clocking, the I/O primitives (ODDR, OSERDESE2 TMDS serialisers, OBUFDS, ICAPE2 via flashboot), the HDMI encoder instance, the official VHDL blocks and the pin tie-offs. |
| `rtl/board/hdmi_tx.v` | Our HDMI transmitter (GPLv3): TMDS 8b/10b, control/preamble/guard-band periods, data islands (TERC4, BCH) with audio sample, ACR, AVI and Audio InfoFrame packets. Tested in `sim/hdmi`. |
| `rtl/board/ks3_board.v` | All board logic in plain Verilog, simulated in `sim/board`: SRAM loader, video (scan-doubler, genlock, palette, HDMI/VGA streams), keyboard map, PS/2 receiver, joysticks, audio mixer, buttons, and the `dragon_core` instance. |
| `rtl/board/sram_ctl.v` | Byte port onto the 2M×16 SRAM. It is a separate module so the future WD2797 can reuse it. |
| `rtl/board/next/*` | Official ZX Next files, unmodified: `membrane.vhd`, `md6_joystick_connector_x2.vhd`, `flashboot_256.vhd` (GPLv3 headers kept) and `dac.vhd` (no licence notice, see Licences). |
| `rtl/board/ks3.xdc` | Official `zxnext_pins_issue5.xdc` with the pins, I/O standards and bitstream/SPI configuration unchanged. It drops the Next core's `CLK_i0/1` route lines and its 16.9 ns clock. |
| `rtl/board/ks3_timing.xdc` | Clock and asynchronous-group constraints, false paths for the asynchronous pins, and the multicycle-2 constraint between dragon_core's ce-only flip-flops (see Timing). |
| `tools/vivado/build.tcl` | Non-project Vivado build that produces the bitstream. |
| `tools/next/core.cfg` | The Next firmware's per-core configuration file. |
| `tools/board/xroar_palette.c` | Derives the RGB palette from XRoar's code. |
| `tools/board/ce_flops.py` | Lists dragon_core's flip-flops (yosys) and the multicycle exclusions (from `ks3_timing.xdc`) for the sim/board ce check. |
| `sim/board/` | Verilator testbench (`make`), yosys synthesis check (`make synth`). |

## Architecture

```
 50 MHz ─ MMCM1 ─┬─ clk_sys 28.4375 ──┬─ dragon_core (ce = clk/2 = 14.21875 MHz tick)
                 │                    ├─ SRAM loader ── sram_ctl ── SRAM pins
                 │                    ├─ membrane.vhd ─┐
                 │                    ├─ PS/2 rx ──────┼─ key map ─ keys[55:0]
                 │                    ├─ md6 joystick ─┴─ joy_axis/joy_fire
                 │                    ├─ sound.c mixer ─ dac.vhd ─ audio pins
                 │                    └─ line buffers (write: 4 lines x 1024 x 4 bit, x2)
                 ├─ 284.375 ─ MMCM2 ─┬─ clk_pix 26.9408 ── 864x624 timing, genlock,
                 │                   │                     read pipes, palette, scanlines
                 │                   │      ├─ hdmi_tx.v (+audio) ─ 4 x OSERDESE2 10:1 ─ TMDS
                 │                   │      └─ VGA: 31 kHz copy or 15 kHz + csync ─ ODDR
                 │                   ├─ clk_pix5 134.70 (OSERDESE2 CLK, DDR)
                 │                   └─ clk_pix_ph (+3.05 ns, ADV7125 RGB ODDRs)
                 └─ 14.21875 ─ flashboot_256 (ICAPE2 IPROG → slot 1)
```

## Clocking

The constraint is an exact rational relation between the pixel clock and the
core clock (no drift), a 5× TMDS clock, and a core clock close to 2 × the
PAL Dragon crystal (14.218 MHz). One MMCM can't produce all three: 18/19
needs a VCO of 28.436 × 36 MHz, and 5× then needs a /7.6 divider. So
the parameters were brute-forced over a two-MMCM chain under the
xc7a35t-2 limits: MMCM VCO 600–1440 MHz, PFD 10–450 MHz, M ≤ 64 in
steps of 0.125, fractional divide only on CLKOUT0.

| | value | check |
|---|---|---|
| MMCM1 | 50 MHz × 22.750 / 1 → **VCO 1137.5 MHz** | PFD 50 MHz |
| clk_sys | VCO / 40 = **28.4375 MHz**; tick = 14.21875 MHz | **+52.8 ppm** vs 2 × 14.218 MHz (best of all chains searched) |
| clk_x | VCO / 4 = 284.375 MHz → MMCM2 | BUFG ≤ 628 MHz |
| clk_icap | VCO / 80 = 14.21875 MHz | ICAPE2 < 20 MHz |
| MMCM2 | 284.375 / 19 × 63 → **VCO 942.93 MHz** | PFD 14.97 MHz |
| clk_pix5 | VCO / 7 = 134.704 MHz | OSERDESE2 CLK: TMDS 269.4 Mb/s per lane (DDR, 10:1 with CLKDIV = clk_pix) |
| clk_pix | VCO / 35 = **26.940789 MHz** = clk_sys × **18/19 exactly** | −0.219 % vs CEA 27 MHz (±0.5 % allowed) |
| clk_pix_ph | VCO / 35, phase 29.571° = +3.05 ns | as the official `CLK_28_PH` |

The Dragon frame is 284 544 ticks, i.e. 49.9684 Hz instead of 49.9701 Hz,
the same +52.8 ppm. The output frame period equals the Dragon frame period
exactly (below).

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
| `ram_q`, `vdata`, `rom_q`, `cart_q` | RAM/ROM read registers, read every clk (BRAM output registers); `vdata` is captured in the clk after the SAM's VDG fetch |
| `vdg/fv`, `vdg/vram` | VDG fetch capture, written in the clk after `vdg_fetch` |
| `pia*/side_*/{data,control}_postwrite` | one-clk hook strobes (unused, removed by synthesis) |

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
With 624 the output frame period is *identical* to the Dragon's (49.968 Hz):
no frame is ever dropped or repeated and the latency is fixed. The cost is a
576p signal with 624 lines and a 26.94 MHz pixel clock. Line rate is
31.18 kHz (CEA: 31.25 kHz). Most HDMI sinks accept this; some strict ones
might not. Only hardware will tell.

**Timing.** hsync hc 12..75 (64 px), active hc 144..863 (720), vsync vc 5..9,
active vc 48..623 (576). Both syncs are negative, as CEA 576p. The AVI
InfoFrame says VIC 17 (4:3), RGB, full range. Audio is sent in HDMI data
islands at 48 kHz with N = 6144 and CTS = 26941: `hdmi_tx` takes a sample
every 128·CTS/N pixel clocks (an accumulator), so 128·fs·CTS = f_pix·N
holds exactly and fs = 47 999.6 Hz.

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
the forced value if any pressed key forces it, else the physical shift.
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
| NMI (multiface) button + 1 / 2 / 4 / 7 | F1 / F2 / F4 / F7 (the digit is not passed to the Dragon) |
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

Tape is XRoar's idle 0.5 level (no tape yet, M4). Cartridge and AY give 0.
The 12-bit result drives the official first-order sigma-delta `dac.vhd` on
both jack channels and the internal speaker. It also reaches HDMI as
`{0, level, 000}` (a non-negative signed sample, as the Next core does),
through a snapshot and toggle handshake at 55.5 kHz. HDMI audio follows
config byte +6.

## Reset and reboot

* Power-on: clk_sys waits for both MMCMs to lock, then 255 clks. The core is
  held in reset while the loader runs and for 1023 clks after it. Release is
  synchronous; the first ce clk after release is tick 0 (core reset contract).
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

Everything lives in pages 0–15, the first 256 KiB block (the only one
guaranteed to survive a core reboot, see below):

| page | content | core.cfg | used by |
|---|---|---|---|
| 0–11 | DragonDOS disk image (single-sided 40-track, 180 KiB; optional) | `userfile=DISKS,disk,0,0` (userfile 1) | M4 WD2797 (runtime, via sram_ctl) |
| 12 | Dragon 32 ROM `d32.rom` (16 KiB, BASIC at $8000) | `resource=d32.rom,12` | loader → dragon_core ROM BRAM |
| 13 | second Dragon 64 ROM (M5) | | |
| 14 | config block (256 B at offset 0) | `config=14,0` | loader |
| 15 | cartridge ROM (16 KiB, optional) | `userfile=CARTS,cartridge,15,0` (userfile 0) | loader → dragon_core cartridge BRAM |

Config block (`cores.c`): +0 timing mode, **+1 scandoubler** (VGA 31/15 kHz),
+2 50/60 Hz (ignored: this is a PAL Dragon), +3 PS/2 mode (ignored: keyboard
on the PS/2 port), **+4 scanline weight**, +5 internal speaker (ignored),
**+6 HDMI sound**, **+16+i "userfile i selected"**, +32 core path
`"/MACHINES/<DIR>/"`. Userfile order in core.cfg is fixed: **0 = cartridge
(+16), 1 = disk (+17)**. The loader takes the block as valid only if
+32..+41 reads `/MACHINES/`. Otherwise (e.g. the bitstream was loaded by
JTAG) it uses the defaults: scandoubler on, no scanlines, HDMI sound on, no
cartridge. The ROM is copied regardless, so a JTAG-loaded core needs the ROM
put in SRAM some other way.

**Page choices (M3 review decision).** The changelog (3.01.06) says only
*even multiples of 256 KiB* survive a core reboot (the HSWAPEN pin sits on an
SRAM address line); pages 16–31 are the first odd block and 16/18/21 are
firmware pages. So everything is packed into pages 0–15: a 180 KiB disk
image needs 12 pages (0–11), leaving 12–15 for ROM(s), config and
cartridge. Larger images (360/720 KiB) need firmware support for pages
≥ 32 (question for the Next team, v1.46) or a disk read path to the SD card.

**Cartridge.** `dragon_core` holds the cartridge in its own 16 KiB BRAM
(S=3, $C000–$FEFF, A13..0), loaded from page 15 when the config says
userfile 0 was selected (`cart_present`). It behaves as XRoar's plain ROM
cartridge: S=3 reads return the ROM, S=3 writes put the ROM byte on the bus
(unexpanded Dragon 32), P2/S=6 is not decoded and EXTMEM is never asserted.
`CART_AUTORUN = 1` (default): the CART line on PIA1 CB1 toggles as XRoar's
autorun model does (every 100 ms of XRoar event time = 1 431 818 ticks from
the cold reset), so autostart cartridges start; a non-autostart cartridge
can still be run with `EXEC 49152`. The firmware loads only the file's
length, so an **8 KiB image must be doubled to 16 KiB** on the SD card
(`cat x.rom x.rom > x16.rom`; a real 8 KiB ROM mirrors the same way).

**Unknowns (need firmware or hardware).** The public firmware refuses
multicore on boards other than issue 2 (`cores.c`: "Only supported on issue
2!"). KS2 uses a forked firmware (QL core: 1.44db), and v1.46 is to rework
this. So which firmware runs the KS3, whether it accepts pages > 31, and the
bitstream file name it expects are all unconfirmed. Every page number is a
`ks3_board` parameter (`ROM_PAGE`, `CFG_PAGE`, `CFG_OFFSET`, `CART_PAGE`,
`CART_UF`, plus `CART_AUTORUN`); keep them in step with core.cfg.

## Build and install

1. **Bitstream** (Vivado 2023.1 or later, free edition; part xc7a35tcsg324-2):
   ```
   cd D32Next
   vivado -mode batch -source tools/vivado/build.tcl
   ```
   Output: `build/ks3/ks3_top.bit`. Reports are in the same directory
   (`timing.rpt`, `utilization.rpt`, `clock_interaction.rpt`, `drc.rpt`).
   The script prints WNS/WHS at the end. Implementation directives mirror the
   official Performance_ExploreWithRemap strategy. Bitstream options (SPI ×4,
   32-bit address, 40 MHz, fall edge, no fallback) come from `ks3.xdc`.
2. **SD card:** create `machines/dragon/` and copy in:
   * the bitstream as `core.bit`. The QL core ships `core2.bit` for KS2 with
     forked firmware 1.44db; if your firmware expects that name, copy it as
     `core2.bit` as well.
   * `tools/next/core.cfg`
   * the Dragon 32 ROM as `d32.rom` (16 KiB; `roms/` is not in git)
   * optional subdirectories `carts/` (16 KiB cartridge ROMs; double 8 KiB
     ones) and `disks/` (180 KiB disk images; held in SRAM, not used until
     M4). 8.3 file names.
3. **Flash and run:** hold **C** during a hard reset (F1) to enter the
   firmware's extra-cores menu. Pick a slot 8–31, press SPACE to choose
   "Dragon 32" and flash it, then ENTER to run. The firmware loads `d32.rom`,
   asks for the optional cartridge and disk (SPACE skips), writes the config
   page and reboots into the core. From NextBASIC, `.CORE DRAGON` starts it.
4. **Back to the Next:** F1, NMI+1, or hold RESET for a second.

For bench testing without the firmware, load `ks3_top.bit` over JTAG.
The ROM then has to be in SRAM page 12 already, e.g. left there by an earlier
firmware launch of this core (pages 0–15 survive a core reboot).

## Verification

`sim/board` (Verilator, `make`; about 12 minutes in all). The two clocks run
at exactly 18:19, and a behavioural SRAM is preloaded the way the firmware
does it.

* `video` (70 frames): the loader copies all 16 384 ROM bytes once each, in
  order, and parses the config. Output timing is exact: 864 px/line, 624
  lines, 720×576 active, 64-px hsync, 5-line vsync. Lock is taken once and
  never lost. **Every output frame equals, pixel for pixel, the input frame
  it shows** (69 frames, so no tearing and no dropped or repeated frames).
  The core's pixel stream, with `ce` = every other clk, **matches the
  XRoar golden boot** (tracediff, 70 frames).
* `scan`: scanline weight 2 from the config, and the 15 kHz VGA stream
  (1440×288, csync shape, content) checked frame by frame. A cartridge is
  selected: the loader copies all 16 384 bytes of page 15 to the core once.
* `nocfg`: no config block, so defaults are used. The pixel clock starts at a
  different phase.
* `keys`: 32 PS/2 and membrane cases, including shift forcing, E0 codes,
  keypad and extended keys; release; both joysticks' axes and fire; F7, F4
  (reset), F1 (reboot).
* `buttons`: RESET short press gives a Dragon reset, long press a reboot.
* `sound`: types `PRINT 1+1` and `SOUND 100,5` over PS/2 after boot. BASIC
  prints 2, and the mixer matches a C model of `sound.c` on every clk while
  the DAC plays (level 0..4094).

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

| (yosys estimate) | whole design | board layer only | xc7a35t |
|---|---|---|---|
| LUT (+SRL) | 7 450 + 29 (36 %) | 1 590 + 29 (incl. hdmi_tx 560 + 27) | 20 800 |
| FF | 3 130 (8 %) | 1 210 (incl. hdmi_tx 670) | 41 600 |
| BRAM36 equiv. | 25.5 = 24 RAMB36 + 3 RAMB18 (51 %) | 1 = 2 RAMB18 (line buffers) | 50 |
| DSP48 | 1 (audio gain) | 1 | 90 |
| MMCM / BUFG | 2 / 6 | | 5 / 32 |
| OSERDESE2 | 8 (4 lanes x master/slave) | 8 | 150 |

The core's BRAM is mostly its 64 KiB RAM array (16 RAMB36), of which a
Dragon 32 uses 32 KiB, plus the 16 KiB ROM and the 16 KiB cartridge (4 RAMB36 each). Vivado's numbers
will differ somewhat (LUT packing, SRL inference).

**Only Vivado or hardware can verify:** timing closure (notably the
core at 28.4 MHz, and the clk_pix5 serialiser), MMCM lock with these
parameters, Vivado's elaboration of the official VHDL, the SRAM pin
timing, ADV7125 colour/sync alignment, HDMI sink acceptance of a
624-line 576p at 26.94 MHz and of our encoder (data-island details are
checked only against our reading of the HDMI 1.3 spec), PS/2 keyboards that need host commands, the
membrane row/column polarity, the firmware loading protocol on KS3, and
the reboot to slot 1.

## Licences

The project is GPLv3. Our own HDMI encoder (`hdmi_tx.v`, plus the serialisers
in `ks3_top.v`) replaced the official ZX Next HDMI files (`hdmi.vhd`,
`encoder.vhd`, `hdmidelay.vhd`, `hdmidataencoder.v`: "non-commercial use"
notice; `hdmi_out_xilinx_a7.vhd`: BSD 2-clause), which are no longer in the
tree. Remaining official files: `membrane.vhd`, `md6_joystick_connector_x2.vhd`
and `flashboot_256.vhd` are GPLv3 (header notices). **`dac.vhd` carries no
licence or copyright notice** (a sigma-delta DAC after Xilinx XAPP154); its
status should be settled or the ~20-line DAC rewritten.
