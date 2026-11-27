# D32Next
Dragon 32/64, and Color Computer 1/2 FPGA core for the ZX Spectrum Next (KS3 currently)

A cycle-exact Dragon 32 (later 64 and CoCo 1/2) FPGA core for the ZX Spectrum
Next KS3 (PCB issue 5, Artix-7 xc7a35t-2), verified against the XRoar 1.12.1
emulator cycle by cycle.

Licence: GPLv3 (`COPYING`). Contains logic ported from XRoar (GPLv3), Greg
Miller's cycle-accurate 6809 core (BSD, modified) and a few official ZX Next
board files (GPLv3). **No ROM images are included**; supply your own (below).

User guide (installing and using the core on the Next): [docs/GUIDE.md](docs/GUIDE.md).

## Status (27 Oct 2026)

* Dragon 32 cold boot, keyboard (incl. ghosting), ROM cartridges, warm reset,
  DragonDOS 1.0/1.2a (WD2797, drive 0, 180K images), CAS tapes: bus trace and
  video identical to XRoar.
* KS3 board layer: HDMI 720x576 (genlocked 624-line, or 625-line frame-buffer
  fallback), 12-bit VGA, membrane + PS/2 keyboard, joysticks, audio, EAR/MIC,
  diagnostics screen. Builds meet timing in Vivado 2026.1; not yet run on
  hardware.
* Design record: `docs/ARCHITECTURE.md` (spec and decisions), `docs/BOARD.md`
  (KS3 board layer), `docs/ISSUES.md` (findings, deviations, open questions),
  `docs/TESTPLAN.md` (hardware test plan).

## Layout

| path | what |
|---|---|
| `rtl/mc6809i.v` | 6809E core (Greg Miller), single clock with E/Q enables; D32Next changes listed in its header |
| `rtl/sam6883.v` | SN74LS783/MC6883 SAM (port of XRoar `mc6883.c`; '785 variant by parameter) |
| `rtl/vdg6847.v` | MC6847 VDG (+ optional MC6847T1) and PAL padding (port of XRoar `mc6847.c`, `vdg_pal.c`) |
| `rtl/pia6821.v` | MC6821 PIA (port of XRoar `mc6821.c`) |
| `rtl/wd2797.v` | WD2797 + DragonDOS cartridge logic (port of XRoar `wd279x.c`, `vdrive.c`, `dragondos.c`) |
| `rtl/cas_player.v` | .CAS tape playback (as XRoar `tape.c`) |
| `rtl/dragon_core.v` | Dragon 32 machine glue; its header is the normative core interface |
| `rtl/board/` | KS3 top, board logic, HDMI encoder, constraints |
| `sim/sam`, `sim/vdg`, `sim/pia`, `sim/hdmi` | unit tests; SAM/VDG/PIA are run in lockstep with XRoar's own C code as a golden model |
| `sim/system` | whole-machine Verilator tests against XRoar traces (`make cmp`, `m2`, `cputest`, `cart`, `warm`, `ghost`, `dos`, `tape`) |
| `sim/board` | board-level tests (video, keys, media, frame buffer, diagnostics, DAC...), `make synth` (yosys) |
| `tools/xroar-ref` | patches + scripts building a headless, instrumented XRoar that writes the reference traces |
| `tools/vivado/build.tcl` | bitstream build (non-project mode; variants selectable at the top of the file) |
| `tools/next` | SD-card packaging for the Next firmware (`core.cfg`, `package.sh`) |

## Getting started (Linux)

Needs: Verilator 5.020+, gcc/g++, make, python3, yosys (synthesis estimates
only), and the XRoar 1.12.1 source tarball.

```
# 1. XRoar reference: unpack xroar-1.12.1 into ../ref/ (beside this repo),
#    or set D32_REF to the directory that holds it.
mkdir -p ../ref && tar xzf xroar-1.12.1.tar.gz -C ../ref
tools/xroar-ref/build.sh            # builds ../ref/xroar-build/src/xroar

# 2. ROMs (not included) into roms/:
#    d32.rom    Dragon 32 BASIC, 16 KiB, CRC-32 e3879310
#    ddos10.rom DragonDOS 1.0,   8 KiB, CRC-32 b44536f6  (ddos12a.rom d4041f0a optional)

# 3. Golden reference for the cold-boot test (not shipped, it embeds ROM
#    bytes): regenerate it with the reference build
tools/xroar-ref/run.sh --frames 70 --gzip --out sim/golden/d32_boot

# 4. Tests
make -C sim/sam test      # SAM vs XRoar mc6883.c (lockstep, randomised)
make -C sim/vdg test      # VDG vs XRoar mc6847.c + vdg_pal.c
make -C sim/pia test      # PIA vs XRoar mc6821.c
make -C sim/system cmp    # Dragon 32 boot: bus trace + frames identical to XRoar
```

Most other `sim/system` targets generate their XRoar reference on the fly via
`tools/xroar-ref/run.sh`. Long runs write large frame dumps; keep a few GB
free.

## Building the bitstreams (Vivado) and the release package

Vivado 2023.1 or later (the free Standard edition covers the KS3's
xc7a35t), GUI or batch. The helper firmware image is committed
(fw/helper_fw.hex), so no RISC-V toolchain is needed. Each build takes the
variant from Tcl variables set in the Tcl console (they stay set for the
session; `set D32_FB ""` undoes one) and writes `build/<dir>/ks3_top.bit`
plus reports inside the source tree.

1. Unpack the source zip (`D32Next-<version>-src.zip`, folder
   `core-<hash>/`). Start Vivado with no project open.
2. **Dragon:** Tools > Run Tcl Script... > `core-<hash>/tools/vivado/build.tcl`.
   Output `build/ks3/`.
3. **CoCo:** in the Tcl console `set D32_MACHINE coco`, then Run Tcl Script
   again. Output `build/coco/`.
4. **Fallback HDMI (fb):** `set D32_FB 1` (D32_MACHINE still coco) and run:
   `build/coco-fb/`; then `set D32_MACHINE dragon` and run: `build/ks3-fb/`.
   Finish with `set D32_FB ""`.
5. Each run ends with `D32Next: bitstream ... WNS=... WHS=...` in the Tcl
   console (and `build/<dir>/progress.log`). Both must be >= 0; otherwise it
   prints `WARNING timing not met` (see `build/<dir>/timing.rpt`) and that
   bitstream must not be shipped.
6. Never set `D32_ROM`/`D32_DOS` for a release: a standalone build bakes
   the ROM into the bitstream.
7. Copy the four `build/<dir>/ks3_top.bit` files (same folder names) into
   `build/` of the git checkout and run
   `sh tools/next/release.sh <version> build out`: `out/D32Next-<version>-KS3.zip`
   (no ROMs, `core.cfg` without `resource=` lines, `core3.bit` + `core.bit`
   per core) and `out/D32Next-<version>-src.zip`.

Batch equivalent: `D32_MACHINE=coco D32_FB=1 vivado -mode batch -source
tools/vivado/build.tcl`.

## Using other ROMs (enhanced BASIC, other revisions)

On the board the helper loads the machine ROMs from the first SD card that
has the core's folder: `machines/dragon/` (Dragon) or `machines/coco/` (CoCo). Copy any ROM
files there (Dragon BASIC 16 KiB, Dragon 64 IC17 + IC18 16 KiB each, DOS
8 KiB; CoCo Color / Extended BASIC and DOS 8 KiB each), e.g. an enhanced
or patched BASIC or another ROM revision. Then press F11, select **ROMs** and
press Enter: the ROM page shows one line per ROM with the file in use.
Enter on a line lists `default` (the standard file name) and every file of
the right size; Enter on one saves the choice and restarts the machine with
it (choosing the Dragon BASIC line makes it a Dragon 32, the D64 line a
Dragon 64). A Dragon 64 pair is found by name: the IC18 file is the IC17
file's name with its last `1` changed to `2` (`BAS64_1.ROM` + `BAS64_2.ROM`).
Back returns to the main menu. The choices are kept in
`d32next.cfg` (`rom=`, `d64rom1=`, `d64rom2=`, `ext=`, `dos=`), which can
also be edited by hand. A ROM whose CRC is unknown is used with a warning
on the menu. Choose `default` to go back to the standard ROMs (the Next
firmware's preloaded copies are used only under the default names).

## Notes for SAM / VDG hardware work

* `sam6883.v` and `vdg6847.v` are **behavioural ports of XRoar's models**,
  matched to XRoar tick for tick (including SAM VDG-mode "glitches", the
  MC6847 border/CSS pipeline, mid-line mode changes and Dragon PAL padding).
  They are not gate-level reconstructions of the silicon. Where XRoar
  simplifies, the RTL follows XRoar; those points are listed in
  `docs/ISSUES.md` (SAM/VDG sections).
* Time base: one `ce` per crystal tick (Dragon 32 14.31818 MHz, Dragon 64
  14.218 MHz; the KS3 board switches its clock with the machine);
  SAM cycle lengths 16/15/8/17/25 ticks; VDG line 912 ticks; signal
  semantics and the exact tick of every strobe are in each module header.
* `sim/sam` and `sim/vdg` drive the RTL and XRoar's C code with identical
  randomised stimulus and compare every tick. They are a ready-made way to
  check a new SAM/VDG design (or a captured hardware trace) against XRoar.
* For hardware evidence that disagrees with XRoar we would very much like to
  know: the spec rule is "XRoar wins unless we have hardware evidence".
