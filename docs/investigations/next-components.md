# Next "shared components" vs D32Next (investigation, 29 Oct 2026)

Phoebus Dokos listed components that "all cores should share": an in-core
FAT32 module that loads disk images, a default HDMI module, VGA and Scart
output, tape loading from the Pi0 (virtual and physical), CPU debugging from
the Pi0, internet via the ESP, and printer emulation (image and text file
output). He said their "not for commercial use" terms only mean "don't resell".

Sources searched (read-only), with greps for fat, sd, spi, hdmi, tmds, vga,
scart, csync, scandoubler, pi, uart, i2s, tape, esp, wifi, printer, debug and
busmon:

* **QL**: `ref/nextcores/QL Core/QL Core KS2/QL Core KS2.srcs/sources_1/`
  (top `ql_top_issue4.v`, modules under `imports/Sinclair QL/src/`).
* **BBC**: `ref/nextcores/BBC B and Master Core/` (BeebFPGA; Next top
  `src/xilinx/bbc_micro_spec_next_issue4.vhd`, plus `AtomBusMon/`).
* **Next**: `ref/next/ZX_Spectrum_Next_FPGA-master/cores/zxnext/src/`. This
  copy is a **partial** tree: 43 HDL files, with the top
  (`zxnext_top_issue5.vhd`), video/HDMI, audio, input, misc and PLLs. The
  machine itself (`zxnext.vhd`) is **missing**, and with it the Pi
  GPIO/I2S/UART, divMMC/SPI, the tape logic and the copper.
* **tbblue firmware**: not present (`ref/x.tgz` is a GitHub "access not
  enabled" JSON error, not an archive).

Area figures come from yosys 0.33 `synth_xilinx -flatten`, which is
indicative only (Vivado usually comes in 10-30 % lower). Others are estimates
from the code and are marked "est.".

## Summary table

| component | where | licence (as written) | GPLv3-OK? | recommendation |
|---|---|---|---|---|
| In-core FAT32 disk-image module | **none of the sources**. QL and BBC expose a raw SPI byte port, and FAT is done in guest-CPU software (QL-SD driver, MMFS ROM). The Next does it in NextZXOS/esxDOS. | n/a | n/a | **not available**: keep ours (PicoRV32 + FatFs). Ask the Next team which core has it, and for its source and licence. |
| Default HDMI | Spirkov `hdmi.vhd`/`hdmi.v`, `encoder`, `hdmidelay`, `hdmidataencoder.v` in all three cores. Next adds `hdmi_frame.vhd` (Albrecht, line buffer). Serialiser `hdmi_out_xilinx*.vhd` (Jadrijevic). | Spirkov: "non-commercial use". hdmi_frame: GPLv3. Jadrijevic: BSD-2. | Spirkov **no**. Others yes. | **keep ours** |
| VGA / Scart (15 kHz csync) | Next top: `scan_convert.vhd` and csync on hsync when the scandoubler is off. BBC: `mist_scandoubler.vhd`, `rgb2vga_scandoubler.vhd`, `retimer.vhd`. QL: 1024x768 VGA only, csync commented out. | scan_convert GPLv3; mist_scandoubler GPLv3; rgb2vga LGPLv3; retimer has no header | yes (except retimer: ask) | **keep ours**. We already do 31 kHz plus 15 kHz with csync. |
| Pi0 tape (virtual + physical) | Only a hook is present: the Next top has `ear_port_i xor not zxn_pi_fe_ear` (`zxnext_top_issue5.vhd:716`). The source of `zxn_pi_fe_ear` is in the missing `zxnext.vhd`. Nothing in QL or BBC. | top GPLv3 | yes (the hook) | **adopt-later** (M8): copy the *protocol* (a Pi GPIO driving EAR) and write our own RTL. Request the zxnext.vhd Pi/I2S section and the NextPi side spec. |
| CPU debug | AtomBusMon in the BBC tree, with an **MC6809 variant** (`AtomBusMon/src/MC6809CpuMon.vhd`, `BusMonCore.vhd`, AVR8 soft core, `cpu09l`). It runs over a UART on joystick pin 9 at 57600 baud, **not** the Pi0. No Pi0 debugger in any source. | AtomBusMon repo LICENSE.txt = GPLv3. cpu09l GPLv3. AVR8 files have no licence text. | yes (AVR8: confirm) | **adopt-later, but only as ideas and firmware code** (dis6809.c, command set). Build the HDL side into our helper. Don't import the AVR8 monitor. |
| ESP internet | Just a UART to `esp_rx_i/esp_tx_o`. QL `uart.vhd` (Liontakis). Next `zxn_uart0` (in the missing zxnext.vhd). | QL uart: GPLv3 | yes | **adopt-later** (natural for M6: the Dragon 64 6551 ACIA goes to the ESP). Our own ~150-LUT UART, or the QL one. |
| Printer emulation (image/text files) | **none of the sources** | n/a | n/a | **not available**: request it. Easy to do ourselves: capture the Dragon's printer port (PIA) in the helper and write to SD. |
| SD SPI / FAT (QL `spi.vhd`, BBC `spi.vhd`) | raw SPI byte masters | QL: GPLv3. BBC: no header (BeebFPGA = Stirling non-commercial) | QL yes | **keep ours** (equivalent, already in our helper) |
| Sigma-delta DAC (`dac.vhd`, QL + Next) | `src/audio/dac.vhd` | no licence or copyright notice | no (unclear) | **keep ours** (`sd_dac.v`, bit-identical) |

## 1. Licences (verbatim)

**Alexey Spirkov, HDMI** (identical in QL, BBC and the official Next:
`hdmi.vhd/.v`, `encoder.vhd/.v`, `hdmidelay.vhd/.v`, `hdmidataencoder.v`):

> `-- (c) 2016 Alexey Spirkov`
> `-- I am happy for anyone to use this for non-commercial use.`
> `-- If my verilog/vhdl/c files are used commercially or otherwise sold,`
> `-- please contact me for explicit permission at me _at_ alsp.net.`
> `-- This applies for source and binary form and derived works.`

**Mike Stirling / David Banks, BeebFPGA** (`bbc_micro_spec_next_issue4.vhd`,
`bbc_micro_core.vhd`): BSD-style, plus

> `-- * License is granted for non-commercial use only.  A fee may not be charged`
> `--   for redistributions as source code or in synthesized/hardware form without`
> `--   specific prior written agreement from the author.`

**GPLv3** (`either version 3 of the License, or (at your option) any later
version`): QL `spi.vhd`, `uart.vhd` ("Copyright (c) Theodoulos Liontakis
2015/2016"); QL top, `mdv.v`, `ipc.v` (Harbaum, Trucco, Liontakis); Next
`hdmi_frame.vhd` ("Copyright 2023 Alvin Albrecht") and `zxnext_top_issue5.vhd`;
`scan_convert.vhd` ("(c) 2012 d18c7db(a)hotmail ... GNU General Public License
version 3 or, at your option, any later version"); `mist_scandoubler.vhd`
(Harbaum); AtomBusMon `LICENSE.txt` (full GPLv3 text; the file headers say only
"Copyright (c) 2015/2019 David Banks"); `cpu09l.vhd` (John Kent, GPLv3+).
**LGPLv3**: `rgb2vga_scandoubler.vhd` (Chris McClelland). **BSD-2**:
`hdmi_out_xilinx*.vhd` ("Copyright (c) 2015 Davor Jadrijevic. Redistribution
and use in source and binary forms ... are permitted"). **No notice at all**:
`dac.vhd`, BBC `spi.vhd`, `retimer.vhd`, `rgb2vga_dpram.vhd`, and AVR8
(`AtomBusMon/src/AVR8`, "Designed by Ruslan Lepetenok", no licence line).

**Why "non-commercial" blocks GPLv3, whatever it is meant to mean.** GPLv3
§10 forbids imposing further restrictions on recipients' rights, and §4 lets
anyone charge for copies. "Don't resell" is exactly such a restriction, so a
combined bitstream could not be distributed under GPLv3 at all (§12). Phoebus
cannot fix this, because he is not the copyright holder. Two things would
work:

1. **Relicensing by the author**: Spirkov, or Stirling and Banks for BeebFPGA,
   states in writing (an updated header, or a signed or emailed statement we
   can keep in `docs/licences/`): *"I license hdmi.vhd, encoder.vhd,
   hdmidelay.vhd and hdmidataencoder.v under the GNU GPL version 3 or later
   (or the MIT/BSD licence), without the non-commercial condition."*
2. **An explicit additional permission for this project** is weaker. It must
   still allow *anyone* downstream to sell copies, which is what GPL requires.
   A permission limited to "D32Next may use it" is not enough.

In practice nothing in this list is worth that effort, because our own HDMI
is equivalent or better (§3).

## 2. Fit (xc7a35t: 20,800 LUT, 41,600 FF, 50 BRAM36, 90 DSP)

Today: 13,001 LUT (62.5 %), 6,610 FF, BRAM 43.5/50 (87 %), WNS +3.25 ns.

| component | LUT | FF | BRAM | DSP | clocks / pins |
|---|---|---|---|---|---|
| Spirkov HDMI (`hdmi`+data encoder+encoders, QL Verilog; yosys) | ~233 + 27 SRL | 61 | 0 | 0 | pixel clock + 5x/10x TMDS (QL: 64.7/323.5 MHz for 1024x768; Next/BBC: 27/135 MHz) |
| **ours** `hdmi_tx.v` (yosys, same flow) | ~607 + 27 SRL | 669 | 0 | 0 | clk_pix 26.94 MHz, 10:1 OSERDES in ks3_top |
| Next `hdmi_frame` line buffer | ~150 est. | ~100 est. | 2 (8K x 9 dpram) | 0 | CLK_14 in, ~27 MHz out |
| AtomBusMon MC6809 (AVR8 + BusMonCore + 8 comparators + 72-bit FIFO) | ~2,500-3,000 est. | ~1,200 est. | ~6 (AVR prog 9K x 16 = 4.5, data 2 KiB = 0.5, FIFO 1) | 0 | AVR clock ~16 MHz; UART pin; replaces the CPU (wraps `cpu09l`) |
| ESP UART (QL `uart.vhd` or own) | ~100-150 est. | ~80 | 0 | 0 | clk_sys; ESP RX/TX (+RTR/CTS) |
| Pi0 tape EAR hook | <10 | 2-3 | 0 | 0 | one `accel_io` GPIO, sync + XOR |
| Pi SPI mailbox (M8, ours, planned) | ~200-300 est. | ~150 | 0-0.5 | 0 | Pi as SPI master on `accel_io` |

* LUT: anything here fits (≤ +3k gives ~77 %).
* BRAM is the constraint. AtomBusMon's ~6 tiles would take us to ~49.5/50,
  and only fit after bram.md option D (ROMs from SRAM, -8 tiles). Swapping
  HDMI encoders saves ~400 LUT (2 % of the device), not worth a licence
  problem.

## 3. Functionality and quality vs ours

**HDMI.**
* Spirkov's module: 2-channel L-PCM at 32/48 kHz, ACR, AVI and Audio
  InfoFrames, 4:3/16:9 flag, and a 576p/480p VIC select (`I_576P_N` in the
  Next's VHDL version).
* Video timing comes from the host core:
  * The **Next** genlocks through `hdmi_frame` (an 8K x 9 line buffer,
    576p50/480p60 at 27 MHz, no frame buffer).
  * The **BBC** genlocks at 576p50 through `retimer` (24 to 27 MHz).
  * The **QL** uses a 1024x768 ~60 Hz VRAM frame buffer (not 50 Hz, not
    genlock).
* Ours does the same packet set: 576p50 VIC 17, genlock with 2x4 line
  buffers and no frame buffer, an FB fallback build, and 48 kHz from exact
  N/CTS at 26.94 MHz.
* Gain from switching: ~400 LUT. Loss: GPLv3, and our verification.
* Verification:
  * Ours: `sim/hdmi/tb.cpp` is an independent sink model that checks every
    symbol's legality, preamble/guard lengths, BCH parity by polynomial
    division, InfoFrame checksums, N/CTS vs the sample rate, and IEC 60958
    parity/status. It is also proven on the board.
  * Theirs: no self-checking test in any tree. BBC
    `simulation/hdmi/run_iverilog.sh` dumps symbols for eyeballing with
    `hdmi_decode.c`, and points at a path that no longer exists
    (`../../src/xilinx/hdmi/*.v`). In the QL, `dataencoder.i_aspect_169` is
    left undriven (yosys warning).
* **Ours is better verified and equivalent in features.**

**VGA / Scart.**
* The Next does 31 kHz via `scan_convert`, or 15 kHz RGB with csync on the
  hsync pin when the scandoubler is off. The BBC has two scandoublers. The QL
  has no 15 kHz.
* Ours: 31 kHz copy or 15.6 kHz + csync (F2 / config +1), scanlines, the
  same ADV7125/ODDR arrangement as the official top, and covered by
  sim/board `video`/`scan`.
* **Equivalent; keep ours.**

**FAT / disk images.**
* No HDL FAT module exists in these sources. Ours: FatFs R0.16 with
  FAT12/16/32, LFN, read/write, both SD slots, 4 drives + tape + cartridge,
  dirty-sector write-back, blank-disk creation, persistence in
  `/machines/dragon/d32next.cfg`, and sim/board `media`/`fmt`/`rec`/e2e.
* An in-core FAT32 state machine would need to beat that on BRAM (ours is
  12 tiles of helper RAM) to be worth considering. Ask to see it.

**Features we lack.**
* **Pi0 tape**: the Next only shows an EAR XOR hook. The virtual path (I2S
  or a streamed bit) is in the missing `zxnext.vhd`, and the Pi software is
  NextPi. Fits M8.
* **CPU debug**:
  * AtomBusMon is a real 6809 ICE: breakpoints/watchpoints on 8 comparators,
    single step, a trace FIFO, and a disassembler in AVR firmware. It talks
    over a UART on a joystick pin, not the Pi.
  * It **replaces** the CPU with `cpu09l`, which is not cycle-exact like
    ours. So it would need its bus-monitor side rewritten against our CPU's
    cycle enable anyway.
  * Better: about 300 LUT of comparators/step logic in `ks3_board`,
    controlled by our helper, shown on the OSD or sent over a Pi/ESP UART,
    using AtomBusMon's GPLv3 `dis6809.c`/`regs6809.c` and command syntax in
    the firmware.
* **ESP**: a UART only, trivial. Most useful once the Dragon 64 ACIA exists
  (M6).
* **Printer**: not in any source. Our own version would be about 1 day of
  work: snoop the printer strobe/data (PIA), buffer in the helper, and write
  `.txt` (and later `.pbm`/`.png` for graphics) to SD.

## 4. Recommendation

| component | decision | reason |
|---|---|---|
| In-core FAT32 module | **not available** (keep ours) | Not in QL/BBC/Next sources. Ours is complete and tested. Ask the Next team for the source, licence and which cores use it. |
| Default HDMI (Spirkov) | **keep ours** | Non-commercial licence, incompatible with GPLv3 unless Spirkov relicenses. Ours has the same features (audio, 576p50, genlock) and better verification. |
| Next `hdmi_frame` | **keep ours** | GPLv3 and usable, but it duplicates our genlock line buffer and costs 2 BRAM. |
| VGA / Scart / 15 kHz csync | **keep ours** | Same behaviour as the official top. `scan_convert` is GPLv3 if ever needed. |
| Pi0 tape | **adopt-later** (M8, own RTL) | Only a GPLv3 EAR-XOR hook is available. Get the zxnext.vhd Pi/I2S section and the NextPi protocol, and implement it compatibly. |
| CPU debug (AtomBusMon 6809) | **adopt-later** (firmware/C and ideas only) | GPLv3, but ~6 BRAM, its own CPU (not cycle-exact), and UART, not Pi. Put comparators in our board and use the helper as the monitor. |
| Pi0 CPU debug | **not available** | No HDL or protocol in any source. Request it. |
| ESP internet | **adopt-later** (M6+, own or QL GPLv3 UART) | A plain UART. Wire it to the D64 6551. |
| Printer emulation | **not available** | Not in any source. Request it, or write our own (helper + PIA snoop). |
| SD SPI / dac.vhd | **keep ours** | Ours are equivalent and GPLv3. dac.vhd has no licence. |

## 5. Staying "Next-standard" without their HDL

Interfaces and conventions are not copyrighted HDL, so match them and keep
our own implementation:

* **SD layout**: `/machines/dragon/core.cfg` with `resource=` pages (done),
  user media anywhere on either card, config in `/machines/dragon/`.
  FAT12/16/32 + LFN as the firmware expects.
* **Hotkeys and menus**: keep the Next conventions already adopted:
  * NMI (multiface) + digit for F-keys;
  * F1 / RESET held to reboot to the Next (`flashboot_256`, GPLv3);
  * F2 scandoubler, F7 scanlines, F11 / NMI+M core menu;
  * NMI held at start for diagnostics.
  Ask the Next team for any written core-menu guideline (key names, colours,
  layout) and match it in the OSD.
* **Pi protocol**: implement NextPi's documented side (GPIO pins on
  `accel_io`, the UART, the tape EAR line, and I2S if used) in our own RTL,
  so the same Pi0 image and commands work. Request the protocol
  documentation, or the zxnext.vhd Pi section as a GPLv3 reference.
* **ESP**: same pins and baud handling as the Next UART (`esp_tx_o`,
  `esp_rx_i`, RTR/CTS), so the stock ESP AT firmware works.
* **Licence hygiene**: only GPLv3/LGPLv3/BSD/MIT/ISC files go in the tree,
  each with its header kept, as now (BOARD.md "Licences").

## What to request from the Next team

1. The in-core FAT32 disk-image module: which core, the source, and the
   copyright holder and licence.
2. The full `zxnext.vhd` (Pi GPIO, I2S, UART, `pi_fe_ear`), or the NextPi
   protocol docs for tape streaming and CPU debugging.
3. The printer emulation implementation (core side and Pi side), with its
   licence.
4. Any core-menu/hotkey guideline document.
5. If they want Spirkov's HDMI used anyway: a written GPLv3 (or MIT/BSD)
   relicence from Alexey Spirkov himself. The project's view of what
   "non-commercial" means does not change the terms.
