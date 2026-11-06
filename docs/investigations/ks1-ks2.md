# Investigation: KS1 and KS2 boards (31 Oct 2026)

**Timing (user, 31 Oct): after the KS3 release, and only if still wanted then.**

**Decision (user, 31 Oct):** KS1 is dropped: there's no usable toolchain, so we
can't build or provide the bitstream. Stay on Artix-7. KS2 gets one separate,
basic **Dragon 64** build: tape, disk, cartridge and SD access (helper + media
menu) and nothing else. No CoCo, no D32 clock chain, no debug monitor, turbo,
MMU, 6309 or JIT. Every later feature is a build parameter that is off for KS2.
See "KS2 plan" at the end; sections C and Recommendation 3 are kept only as
the record of why KS1 was dropped.

Question (user): what, if anything, would be needed to run the core on KS1 and
KS2 Nexts?

## The boards

Sources: the official Next FPGA tree (`zxnext_top_issue{2,4,5}`, pin files,
synth projects), the BBC/QL KS2 projects, and Wikipedia.

| | KS1 (issue 2) | KS2 (issue 4) | KS3 (issue 5, today) |
|---|---|---|---|
| FPGA | Spartan-6 XC6SLX16-2 FTG256 | Artix-7 XC7A15T-1 CSG324 | Artix-7 XC7A35T-2 CSG324 |
| LUTs | 9 112 (LUT6) | 10 400 | 20 800 |
| BRAM | 32 × 18 Kb (576 Kb) | 25 × 36 Kb (900 Kb) | 50 × 36 Kb (1 800 Kb) |
| clocking | 2 CMT (4 DCM + 2 PLL) | 5 MMCM + 5 PLL | 5 MMCM + 5 PLL |
| tools | **ISE 14.7** (no Vivado) | Vivado | Vivado |
| SRAM | 1 MB (2 MB with the upgrade), 4 chip enables | 2 MB, ram_addr[19:0] | 4 MB, ram_addr[20:0] |
| VGA | 3:3:3 resistor DAC | 3:3:3 resistor DAC | 4:4:4 ADV7125, DDR pins |
| multicore | public firmware (issue 2 only) | forked firmware 1.44db / 1.46 | firmware 1.45+ |

Pinout notes:
- Issue 4 is issue 5 without the 4th RGB bit, the VGA clock pins, ram_addr[20]
  and the 3 extra FDC strobes. The membrane, joystick, PS/2, SD, audio, HDMI,
  ESP and accelerator pins are the same as issue 5.
- Issue 2 is a different package and pinout. It has its own UCF in the Next tree.

## Today's design against those budgets (pkg2 Vivado, util_hier.rpt)

| block | LUT | BRAM36 |
|---|---|---|
| mc6809i | 2 461 | |
| wd2797 (DragonDOS) | 3 391 (384 LUTRAM) | |
| sam6883 | 1 508 | |
| vdg6847 | 856 | 0.5 |
| PIAs, tape, core glue | 1 242 | 16 (Dragon RAM 64 KiB) + 0.5 |
| helper (PicoRV32 + bus) | 1 836 | 10.5 (40 KiB) |
| board glue (genlock, OSD, SD, ...) | 1 081 | 1 |
| HDMI, membrane, joystick, top | 641 | |
| **total** | **13 167** | **29.5** |

Fit:
- **KS2:** LUTs 127 % and BRAM 118 %. **Doesn't fit as is.**
- **KS1:** LUTs 145 % and BRAM 184 %. **Doesn't fit as is.**

Timing: the critical path is single-cycle CPU → RAM address, 31.1 ns of a 34.9 ns
period (37 levels, 79 % routing).
- On the slower -1 part (KS2) that would be about 36 ns, so it fails.
- On Spartan-6 it would be roughly 1.5-2× slower, so it fails badly.

## What would be needed

### A. Common groundwork (also helps KS3)

1. **Dragon RAM into SRAM** (−16 BRAM36).
   - The SRAM (10 ns) is far faster than a SAM cycle (16 ticks). The CPU, VDG
     and helper accesses can share it on fixed slots inside the cycle, on the
     CPU-cycle port M5h added for the ROMs.
   - Behaviour is unchanged by design, but all XRoar gates must run again.
   - Result: 13.5 BRAM36, which fits KS2 (25) and leaves KS1 at 86 %.
2. **WD2797 diet** (target about −1.5k LUT).
   - It's the biggest block, a literal port of XRoar's wd279x/vdisk/vdrive.
   - Move the 384-LUTRAM buffer into one BRAM18.
   - Use a DSP for the track/sector offset arithmetic.
   - Share the counters and comparators.
3. **Helper trim** (about −400 LUT, −4 BRAM36).
   - PicoRV32 without the barrel shifter and counters.
   - Code-size work so that 24 KiB is enough, or code run from SRAM.
4. **Timing:** make the ce-gated CPU→SAM→RAM paths real multicycle paths.
   - This means registering the address one clk earlier, with constraints that
     match the enable; the gates prove that behaviour is unchanged.
   - Needed for the -1 Artix and essential on Spartan-6.
5. **One machine family per bitstream** (split.md, already planned with M7).
   - A Dragon-only build doesn't carry the RS-DOS/CoCo logic, and vice versa.

Expected after A: about 9.5k LUT (KS2 about 91 %, which is tight but routable
in principle) and about 9 BRAM36.

### B. KS2 port (issue 4)

- A new board top from zxnext_pins_issue4.xdc and zxnext_top_issue4.vhd: 3:3:3
  VGA (no DDR pins), 20 SRAM address bits.
- A **2 MB SRAM map.** The KS3 map uses about 4 MB, of which 4 × 736 KiB is for
  the drive slots. On KS2:
  - give drive slots by actual image size (a standard Dragon disk is 180 KiB SS;
    360 KiB DS 40-track);
  - limit the total to what fits (for example 4 × 180 KiB or 1 × 720 KiB);
  - make the tape area smaller;
  - drop the FB variant, or give it priority over the drives.
- Clocking: 4 MMCMs (chains A and B) fit the 15T's 5. Speed grade -1 needs
  item A4.
- Bitstream and slot: same device family. The firmware is the KS2 fork (QL core
  ships `core2.bit`; System/Next 26.11 firmware loads `core2.bit` on issue 4, `core3.bit` on issue 5); confirm with the Next team which name and slot size it
  expects.
- Testing: needs a KS2 owner, since all our hardware tests so far are KS3.
- Effort: about 10-15 agent-hours after A, plus the user's Vivado runs.
- **Risk: medium.** LUT fit is the main risk.

### C. KS1 port (issue 2, Spartan-6)

- **Toolchain: ISE 14.7.** It's x86-only and unsupported since 2013. Whether it
  runs in the user's Windows 11 ARM VM under x64 emulation is unknown and must be
  tried first. (There's no open-source flow for Spartan-6.)
- **RTL compatibility with XST:**
  - our RTL is plain Verilog-2001 (no SystemVerilog found);
  - 4 files use `generate`/`$clog2`, which XST supports with some limits;
  - needs a lint pass.
- **Primitives to port:**
  - MMCME2 ×4 → PLL_ADV/DCM_CLKGEN. Our exact rates (28.4375 / 28.637566 MHz
    system, 27.130 MHz pixel) need re-deriving within the S6 M/D ranges; the
    genlock ratio is recomputed to suit.
  - BUFGMUX_CTRL → BUFGMUX.
  - OSERDESE2/ODDR (HDMI, 10:1) → OSERDES2 + BUFPLL, or ODDR2 at 5× pixel clock
    (the Next tree has an S6 HDMI PLL and DRP code to follow; GPLv3).
  - ICAPE2 (reboot to the Next) → ICAP_SPARTAN6 with the S6 command sequence.
- **Fit:** 9.1k LUT6 against about 9.5k after A. The Spartan-6 slice has no
  F7/F8 muxes per LUT pair like the 7-series, so packing is a little worse.
  - **A Dragon-only build would likely need features cut:** a smaller helper
    (no OSD file browser, or a minimal one), or no D64 ACIA, or a reduced
    WD2797 (no Write Track).
- **Timing:** after A4, the ce-gated paths have a 2-clk budget (about 70 ns),
  enough on S6-2. The 28 MHz helper and the 135 MHz HDMI DDR are fine on S6.
- **SRAM: 1 MB** (2 MB on upgraded boards, using ram_ce_n). The map has to fit
  1 MB: no FB build, a smaller tape area, and drives by image size
  (for example 2 × 180 KiB).
- Firmware: the public firmware's multicore supports issue 2, which is good.
- Effort: about 30-50 agent-hours after A, plus ISE runs by the user and a
  KS1 tester.
- **Risk: high** (toolchain, fit).

## Recommendation

1. Do **A** as part of the planned optimisation work after M7.
   - It's worth doing for KS3 anyway: more BRAM/LUT headroom for the debug
     monitor, MMU and 6309.
   - Carry A1 and A4 out with the full XRoar gates.
2. Then **KS2** as a separate milestone. It's the same tools and almost the same
   board, and the main question is fit, which A answers with numbers.
   - Before starting, confirm with the Next team which firmware/slot KS2
     multicore uses, and find a KS2 tester.
3. **KS1 only if wanted after that.**
   - First a 1-hour check that ISE 14.7 installs and runs in the VM.
   - Then a trial synthesis of the Dragon-only core for a real LUT number,
     before any port work.
   - Expect a reduced-feature KS1 build.

Not affected: all core RTL (CPU, SAM, VDG, PIA, FDC, tape) is board-independent,
and the sim/system gates stay the same. Only the board layer, the SRAM map,
the constraints and the build scripts differ per board.

M8 (Pi): KS1/KS2 reach the Pi through the accelerator GPIO header rather than
KS3's SPI link, so the M8 transport would need a variant.

## KS2 plan (after the decision)

* Build `BOARD=ks2` (issue 4 top/pins, 3:3:3 VGA, 2 MB SRAM map) with
  `MACHINE=d64`. One MMCM chain (14.218 MHz tick); the FB variant only if it fits.
* Budget: ≤ ~9.4k LUT (90 % of 10 400; above that, routing on the -1 part gets
  unreliable) and ≤ ~22 BRAM36.
* Expected:
  - BRAM fits after A1 (~13.5).
  - LUTs need about −3.8k from today's 13.2k. That would come from the WD2797
    diet (−1.5 to −1.9k), a minimal PicoRV32 configuration (about −0.7k), a SAM
    slim-down (about −0.5k), board glue (about −0.2k), and dropping the D32
    chain and the clock mux (small).
  - That gives about 9.5-9.9k, borderline. So the first step is measurement, not
    porting.
* Steps:
  1. After the M7 merge, the user runs one Vivado synthesis of the D64-only
     config targeting xc7a15tcsg324-1 for a real per-block LUT figure.
  2. Groundwork A1-A4 with the full XRoar gates (A1, A4 and the WD2797 diet
     benefit KS3 too).
  3. KS2 board top, SRAM map, package.
  4. Vivado by the user; a KS2 tester for hardware.
* Fallback if the LUTs still don't fit: drop the disk-formatting path (Write
  Track) and/or tape recording from the KS2 build only. Playback, disks,
  cartridges and SD browsing stay.

## Option: Pi Zero as the KS2 media manager (user question, 31 Oct)

* On issue 4 (and 5), all 28 Pi GPIO lines go straight to the FPGA
  (`accel_io[27:0]`; the Next core drives them as `pi_gpio_o/en`). So we can
  define our own fast parallel or SPI-like link on them, instead of the Next's
  UART.
* Replace the helper (PicoRV32 1.5k LUT + bus 0.3k + 10.5 BRAM36 + SD SPI,
  FatFs) with a small Pi port: Pi writes and reads SRAM; mount, pause and
  dirty-sector registers; OSD text in, key events out. About 300 LUT, no BRAM.
  - The net saving is about −1.5k LUT and −10.5 BRAM.
  - With the WD2797 diet that puts KS2 at about 9.3k LUT: it fits without
    dropping formatting or recording.
* Pi side: our M8 back end, the same media logic as fw/media.c (FatFs → Linux
  files). Media come from the Pi's own SD card; the Next's card could be read
  via the FPGA too if wanted. Speed is not an issue: images live in SRAM, and the
  Pi only loads them and writes them back (720 KiB in under 1 s even with GPIO
  bit-banging).
* Costs and limits:
  - every KS2 user then needs a Pi Zero fitted (Accelerated editions, or added);
  - boot time (Linux on a Pi0 takes several seconds; a bare-metal Circle build
    takes about 1 s);
  - it moves M8 earlier and changes its transport from KS3 SPI to GPIO;
  - hardware tests need a KS2 with a Pi.
* Verification: a C model of the Pi side in the Verilator board sim, as the
  helper firmware is tested today.
