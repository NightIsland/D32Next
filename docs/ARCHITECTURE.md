# D32Next — Architecture & Engineering Spec

Dragon 32/64 (and later CoCo 1/2) FPGA core for the ZX Spectrum Next.
Target: **KS3 board = PCB issue 5, Artix-7 XC7A35T-2CSG324C**; first hardware
test when the KS3 arrives (~Nov 2026).

Board reference (official, GPLv3): `Resources/ZX_Spectrum_Next_FPGA-master/cores/zxnext/`
* `src/zxnext_pins_issue5.xdc` + `src/zxnext_top_issue5.vhd` — KS3 pinout and top
  (`synth-zxnext/zxnext-issue5/*.xpr` confirms part xc7a35tcsg324-2).
* Issue 5 vs issue 4: VGA is 4:4:4 RGB via ADV7125 + 74ALVC574 with DDR pins
  (`vgaclk_o/vgaclkn_o`), SRAM is 2M×16 (`ram_addr_o[20:0]`), PS/2 pins moved,
  +3 FDC strobes on the bus. Everything else as issue 4.
* Reusable official blocks: `pll/A7-Issue-5/*` (50 MHz in), `video/hdmi/*`,
  `input/membrane/*` (membrane scan), `input/md6_joystick_connector_x2.vhd`,
  `input/keyboard/*` (PS/2), `misc/flashboot*.vhd` (reboot to another core slot).
* Multicore loading (firmware `tbblue-master/docs/extracores/extracoresinstructions.txt`,
  `src/firmware/app/src/cores.c`): `machines/<core>/core.bit` + `core.cfg` with
  `resource=FILE,PAGE`, `userfile=SUBDIR,DESC,PAGE,FLAGS,OFFSET` (user picks a
  file at launch) and `config=PAGE,OFFSET` (256-byte block: video/scandoubler/
  50-60/PS2/scanlines/speaker/HDMI-sound, userfile-selected flags, core path).
  16 KiB pages 0..31, **avoid 16, 18, 21**. 8.3 filenames. Public firmware only
  enables multicore on issue 2; fw v1.46 (in progress) reworks this — page
  numbers are parameters. **Decided layout:** D32 ROM page 0, D64 ROMs pages 1-2,
  cartridge `userfile` page 4, config page 3, DragonDOS disk image `userfile` in a
  contiguous range free of reserved pages (board agent proposes). Cartridges and
  disk images therefore come from the Next SD card with no core-side SD/FAT code.

Goal: **cycle-exact, XRoar-level emulation**. XRoar 1.12.1 (`Resources/xroar-1.12.1`)
is the behavioural reference; where XRoar and the datasheets differ, **XRoar wins**
unless we have hardware evidence.

This document is owned by the Architect thread. Feature agents build against it;
if a feature agent finds the spec wrong or ambiguous, it records the issue in its
report (and in `docs/ISSUES.md`) rather than silently diverging.

---

## 1. Ground rules

* **Language:** Verilog-2005 (synthesisable subset, Vivado + Verilator 5 clean,
  `default_nettype none`). No vendor primitives outside `rtl/board/`.
* **One clock domain for the machine.** All machine logic runs on `clk` with a
  clock-enable `ce` = one **crystal tick** (Dragon 32 14.31818 MHz, Dragon 64 /
  Dragon 200 14.218 MHz: the user's boards, 31 Oct; PAL CoCo 2 14.237534 MHz,
  NTSC CoCo 14.31818 MHz). On the KS3 the board switches clk_sys with the
  machine (docs/BOARD.md "Clocking"). In simulation `ce` is tied high. No derived clocks, no negedge.
  Video output (scan-doubler/HDMI) lives in its own domain behind a line buffer.
* **Time unit = crystal tick** (XRoar's "EVENT tick"; XRoar always counts
  14.31818 MHz ticks; a PAL Dragon 64 runs the same tick counts on a 14.218 MHz
  crystal, a Dragon 32 on 14.31818). 1 VDG clock = 4 ticks, 1 dot = 2 ticks, 1
  slow CPU cycle = 16 ticks, 1 scanline = 912 ticks, PAL frame = 312 × 912 =
  284 544 ticks (Dragon 32 50.32 Hz, Dragon 64 49.97 Hz).
* **Coding style:** minimalist. Don't extract single-use blocks into
  modules/functions unless it removes real duplication or complexity.
* **Licence:** the core ports XRoar logic (GPLv3) → the project is **GPLv3**.
  Greg Miller's 6809 (BSD) is compatible. ROM images are **never** committed;
  they are loaded at run time (sim: `roms/`, hardware: SD card).

## 2. Repository layout (`/home/claude/d32next`, mirrored to `Projects/D32Next`)

```
docs/            ARCHITECTURE.md (this), ISSUES.md, per-module notes
rtl/             machine RTL (board-agnostic)
  mc6809i.v      Greg Miller cycle-exact 6809 core, modified for clock enables
  sam6883.v      SAM            (owner: SAM agent)
  vdg6847.v      VDG + PAL padding (owner: VDG agent)
  pia6821.v      PIA            (owner: PIA agent)
  dragon_core.v  machine glue   (owner: Architect / integration)
rtl/board/       board tops (KS3 when pinout known), video out, SD, I/O
sim/             Verilator testbenches; sim/<module>/ for unit tests
tools/           scripts (ROM conversion, XRoar reference harness, trace diff)
roms/            local ROM images (git-ignored)
```
Each feature agent owns only its files; shared files are edited by the Architect.

### Rebuilding the workspace (after a container reclaim)

Everything outside the repo lives in `$D32_REF` (default `/home/claude/ref`)
and in the untracked `roms/`; a reclaim wipes both.

Fast path: the snapshot on the Mac, `Projects/D32Next/workspace/` (`ws.tgz.00`,
`.01`, ... + `SHA256SUMS`; private: ROMs and disks; made by `sh
tools/setup-env.sh snapshot DIR` after a rebuild or a toolchain change):
1. Restore the repo from `D32Next/backup/d32next.bundle` (Mac) to
   `/home/claude/d32next`.
2. `device_stage_files` with paths
   `/Users/IanW/Desktop/Projects/D32Next/workspace/SHA256SUMS` and every
   `.../workspace/ws.tgz.NN` (list them with `device_list_dir`; at most 50 files /
   500 MB per call: 27 Nov = 25 files, 466 MB, so split it in two calls if it grows); they land in
   `/mnt/user-data/uploads/Projects/D32Next/workspace/`.
3. `sh tools/setup-env.sh restore /mnt/user-data/uploads/Projects/D32Next/workspace`:
   checks SHA256SUMS, unpacks `ref/`, `gatecache.txt` and `d32next/roms`
   into /home/claude and installs the saved `ref/debs` (verilator, yosys and
   their dependencies; no network needed).  Add the Resources directory as a
   third argument to rebuild anything the snapshot lacks; without a valid
   snapshot that argument makes it the full rebuild below.
4. `rm -rf sim/*/build`; the restored gate cache makes the first smoke mostly cached.

Full rebuild (~15 min plus the first uncached smoke):
1. Restore the repo as above.
2. Copy the Mac's `Projects/D32Next/Resources` into the container (one
   tarball, `device_stage_files`; then delete the tarball on the Mac), e.g. to
   `/home/claude/resources`.  `Resources/OS-9/TandyOS9` (= `~/mnt/TandyOS9`)
   must be at `RESOURCES/TandyOS9`.
3. `sh tools/setup-env.sh /home/claude/resources`: apt verilator 5.020 + yosys
   0.33 + yosys-plugin-ghdl + ghdl-gcc (sim/board synth/depth),
   mtools + dosfstools (SD card images), gcc-riscv64-unknown-elf + picolibc (fw/); `$D32_REF/xroar-1.12.1`, `xroar-build` (0001-0009), `xroar-build-m12`;
   `os9`, `os9-tandy/l1-v*`, `tmgtest`, `nitros9-src/nitros9` (ded6a14),
   `tools/bin` (lwtools 25681f7, ToolShed 8b8d608 os9/decb, asm6809 2.17),
   `tools/txt2bas` (1.22.3), `next`, `nextcores`, `dw`; and `roms/` (d64_1 =
   84F68BF9).  The script's header lists the source of every item; it is
   idempotent (delete a directory to rebuild it).  Worktrees: `ln -s
   /home/claude/d32next/roms roms`.
4. `rm -rf sim/*/build`, then `sh tools/gates.sh smoke`.  Without a snapshot
   the gate cache (`/home/claude/gatecache.txt`) is gone, so the first smoke
   runs every gate (27 Nov: see docs/progress/envsetup.md for the time).
Not rebuilt: ZEsarUX (`/home/claude/chernandezba`, installer emulator test only).

## 3. The 6809 (`rtl/mc6809i.v`)

Greg Miller's core with the three edge-triggered blocks converted to clock enables:
ports `clk`, `e_fall`, `q_fall` replace `E`, `Q`. All registers latch on `e_fall`
(end of bus cycle). Interrupt/HALT/NMI sampling was moved to `e_fall` to give
XRoar's interrupt rule (§4); `q_fall` now only feeds DMABREQ (tied off on Dragon).
All D32Next changes to the core (timing, dead cycles, flag fixes, SWI3 vector
bug) are listed in its header; each is justified by a measured XRoar divergence
and covered by `make cputest`. Since d296084 the core matches XRoar's MC6809 for
everything XRoar models: all undocumented opcodes/postbytes (NGC, XDEC, $18,
$1B, $38, $3E, $8F/$CF, XADDD/U, HCF), prefix chains (first prefix wins),
undefined TFR/EXG codes, XRoar's NMI arming rules, no interrupt check after a
vector fetch, HALT/SYNC/CWAI interplay. Not modelled by XRoar and left as Greg's:
BA/BS/AVMA/BUSY/LIC/DMABREQ. Real-6809 captures would settle remaining doubts. `ADDR`, `RnW`,
`DOut`, `BA`, `BS` are combinational from state and become valid in the clock
after `e_fall`. `D` must be stable during the `e_fall` clock.

## 4. Timing model (matches XRoar `dragon.c::cpu_cycle`)

For every CPU bus cycle with address A on the bus:

1. **Cycle start** (first tick after the previous `e_fall`): SAM decodes A
   → `S`, RAM row/col; SAM **control-register writes take effect here**
   (XRoar applies them in `mc6883_mem_cycle` before advancing time); the cycle
   length `n` is chosen (rate logic below).
2. **During the cycle** all other machine events run in tick order (VDG HS/FS,
   VDG fetches, PAL padding, tape, etc.).
3. **Cycle end** (`e_fall`, last tick of the cycle): IRQ/FIRQ lines are
   evaluated, then the data transfer happens: RAM read/write, PIA read/write
   (with side effects), cartridge access. CPU latches read data.

SAM cycle lengths (`mc6883_mem_cycle`):
```
fast_cycle = R[1] | (R==01 & !(is_RAM | is_IO0))      is_RAM = !A15 | (TY & !FFxx)
prev slow, this slow  : 16          prev slow, this fast : 15 (running_fast=1)
prev fast, this fast  : 8  (extend_slow_cycle ^= 1)
prev fast, this slow  : 17, or 25 if extend_slow_cycle (then clear); running_fast=0
```
**Interrupt rule (decided, from XRoar measurement):** the CPU's IRQ/FIRQ/NMI
view is the PIA/cart line value at the *end* of each cycle (after all events up
to and including the `e_fall` tick, before that cycle's data transfer). An
interrupt is taken after an instruction iff the line was asserted at the end of
the instruction's second-to-last cycle. The PIA raises `irq` 14 ticks after the
active edge (already in `pia6821.v`). The glue registers the lines at `e_fall`
and feeds the 6809 core so that its internal latch pipeline yields exactly this
rule; any adjustment to `mc6809i.v` sampling depth is made by the integration
owner and must be proven on the bus trace (vector-fetch ticks).

**Reset/phase (decided, from XRoar cold boot):** SAM/VDG/PIAs start together at
tick 0, VDG at scanline 0. First CPU cycle ends at tick 16 (dead cycle $FFFF),
vector reads at 32/48, first opcode fetch at 80. HS falls at 912·n.
SAM rate writes take effect from the following cycle.

## 5. Memory

* 64 KiB RAM as **true dual-port BRAM** inside the core: port A = CPU (access on
  `e_fall` per §4), port B = VDG fetch. No arbitration needed.
* SAM translates CPU and VDG addresses to physical RAM addresses exactly like
  XRoar (`RAM_TRANSLATE_ROW/COL`, M/P/TY, RAS0/RAS1). Physical index =
  `{bank(RAS1), Zcol, Zrow}` folded onto the 64 KiB array per `ram.c`
  (Dragon 32: 32 KiB fitted, Dragon 64: 64 KiB).
* ROMs (BASIC 16 KiB D32 / 2×16 KiB D64, cartridge 16 KiB) in BRAM with a write
  port for the loader. Sim: `$readmemh`/C++ preload.
  M5h: on the KS3 firmware builds the core reads them from the board's SRAM
  instead (`dragon_core` XROM = 1, port `xm_*`, served before each cycle's
  `e_fall`; BOARD.md "ROM port"); the STANDALONE build keeps the BRAMs.

## 6. Module contracts

### 6.1 SAM — `sam6883.v` (port of `mc6883.c`)
```
input  clk, ce, reset
input  [15:0] a; input rnw            // CPU bus (valid from cycle start)
output [2:0]  s                       // device select (combinational, '783 table)
output        cycle_start, e_fall, q_fall   // one-clk strobes (ce-qualified)
output        e, q                    // waveforms (observation/peripherals)
output        ram_we_n, ras0, ras1; output [7:0] zrow, zcol   // CPU RAM addr
input         vdg_fetch               // one-clk: VDG wants the next byte
output [7:0]  vrow, vcol              // VDG RAM address for that byte (comb.)
input         hs_n, fs_n              // from VDG (edge actions per mc6883.c)
output [15:0] cr                      // control register (debug/snapshot)
```
* Port the vcounter network (B3_0, XDIV2/3, B4, YDIV2/3/4, B15_5, GROUND) **including
  the "glitch" behaviour** in `update_from_register`, HS-fall clear modes
  (CLR4/CLR3/CLRN) and FS-rise preset. `vdg_fetch` = one byte (`vdg_bytes(1)`).
* In fast rate the VDG gets the CPU's row/col (XRoar behaviour).

### 6.2 VDG — `vdg6847.v` (port of `mc6847.c` + `vdg_pal.c`)
```
input  clk, ce, reset
input  [2:0] gm; input ag, css        // from PIA1 PB7..PB3 (applied when PIA writes, §4)
output       vdg_fetch                // to SAM: fetch one byte now
input  [7:0] vdata                    // RAM data for the fetch (1 clk later)
output       hs_n, fs_n               // to SAM and PIA0 CA1/CB1
output [3:0] pixel                    // XRoar colour index (vdg_colour enum), one per tick
output       pix_valid, line_start, frame_start, in_padding   // for video out
input        pal, pal_hs_inhibit      // Dragon 32: pal=1,inhibit=0; D64: 1,1; CoCo NTSC: 0
```
* Horizontal (ticks from HS fall): tWHS 64, tBP 70, tLB 120, tAV 512, tRB 112,
  tFP 34 → 912. Vertical: VBLANK 0..12, top border 13..37, active 38..229,
  bottom border to 255, retrace to 261. FS falls at HS-fall of line 230,
  rises at HS-fall of line 0.
* Fetch: 32-byte modes fetch byte k at tick 184+16k (k < 42); 16-byte modes at
  200+32k (k < 22); only on active lines. Data byte gets Dragon attribute bits
  as `vdg_fetch_handler`: ¬A/S = D7, INV = D6, ¬INT/EXT = PIA1 PB4 (GM0).
* Rendering exactly as `render_scanline` (2-bit granularity, CSSa/CSSb pipeline,
  border colour rules, mid-line mode changes, mode-change side effects of
  `mc6847_set_mode` incl. row preset). Font from `font-6847.h`.
* PAL padding exactly as `vdg_pal.c` with Dragon values stop_0 = 262/delay 25,
  stop_1 = 254/delay 25 (counted HS falls since FS rise); VDG frozen while
  padding; padding lines are black; HS generated (fall, rise +64) unless inhibit.

### 6.3 PIA — `pia6821.v` (port of `mc6821.c`)
```
input  clk, ce, reset
input  cs; input [1:0] rs; input rnw; input [7:0] din; output [7:0] dout
input  access                          // = e_fall & cs : perform the access now
input  [7:0] pa_in, pb_in; output [7:0] pa_out, pb_out, ddra, ddrb
input  ca1, cb1, ca2_in, cb2_in; output ca2_out, cb2_out
output irqa, irqb
```
Model XRoar's `in_sink/in_source/out_sink/out_source` pin semantics so port reads
match XRoar (Dragon uses them for keyboard and RAM-size sense).

### 6.4 Machine glue — `dragon_core.v` (Architect)
**As built:** the port list and semantics in the `dragon_core.v` header are
normative. Reset contract: assert reset >= 2 clks; the first clk after release is
tick 0 (cold boot only is defined).

Dragon memory map via SAM S; PIA0 @S=4 (A2 ignored on D32 per `relaxed_pia0_decode`
rules), PIA1 @S=5; IRQ = PIA0 irqa|irqb, FIRQ = PIA1 irqa|irqb; keyboard matrix
(Dragon layout) on PIA0 PA0-6/PB0-7; PA7 = joystick comparator; PIA1 PB7..3 → VDG;
DAC PA2-7; single-bit sound PB1; cassette PA0/CA2; cartridge on S=3/S=6 + CB1.

## 7. Verification strategy

1. **Unit tests** per module (Verilator), each with its own `sim/<module>/` and
   `make test`. Where practical, compare against XRoar's C code compiled as a
   golden model with the same stimulus.
2. **XRoar reference harness** (`tools/xroar-ref/`): headless XRoar build with
   patches that emit (a) a **bus trace** — one line per CPU cycle:
   `tick A RnW D` (tick = crystal tick at cycle end, decimal), and (b) **frame
   dumps** — per line, 912 bytes of colour indices, lines from FS rise, PAL
   padding included.
   Implemented: `tools/xroar-ref/` (see its README). Golden cold boot:
   `sim/golden/d32_boot/` (70 frames; `OK` complete at frame 64).
   **Decided:** XRoar's lazy VDG fetches are not reproduced — the RTL fetches at
   the true tick. Frame comparison skips bytes the XRoar event trace marks
   HAZARD, and frames with R1=1 (fast rate). Outside the picture the RTL's
   `pixel` output must equal XRoar's dump values (0 in blanking, 8 in padding)
   so dumps compare byte-for-byte; video-out uses the blank flags, not `pixel`.
3. **System test**: the Verilator model of `dragon_core` emits the same two
   formats; `tools/tracediff` reports the first divergence. Milestones are
   "identical bus trace for N frames" and "identical frame dumps".

### 6.5 CoCo (M7)
`dragon_core` parameter COCO = 1 (with COCO_PAL, VDG_T1) makes the machine a
64K Tandy CoCo 1/2 as XRoar's coco.c; the RS-DOS cartridge is wd2797.v with
RSDOS = 1.  The board builds a separate bitstream per family (docs/BOARD.md
"CoCo bitstream", docs/ISSUES.md M7, docs/investigations/split.md).

## 8. Milestones

* **M1 — DONE (191febb)** Dragon 32 boots to `OK` in simulation; bus trace and frame dumps
  identical to `sim/golden/d32_boot` for all 70 frames (same RAM init pattern).
* **M2 — DONE** (`PRINT 1+1` identical, 150 frames) Keyboard input (scripted in sim) matches XRoar.
* **M3 — DONE in sim (76b4bc7..0679de7)**, see `docs/BOARD.md`. Decisions:
  clk_sys 28.4375 MHz (+53 ppm), clk_pix = 18/19 clk_sys; output is a genlocked
  720x576p, **624 lines**, 49.97 Hz (no frame buffer, no tearing) — accepted
  (pkg2: Dragon 32 on a second chain, 28.6376 MHz, +42 ppm, 50.32 Hz);
  sink compatibility is a hardware test item (fallback: 625-line output that
  absorbs the extra line in vertical blanking). **HDMI encoder: replace the
  official non-commercial-licensed files with our own GPLv3 TMDS/HDMI encoder**
  (M4a). **SRAM layout revised:** firmware allows pages 0..31 but only even
  256 KiB blocks survive a core reboot, so everything lives in pages 0-15:
  disk image 0-11 (180 KiB single-sided 40-track DragonDOS), ROM 12-13 (D64 uses
  both), config 14, cartridge 15. Larger disks need firmware support for pages
  >= 32 (question for the Next team, v1.46). Board top for KS3 (issue 5, starting from `zxnext_top_issue5.vhd`): video out (scan-doubled
  VGA + HDMI 720×576@50), Next membrane + PS/2 keyboard, joysticks, audio.
* **Vivado status:** run 2 (5790a4d, Vivado 2026.1) meets timing, c1_sys WNS
  +0.633 ns, 6-minute build. **Decided:** add margin with multicycle-2
  constraints on provably ce-only flop-to-flop paths (audited, sim-checked), not
  SAM pipelining. VDG soft reset follows XRoar (SAM reset stops VClk on real
  hardware).
* **M4a — DONE (aecf09e, b4498fd, 44d3016):** ROM cartridges (XRoar ROM cart,
  CART autorun timing), warm reset, own GPLv3 HDMI/TMDS encoder with audio.
  `dratrs.bin` is SuperDOS E7T, not DragonDOS 1.0 — M4 DOS work needs a ROM
  XRoar knows.
* **M4** Cartridges (ROM pack from SD), then DragonDOS cartridge + WD2797 with
  disk images on the Next SD card; cassette (.CAS from SD; EAR/MIC real tape).
* **M5** Dragon 64 (ACIA, ROM banking, 64K), CoCo 1/2 (NTSC timing, keyboard
  layout), SD-card integration (OSD menu and/or Pi accelerator).

## Friday 30 Oct test build (decided 26 Oct)

* Vivado run 3 (701965a): c1_sys WNS +6.0 ns, multicycle applied; safety net.
* Media for Friday: chosen at core launch via firmware `userfile`. Disk
  (userfile 1, flag +17) and tape (userfile 2, flag +18) share SRAM pages 0-11 —
  choose one. Cart userfile 0 page 15. Core reads media through the `dsk_*`
  port (DOS agent owns it; CAS player multiplexed in at merge).
* Priorities: CAS tape from SD > EAR/MIC. **Run-time media selection** (SD/FAT
  browser + OSD while the Dragon runs) is the next major milestone after the
  test weekend: a **media service** behind one block protocol with two back
  ends — (1) FPGA helper (PicoRV32 + C firmware + FatFs) owning the Next SD
  card, primary, works on every Next; (2) optional Pi Zero accelerator, which on
  KS3 connects over a dedicated SPI interface (not the old UART) on `accel_io`:
  Pi as SPI master polling an FPGA-side mailbox, plus an attention GPIO, in the
  spirit of the BBC core's Tube link (PiTubeDirect). Pi adds network/WAV/library
  features. Both remove the SRAM sharing: all 4 MB SRAM usable at run time,
  4 drives, DS/80-track images, write-back to SD, tape+disk+cart together.

## M5 media service (specified 27 Oct)

See `docs/MEDIA.md`: PicoRV32 helper SoC + FatFs firmware in the board layer,
both KS3 SD slots (internal = OS files, external = user content; CS mapping
kept configurable until confirmed), images resident in SRAM with dirty-sector
write-back, 4 drives, run-time OSD menu with core pause, Pi back end later.

## Interruption guards (from 26 Oct)

* `tools/backup.sh` snapshots every branch, worktree and uncommitted change into
  refs/wip/auto-* and writes one bundle; the Architect copies it to the Mac
  (`D32Next/backup/d32next.bundle`) after every milestone and on each watchdog.
* Watchdog: a `send_later` check-in every 120 min (self-rescheduling) runs the
  backup and resumes agents stopped by limits/restarts.
* **Default for every agent thread (user, 31 Oct).** Each agent brief carries the
  block below, and the Architect checks it is in place soon after launch:
  1. `docs/progress/<name>.md` exists from the first commit (≤60 lines). It
     starts with a "Resume after interruption" checklist: `rm -rf sim/*/build`,
     check the summary files and the last commit, restart remaining runs. Then:
     done / in progress / next / exact re-run commands / gates passed / pitfalls.
     Update it before any run longer than ~20 min.
  2. Commit at least every 30-40 min; WIP commits allowed.
  3. Runs longer than ~2 h use `setsid nohup ... &`; logs stay in the worktree
     (sim/gates/ or sim/*/out_*), never /tmp.
  4. Gate scripts are restart-safe: skip what is already PASS in a summary file
     and write each result as soon as it is known.
  5. When resumed, read the progress note first and continue; don't redo
     finished work.
  The Architect also adds the agent to the watchdog prompt (name, ID,
  worktree, progress note) and runs `tools/backup.sh` + copies the bundle to
  the Mac when the agent starts and at each milestone.
* Chat archive: a separate, private git repository in
  `/home/claude/d32next-archive` (procedure in its `HOWTO.md`, position in
  `STATE`), never pushed to GitHub; `tools/backup.sh` bundles it for the Mac. Append new turns weekly (user, 6 Dec; was daily),
  via a short-lived agent; copy the archive to the Mac with the backup.
* Concurrency: one agent at a time (user, 6 Dec: weekly usage limit; was 2);
  agents keep tool output small. See CLAUDE.md "Usage economy".
* Tape branch merged into master (f29d911); integration complete at ff62f01:
  all sim/system, sim/vdg, sim/hdmi and sim/board gates green; own GPLv3 DAC
  (sd_dac.v) replaces the unlicensed dac.vhd. Media arbitration: tape_present
  selects the CAS player, else the WD2797, on the single dsk_* port.

## Decision: Next shared components (29 Oct, user agreed)

Be "Next-standard" in behaviour, not in code: same SD layout, hotkeys/menus,
NextPi protocol and ESP pins, implemented in our own GPLv3 RTL/firmware. Keep our
HDMI, VGA/Scart, DAC and FatFs helper. Spirkov's HDMI and BeebFPGA files are
non-commercial-only and stay out unless their authors relicense in writing.
Pi0 tape/debug, ESP and printer: our own implementations when their milestones
come (M8, M6+). Details: docs/investigations/next-components.md.

## Friday test package (built 27 Oct, user's Vivado 2026.1, from 40855a8)

| build | dir | c1_sys WNS | WHS | LUT | BRAM |
|---|---|---|---|---|---|
| A main (624-line genlock) | build/ks3 | +3.97 | +0.070 | 8928 | 26 |
| B HDMI fallback (625/27 MHz FB) | build/ks3-fb | +3.72 | +0.036 | 8993 | 25.5 |
| C standalone (ROMs in BRAM) | build/ks3-sa | +3.18 | +0.073 | 8953 | 32 |

Packaged on the Mac: `D32Next/D32Next-KS3-test.zip` (machines/dragon +
machines/dragonfb + TESTPLAN.md) and `D32Next-KS3-standalone-PRIVATE.zip`
(machines/dragonsa; contains ROMs — tester only). Build D (standalone + FB)
not built.

## M5c test package (built 27 Oct 23:59, user's Vivado, from d31dc64)

| build | dir | WNS | WHS | LUT | BRAM |
|---|---|---|---|---|---|
| A main + helper/SD menu | build/ks3 | +1.767 | +0.016 | 11118 | 43.5 (87 %) |

No unconstrained endpoints. Packaged on the Mac: `D32Next/D32Next-KS3-M5c-test.zip`
(= `SDcard-M5c/`: machines/dragon with core.bit, core.cfg, ROMs, test media, and
TESTPLAN.md). Not sent: the user will send the tester one package on Fri 30 Oct with the latest build then (target: M5c + M5e, M5f if ready; build A, plus FB fallback if time). No FB/standalone
rebuilds of M5c yet. A first run at 23:45 used stale source on the Mac (kept as
build/ks3-old-src-2345); the Mac source is now copied from git (`git archive`)
before each build.

## friday-cp2 Vivado build (28 Oct 20:23, user's Vivado)

Build A: WNS +3.252 ns, WHS +0.079, 0 unconstrained; 13 001 LUT (62.5 %), 6 610 FF,
BRAM 43.5/50 (87 %). The deep yosys paths (fdc.hr, mp_rbw) are not among the
worst Vivado paths. Packaged: Mac `D32Next/D32Next-KS3-cp2.zip` = `SDcard-cp2/`
(+ TESTPLAN 13a New disk/DSKINIT, 13b New tape/CSAVE). Output kept in
`core/build/ks3-cp2`. This is the package for Tim unless something newer is gated.

## Resume point (2026-10-28 21:00) — checkpoint friday-cp2

Master = tag `friday-cp2`: M5c + M5e + M5f + M5g, all gates pass; this is the
Friday build (feature freeze; see ROADMAP). Mac `core/` holds exactly this
source. No Vivado build since M5c; check fdc.hr / mp_rbw slack (yosys ~32 levels).

## Earlier resume point (2026-10-28 15:50) — checkpoint friday-cp1

Master = tag `friday-cp1` (19b2d1f): M5c + M5e + M5f merged, all gates pass;
no Vivado build of M5e/M5f yet (user builds on Fri 30 Oct). Mac `core/` holds
exactly this source; previous build output kept as `build/ks3-m5c-d31dc64`.
Next steps and the Friday procedure: docs/ROADMAP.md "Checkpoint and Friday
plan". To resume after an interruption: read ROADMAP, `git tag -n`, the newest
docs/progress/*.md, and the chat archive's STATE.

## Resume point (2026-10-26, paused by weekly usage limit until 2026-10-30 20:00)

* `main` = 9dfb103 (all gates green). Unfinished M4b-prep work (multicycle-2
  audit/constraints, VDG soft reset, sim checks) is saved as commit
  `refs/wip/m4b-prep` (0a2bc25) — unverified; resume it, don't merge blindly.
* Backup on the user's Mac: `D32Next/backup/d32next.bundle` (full history incl.
  the WIP ref; `git clone` it) and `backup/d32next-roms.tgz`. Synced sources:
  `D32Next/core/` = 9dfb103. XRoar reference source: `Resources/xroar-1.12.1`
  (rebuild with `tools/xroar-ref/build.sh`).
* ROMs (user, `Resources/roms/`, CRC32): d32 e3879310, ddos10 b44536f6,
  ddos12a d4041f0a, dplus49b 7c6dfca8, alpha-basic 84f68bf9 (= XRoar d64_1),
  alpha-boot-v1.0 c3dab585, CoCo bas13 d8f4d15e, extbas11 a82a6254,
  RSDOS disk11 0b9c5415. d64_2 17893a42 rebuilt from the CoCo2 core.
* Next steps, in order: (1) finish M4b-prep, user runs Vivado (first build for
  KS3); (2) DragonDOS: WD2797 port of XRoar wd279x.c + DragonDOS cart + disk
  image in SRAM pages 0-11, verified vs XRoar with ddos10/ddos12a;
  (3) cassette (.CAS from SD + EAR/MIC); (4) Dragon 64; (5) CoCo 1/2.
