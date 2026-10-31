# M5h.7 — one core or two (Dragon / CoCo)? (investigation, 30 Oct 2026)

Branch `m5h`. Question (ROADMAP M5h item 7): one bitstream with a machine
select (Dragon 32 / Dragon 64 / CoCo 1 / CoCo 2), or two bitstreams in the
Next's multicore slots (Dragon 32/64; CoCo 1/2) built from one source tree
with build parameters, as the standalone and frame-buffer variants already
are. References: XRoar 1.12.1 (`dragon/dragon.c`, `dragon/coco.c`,
`rsdos.c`, `dragondos.c`, `wd279x.c`, `vo_render.c`), our RTL at m5h, yosys
`make synth` (per-module figures below).

## Summary / recommendation

* **Two bitstreams from one tree: "Dragon" (D32/D64) and "CoCo" (CoCo 1/2),
  chosen by a build parameter (`MACHINE`), with the machine-specific parts
  behind `generate` and everything else shared.** Inside each family the F11
  menu keeps its machine select (D32/D64 today; CoCo 1/2 and RAM size later).
* The deciding reason is the **clock**, not the logic size: a PAL Dragon runs
  on a 14.218 MHz crystal with 312-line 50 Hz video, an NTSC CoCo on 14.318
  MHz with 262 lines at 60 Hz. Our genlocked video derives clk_pix from
  clk_sys at a fixed ratio (18/19 for 864 x 624 at 50 Hz; 143/152 for
  858 x 524 at 59.94 Hz), so the two families need different MMCM settings
  for both clocks. One bitstream would need a third MMCM plus a BUFGMUX on
  clk_sys and clk_pix (or MMCM DRP reprogramming), physically exclusive clock
  constraints, a re-verified multicycle/CDC scheme for both clock sets, and an
  HDMI re-lock on every switch. Two bitstreams keep each family's clocks
  static, exactly as today.
* The logic saved per variant is **small**: ~0.4-0.9k LUT and ~0.5 BRAM tile
  each way (3-6 % of the design, 2-4 % of the device; table below). It does
  not buy a SuperSprite-FM+, which needs ~7-10k LUT in either scheme (below).
* Test cost favours the split: a change in a family-only file needs only that
  family's gates (about half of a single-core run once M7 exists); shared
  modules (CPU, SAM, PIA, VDG core, FDC core, board, helper) still need both.
* User experience: switching family goes through the Next's core menu (a
  reboot into the other core, ~2-3 s, the card is remounted from the
  family's own settings file); switching inside a family stays in our menu
  with a cold reset, as D32/D64 does now. Machine switch without reboot was
  already in the "later pile".

## 1. What is machine-specific

From XRoar (one `dragon.c` machine for both families; `coco.c` adds 270
lines) and our RTL:

| item | Dragon 32/64 | CoCo 1/2 | where | single-core cost |
|---|---|---|---|---|
| crystal, clk_sys | 14.218 MHz PAL (28.4375 MHz) | 14.318 MHz NTSC (28.636 MHz) | ks3_top MMCM1 | 3rd MMCM + BUFGMUX, or DRP |
| video | 312 lines, 50 Hz, PAL padding (vdg6847 `in_padding`, D64 HS inhibit), 576p 864 x 624 genlock | 262 lines, 60 Hz, no padding (XRoar's PAL CoCo has its own padding values), 480p 858 x 524 genlock | vdg6847, ks3_board video, MMCM2 | both timing sets + switchable clk_pix |
| artefact colours | none (PAL) | NTSC PMODE 4 red/blue (XRoar `ntsc_burst_mod`, `set_cmp_burst_br` 2/3) | board pixel path | ~200-400 LUT, CoCo only |
| SAM | 74LS783 (D32), '785 behaviour for D64 RAM | '783/'785 by RAM size | sam6883 `IS_785` | shared (parameter / input) |
| VDG font | MC6847 | MC6847, CoCo 2B MC6847T1 (lower case) | vdg6847 font ROM | +0.5 tile (T1 font) |
| keyboard matrix | Dragon layout | CoCo layout (rows/columns permuted; XRoar `dkbd` maps, chord mode) | ks3_board PS/2 + membrane tables | second table ~150-300 LUT |
| PIA wiring | PB0 printer BUSY pull-up, D32 PB2 RAM sense, D64 PB2 ROM select | PB2 RAM size (4K/16K/64K: PIA0 PB6 -> PIA1 PB2 on 64K), relaxed decode | dragon_core | ~20-50 LUT |
| ROMs | D32 BASIC 16K, D64 IC17/IC18 | Colour BASIC 8K + Extended 8K | SRAM pages (M5h: no BRAM) | 0 (ROM port) |
| D64 extras | MOS6551 ACIA stub, 64K mode, ROM pair | — | dragon_core | M6 measured +73 LUT, +22 FF |
| disk cartridge | DragonDOS: WD2797, latch $FF48, INTRQ->NMI, DRQ->CART | RS-DOS: WD2793 (XRoar `rsdos.c`), latch $FF40 (drive/motor/density/HALT enable), DRQ->HALT, INTRQ->NMI | wd2797.v core shared (type parameter), glue differs | glue ~50-100 LUT each |
| cartridge autostart | CART line | CART line | same | 0 |

Everything else is identical: the 6809 (mc6809i), the PIAs, the SAM core,
the VDG core, the tape player/recorder, the WD279x core, the helper SoC and
menu, the SRAM arbiter and ROM port, HDMI/VGA output, audio, keyboard
scanning, joysticks, the diagnostics screen.

## 2. Resources (yosys `make synth`, m5h)

Per module, whole design (estimate; Vivado gave ~0.87x the yosys LUT count
on M5c, e.g. 13.0k LUT for friday-cp2):

| module (one definition; the PIA sides and sd_dac are used twice) | LUT | FF | BRAM tiles | LUTRAM |
|---|---|---|---|---|
| wd2797 (DragonDOS FDC; the same core would serve RS-DOS's WD2793) | 3266 | 1404 | 0 | 48 |
| mc6809i | 2540 | 229 | 0 | 0 |
| ks3_board (board glue, video, keyboard map, arbiter, loader) | 1659 | 1126 | 1 | 0 |
| dragon_core glue (+ 64 KiB RAM) | 1443 | 935 | 16.5 | 5 |
| picorv32 (helper CPU) | 1182 | 474 | 0 | 12 |
| vdg6847 | 1168 | 824 | 0.5 | 0 |
| sam6883 | 972 | 98 | 0 | 0 |
| hdmi_tx | 565 | 669 | 0 | 0 |
| helper (SoC, SPI, OSD; 40 KiB BRAM) | 533 | 284 | 10.5 | 2 |
| cas_player | 436 | 278 | 0 | 0 |
| pia6821_side (per side) | 100 | 52 | 0 | 0 |
| osd_font, diag_rom, membrane, joysticks, sram_ctl, ks3_top, sd_dac | 482 | 427 | 0.5 | 0 |
| **whole design** (m5h; ac37447: 14 695 LUT, 6 873 FF, 43 tiles) | **14 679** | **6 971** | **29** | **67** |

Machine-specific share (estimate from the table and M6's measured D64 cost):

| | in a single core | Dragon-only build saves | CoCo-only build saves |
|---|---|---|---|
| D64 (ACIA, ROM select, 64K, HS inhibit) | ~100 LUT | — | ~100 LUT |
| DragonDOS / RS-DOS glue | ~150 LUT | ~70 (RS-DOS) | ~70 (DragonDOS) |
| PAL padding (vdg6847) + 50 Hz genlock constants | ~150 LUT | — | ~150 |
| NTSC/60 Hz video path, artefact colours | ~300-500 LUT | ~300-500 | — |
| CoCo keyboard table | ~150-300 LUT | ~150-300 | — |
| clock switching (MMCM + BUFGMUX or DRP) | ~50-300 LUT, 1 MMCM, timing work | all of it | all of it |
| T1 font | 0.5 tile | 0.5 tile | — |
| **total** | | **~0.5-1.1k LUT, 0.5 tile** | **~0.3-0.6k LUT** |

So a split saves 3-6 % of the design. After M5h the device has, by the
Vivado ratio (14.7k x 0.87 = ~12.8k of 20.8k LUT), roughly 8k LUT (38 %)
and ~21 BRAM tiles (42 %) free, in both schemes (the Vivado build of M5h
item 6 will confirm both).

## 3. What the headroom buys

| feature | LUT | BRAM / other | fits (either scheme) |
|---|---|---|---|
| MMU 2 MB (mmu-2mb.md) | 200-300 | 0 (uses the M5h ROM port) | yes |
| CPU turbo 2-16x (speed.md) | 100-150 | 0 | yes |
| HD6309 (hd6309.md) | 1.5-2.5k | 1 DSP | yes |
| debug unit (breakpoints, trace to SRAM) | ~0.5-1k | 1-2 tiles | yes |
| all four together | ~2.5-4k | ~2 tiles | yes, ~4k LUT left |
| **SuperSprite-FM+** (V9958 + 128 KiB VRAM, YM2149, YM2413) | **~7-10k** | VRAM 128 KiB (> the ~80 KiB of free BRAM) | **no** |

SuperSprite-FM+ sizing (estimates from open FPGA cores of the same chips):
V9958 VDP ~4.5-6k LUT (ESE-VDP class, V9938 + V9958 modes, sprites, command
engine), YM2149 PSG ~0.3-0.5k, YM2413 OPLL ~1.5-3k LUT (+ DSP or a
multiplier). Its 128 KiB VRAM can't go in BRAM next to the Dragon's 64 KiB
RAM, and in SRAM it needs a VRAM access every ~186 ns (V9958 at 21.5 MHz,
4 dots per access), which is ~70 % of what our 16-bit SRAM port can do at
28.4 MHz (4-clk reads) on top of the frame buffer, ROM port and media. It
also needs a 6309 for some of its software. So it is a variant of its own
(e.g. "Dragon + SSFM+", dropping the VGA 15 kHz path, the diagnostics screen
and the frame-buffer build, possibly the HD6309 instead of the debug unit),
which again argues for build-parameter variants rather than one bitstream
holding everything. There is no XRoar model for it (MAME `dragon_msx2.cpp`,
with known issues: ROADMAP "Later pile"); the user owns a board for
hardware captures.

## 4. Builds, tests, packaging

| | one core | two cores |
|---|---|---|
| bitstreams per release | 4 (main/FB x firmware/standalone) | 8 (the same per family); a CI-style loop on the Mac: ~2 x 25 min per pair of Vivado runs |
| Next SD card | `machines/dragon/` | `machines/dragon/` + `machines/coco/` (own core.cfg, ROM directory, d32next.cfg) |
| timing closure | the union of both machines, two clock sets in one netlist | per family, static clocks (today's scheme) |
| a Dragon-only change (e.g. DragonDOS, D64) | all gates of both families + a Vivado run that also re-closes the CoCo paths | Dragon gates only; CoCo bitstream unchanged |
| a shared change (CPU, SAM, PIA, VDG core, board, helper) | all gates | all gates (both families) |

Test cost in numbers: today's full gate list (Dragon only) takes ~4.3 h wall
on this two-core container (m6 run; M5h: see docs/progress/m5h.md for the
new figures). A CoCo family will add a comparable set (boot, M2-style
typing, cartridges, warm reset, ghosting, cputest under the CoCo memory map,
tape, RS-DOS disk, media, format, recording, board gates), so ~1.7-2x. With
one core every change runs all of it; with two, family-local work (most of
M7, DragonDOS/RS-DOS fixes, keyboard tables, artefact colours) runs about
half.

## 5. Risks

* **One core:** clock switching is the main one: BUFGMUX glitch-free switch
  with the core in reset, physically exclusive clock groups, the multicycle
  scheme (ks3_timing.xdc) and ce-check holding for both crystals, HDMI sinks
  re-locking from 50 to 60 Hz. More logic in one netlist also makes the
  existing 2-clk CPU->SAM path (yosys ~80 levels) and the single-cycle
  paths harder to close.
* **Two cores:** shared files must stay buildable for both families (a
  family parameter that one side forgets to test). Mitigation: `make lint`
  and `make synth` for both families in every gate run, and the shared
  sim/system gates run in both machine configurations.
* Both: the ROM port, helper and SRAM map are shared; the CoCo needs its
  own page assignments for 8 KiB ROMs (fits pages 12/13).

## 6. Effort

| step | h |
|---|---|
| `MACHINE` parameter through build.tcl / ks3_top / ks3_board / dragon_core, generate blocks for the Dragon-only parts, lint + synth for both | 2-3 |
| per-family core.cfg, settings path and ROM directory in the helper (one firmware, family from a board register) | 1-2 |
| gates script: family lists, both families' lint/synth | 1 |
| (M7 itself, either way: NTSC timing, CoCo keyboard, RS-DOS glue, artefact colours, gates) | as planned |

The split costs ~4-6 agent-hours on top of M7 and saves the clock-switching
work (~6-10 h plus Vivado iterations) that a single core would need.
