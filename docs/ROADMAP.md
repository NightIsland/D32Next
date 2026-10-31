# D32Next roadmap (agreed with the user 27 Oct 2026; updated 28 Oct)

Done: M1-M4 (Dragon 32, cartridges, DragonDOS, tape, KS3 board), M5a (helper
SoC/SD/OSD), M5b (core multi-drive/pause/dirty), M5c (media manager),
M5e (disk formatting), M5f (tape recording to .CAS).

## Status 31 Oct

* **Tim (tester) has the 27 Oct package** (builds A/B/C, firmware-loaded media,
  pre-menu), not friday-cp2: it tests the basics (install, boot, video, keys,
  joystick, sound, DOS/tape via firmware). His second package will be the latest
  code below, which is close to the Dragon release candidate.
* Master now = m5h merged (M5d, M6 Dragon 64, single cold start, M5h). Vivado:
  WNS +2.116, 13.1k LUT, BRAM 71 %.
* Next (small, before package 2): helper RAM packing (~-6 tiles); per-machine
  tick (D32 14.31818, D64 14.218) via MMCM DRP at the machine-change cold reset.
  **Done on branch pkg2** (docs/progress/pkg2.md, ISSUES "pkg2"): helper as ten
  1K x 32 banks; the tick by a second MMCM chain + BUFGMUX_CTRL instead of DRP
  (D32 28.637566 MHz, +42 ppm, clk_pix +0.483 % vs 27 MHz, 50.32 Hz). Vivado
  confirmation build pending.

**pkg2 Vivado (31 Oct, core-pkg2 = master 8fabd38 code):** main build WNS +3.060 ns
(D32 chain, c3_sys 34.919 ns) / +3.309 ns (D64 chain), WHS +0.070; 13 167 LUT (63 %);
**BRAM 29.5/50 (59 %)**, helper 10 RAMB36 + 1 RAMB18 as intended; clocks as designed
(c3_sys 28.638 MHz, c4_pix 27.130 MHz); chain A/B clock pairs "Exclusive Groups";
DRC warnings only (DSP pipelining, IO buffering). FB build (D32_FB=1): WNS +4.155 (D32) / +4.404 (D64), WHS +0.036, BRAM 29 (58 %), clk_pix 27.000 MHz.
**Tester package 2** (Mac `D32Next/D32Next-KS3-pkg2.zip` = `SDcard-pkg2/`): cores "Dragon 32/64" (genlock) and "Dragon HDMI-FB", ROMs incl. D64 pair (IC17 84F68BF9) and ddos12a, test media, TESTPLAN with 18f.

## Checkpoint and Friday plan (historical)

* **Checkpoint `friday-cp2`** (git tag; source on the Mac in `D32Next/core/`
  and as `D32Next/d32next-src-friday-cp2.tgz`): M5c + M5e + M5f + M5g (CUE
  playback) + the VDG mid-row validation, every gate passing. **This is the
  Friday build.** `friday-cp1` (19b2d1f, without M5g) stays as a fallback.
* **Feature freeze for Friday (Architect, 28 Oct):** M5d (ROMs from SD) is NOT
  going into Tim's build: it changes the boot path, and this is the first run on
  real hardware, so the firmware-loaded ROMs (already proven in sim) stay. M5d
  is developed on its own branch and merged after the hardware test.
* **Fri 30 Oct:** the Architect copies the newest checkpoint to the Mac's `core/`;
  the user runs Vivado (build A; plus the HDMI fallback, `D32_FB` = 1, if time);
  the Architect checks timing/BRAM and packages `SDcard/` + TESTPLAN for Tim.
* **Watch:** BRAM was 87 % on the M5c build (helper 48 KiB is the bulk); LUTs
  ~14.2k by yosys estimate (Vivado gave 11.1k for M5c's 12.7k estimate). M6/M7
  may need the helper RAM trimmed or moved to SRAM.

## After Friday (in order)

1. **HW:** fixes from Tim's test (SD slot mapping, video, keyboard...).
2. **M6 Dragon 64**, then **M7 CoCo 1/2**.
3. **M9 OS-9** validation (release gate) + MMU/2 MB and HD6309 investigations.
4. **M8 Pi Zero** back end, then **release**.

## Milestones

| # | milestone | content |
|---|---|---|
| M5c | media manager (done 27 Oct) | menu mount/swap disks, tapes, carts; disk write-back; remembered mounts |
| M5e | **disk formatting** (done 28 Oct, merged) | WD2797 Write Track (and Read Track) as XRoar wd279x.c/vdisk.c, so DSKINIT/FORMAT and software that formats work; image growth/creation from the menu ("new blank disk") |
| M5f | **tape recording** (done 28 Oct) | decode cassette output to .CAS (as XRoar tape-write), record slot in the menu, write-back to SD; passive ROM-routine tap as optional cross-check (MEDIA.md "Later") |
| M5g | CUE playback (done 28 Oct) | cas_player reads XRoar's CUE trailer (silences, bit timing) so recorded tapes play back bus-exact as in XRoar; today the trailer plays as data (CLOAD still works) |
| M5d | ROMs from SD (done 29 Oct on branch m5d, 9d01916; merge after the HW test) | helper loads ROMs; firmware `resource` optional |
| HW | KS3 test feedback | fixes from the tester's session |
| M6 | Dragon 64 (done 29 Oct on branch m6, 573497f; merge after m5d and HW fixes) | 64K mode, ROM banking (PIA1 PB2), MOS6551 ACIA (XRoar mos6551.c), HS inhibit in padding, machine select |
| M7 | CoCo 1/2 (done in sim 31 Oct on branch m7; docs/progress/m7.md, ISSUES M7) | second bitstream (D32_MACHINE=coco): NTSC 480p genlock + 60 Hz, CoCo keyboard wiring, RS-DOS (WD2793 + HALT), simple artefact colours, PAL CoCo option; Vivado builds pending |
| M9 | **OS-9 validation + investigations** (after M7, before M8) | see below |
| M10 | **Speed: SAM fast modes, turbo, CPU clock headroom** (investigations; not critical) | see below |
| M11 | **CPU debug monitor** (investigation 31 Oct; Phoebus wants CPU debugging in every core) | regs/mem/dis/asm, breakpoints, step, save/load blocks; outside Dragon memory (helper OSD first, Pi front end later); see docs/investigations/debug-monitor.md |
| M12 | **Hotspot/JIT CPU + ROM flag-liveness markup** (investigation, much later; user 31 Oct) | see "M12" below |
| M8 | Pi Zero back end | block protocol over KS3 SPI |
| R | release | docs, package, offer to the Next team; requires M9 OS-9 tests green |

## M9 — OS-9

1. **Validation (gate for release):** OS-9 Level 1 v1.2 and v2.0, and
   NitrOS-9 Level 1, on the Dragon 64 (64K mode, DragonDOS controller, ACIA):
   boot, shell, disk I/O, multitasking; bus traces vs XRoar running the same
   disk images. Needs boot disks from the user.
2. **Investigation: MMU + 2 MB for OS-9 Level 2.** Start from what XRoar
   already emulates, because it gives us a reference: `mooh.c` (MOOH: 512K
   RAM, CoCo3-style task MMU, SPI/SD, runs NitrOS-9 Level 2 on Dragon/CoCo),
   `samx8.c` (SAMx8 512K SRAM SAM expansion), `nx32.c` (NX32). Questions:
   which design NitrOS-9 L2 supports on a Dragon 64, how far it scales to 2 MB
   (KS3 SRAM is 4 MB), whether a new 2 MB variant needs NitrOS-9 changes, cost
   in LUTs/timing. Deliverable: a written recommendation + effort estimate.
   **Leading approach (user, 27 Oct):** CoCo3 GIME-style MMU — 8 x 8K slots,
   task registers $FFA0-$FFA7 / $FFA8-$FFAF, enable $FF90 b6, task $FF91 b0 —
   as MOOH already implements, widened from 6-bit (512K) to 8-bit pages
   (256 x 8K = 2 MB) in KS3 SRAM. **Settled (user):** NitrOS-9 uses the full 8-bit
   width of the $FFAx page registers; boards without it are limited to 512K.
   So: plain 8-bit page registers, no extra latch. MOOH stops at 512K
   because it only implements 6 bits (upper bits ignored, so NitrOS-9's probe
   wraps at 64 pages); it never had to solve the wider case. Our variant is
   MOOH with all 8 bits kept. Still to check: MOOH's ROM/cart/$FFxx and
   constant-page ($FE00-$FEFF) behaviour; that the Dragon/MOOH NitrOS-9 build
   has no 512K cap of its own (init module / probe limit) and finds 2 MB.
3. **Investigation: HD6309.** XRoar has `mc6809/hd6309.c` (native mode,
   extra registers/instructions, different cycle counts) as a reference.
   Questions: extend Greg Miller's core vs a separate 6309 core; LUT/timing
   cost; verification plan (cputest-style vs XRoar HD6309); NitrOS-9 6309
   builds. Deliverable: recommendation + effort estimate.

## M10 — Speed (user, 28 Oct; "good to know, lovely if it works")

1. **SAM rate pokes, validation.** `POKE 65495,0` (R0=1: "address-dependent"
   fast, ROM/IO-1 cycles at 1.8 MHz, RAM at 0.9 MHz, video kept) /
   `POKE 65494,0` (back to slow); `POKE 65497,0` (R1=1: 1.8 MHz always, no
   video DMA, picture garbage) / `POKE 65496,0`. sam6883.v already ports
   XRoar's rate logic (cycle lengths 16/15/8/17/25, the slow-after-fast
   stretch) and sim/sam checks it in lockstep with mc6883.c, but no
   whole-machine gate uses it yet. Add sim/system + sim/board scenarios: a BASIC
   timing loop and screen at each rate vs XRoar (bus + frames), R1 picture, and
   back to slow; check HDMI/VGA stay locked (VDG timing doesn't change with R).
   Expected: works as on an early Dragon 32 (XRoar's model). Later boards'
   erratic behaviour is analogue DRAM/timing margin, not modelled. Tape/disk at
   fast rate fail as on hardware (ROM timing loops), which is authentic.
2. **Turbo (Next-style 3.5/7/14/28 MHz) — investigation only.** Not possible
   while keeping cycle exactness: everything runs off one crystal-tick `ce`.
   Options to assess: (a) CPU-only turbo — the 6809 gets extra E/Q cycles
   between SAM cycles, RAM through BRAM port A while the VDG keeps reading port
   B at normal timing; video stays correct, PIA/timer/tape/FDC timing-dependent
   software breaks (as Next turbo breaks Spectrum tape loading), so turbo would
   drop to 1x automatically while the tape motor runs or the FDC is busy;
   (b) limits: mc6809i's E/Q enables and the ~80-level SAM/CPU path (today
   multicycle-2 at 14.2 MHz ce) — 2x-4x looks reachable, 14/28 MHz unlikely
   without CPU pipelining. Deliverable: recommendation, LUT/timing cost,
   which software benefits.
3. **CPU clock-speed headroom — investigation (user, 29 Oct).** How fast the 6809
   core itself can be clocked on the xc7a35t-2, which sets the ceiling for any
   turbo (today the CPU/SAM path is ~80 logic levels and only meets timing as a
   multicycle-2 path at the 14.2 MHz tick rate). Measure mc6809i's fmax on its own
   in Vivado; find the critical paths (ALU/flags, effective address, the
   microsequencer); assess retiming/pipelining and running the CPU on its own
   faster clock (e.g. 2x/4x clk_sys via the MMCM) with a clean crossing to the
   SAM/RAM; compare with the HD6309 investigation (M9) since both touch the CPU
   core. Hard rule: 1x mode must stay bit- and cycle-exact (all gates). Deliverable:
   achievable MHz per option, LUT/timing cost, and whether 7/14/28 MHz turbo
   steps are realistic. Effort: ~3-5 agent hours, one or two Vivado runs on the Mac.

## Investigation results (29 Oct; docs/investigations/)

* **M10.1 rate POKEs: done** — sim/system `make rate` (R0, R1) identical to XRoar; sim/board `make rate` stays locked.
* **Turbo (speed.md):** the 6809 alone is only ~14 levels; the 80-level path is CPU->SAM register logic, real SAM cycles only. CPU-only turbo 1.8/3.6/7.1/14.2 MHz works at today's clock (~150 LUT, 8-12 agent-h); 28 MHz not recommended. Measured (29 Oct, Vivado): mc6809i alone 117 MHz (8.53 ns, 14 levels, 3068 LUT); CPU+SAM cone 30.6 MHz (32.7 ns, 56 levels, into sam.b15). So the CPU core is not the limit for 7/14 MHz turbo, and 28 MHz via a ~57 MHz CPU domain is plausible for the CPU logic (the BRAM round trip remains the question).
* **MMU 2 MB (mmu-2mb.md):** MOOH semantics with 8-bit pages via one new CPU-cycle SRAM port; XRoar's iMMUnity (`-ram 2048`) is a ready 2 MB reference. ~200-300 LUT, 12-16 agent-h (+8-12 for SD boot via 65SPI/B). While on, SRAM leaves room for one 720K drive.
* **HD6309 (hd6309.md):** extend mc6809i behind `H6309`, +1.5-2.5k LUT + 1 DSP, 30-45 agent-h; XRoar's 6309 is marked unverified.
* **BRAM (bram.md):** serve BASIC/cart ROMs from SRAM through the same CPU-cycle SRAM port: -8 tiles (to ~71 % after M6). Pending: per-module BRAM figures (bram_hier.tcl crashed Vivado on opening the checkpoint; build.tcl now writes util_hier.rpt with every build).

## M5h — Optimisation pass (done 31 Oct on branch m5h, 3bc600e; all gates pass; Vivado build pending)

Results: BRAM 43 -> 29 tiles (yosys), helper 40 KiB with 6.6 KiB stack (high-water <= 1.3 KiB), single-cycle depth <= 26.5 (one ce->sam.b15 path at 45 to check in Vivado), full gate list 4.7 h incl. both fmt gates (was ~7.7 h). **Vivado (31 Oct, core-m5h):** WNS +2.116 ns, WHS +0.024, 0 unconstrained;
13 114 LUT (63 %), 6 770 FF; BRAM 35.5/50 tiles (71 %; was 87 % at M5c without the
D64). ce -> sam.b15 path: 31 levels, met with 9.96 ns slack (2-clk budget). Per
module (util_hier.rpt): Dragon RAM 16 RAMB36 (64 KiB), helper **16 RAMB36 for 40
KiB** (10 would do: depth 10240 x 32 with byte writes isn't packed), VDG 1 RAMB18,
diag ROM 1 RAMB18. **Follow-up (small):** pack the helper RAM as 10 explicit
1K x 32 banks (or cascade attributes) -> ~-6 tiles (~59 %). Split investigation (split.md): two bitstreams from one tree (MACHINE parameter), driven by PAL/NTSC clocking.


1. **BRAM: ROMs from SRAM** (bram.md option D): BASIC + cart ROMs through a new
   top-priority CPU-cycle SRAM port (also the MMU's port later). ~-8 tiles
   (~95 % -> ~79 % with the D64). Touches the cycle-exact memory path: all XRoar
   gates again.
2. **Helper memory, stack, code:** big buffers (menu list ~5 KB, copy buffer
   4 KB) to SRAM; -ffunction-sections/-fdata-sections + --gc-sections, LTO;
   measure real worst-case stack in sim (stack painting / high-water mark).
   Target e.g. HELPER_KB 40 with >= 6 KiB stack (~-2 tiles).
3. **Timing headroom:** fdc.hr and mp_rbw single-cycle paths (~32 levels) back
   under the guideline before M7 adds logic.
4. **Test-suite speed:** Verilator threads, no -march=native (also fixes
   "Illegal instruction" after container restarts), shorten long scenarios
   where extra frames prove nothing new.
5. **Disk hygiene:** every gate deletes its traces as it goes.
6. **Vivado confirmation build** with util_hier.rpt: real BRAM/LUT/timing
   before M7.
7. **Investigation: one core or two (Dragon / CoCo)?** (user, 29 Oct; flexible.)
   Compare a single core with a machine select (D32/D64/CoCo 1/2) against two
   bitstreams on the Next's multicore slots (Dragon 32/64; CoCo 1/2) sharing all
   source with build parameters, as the standalone/FB variants already do.
   Questions: what is machine-specific (PAL vs NTSC timing and 50/60 Hz video,
   VDG padding, SAM '783 vs '785, keyboard matrix, DragonDOS WD2797 vs RS-DOS
   WD1793 cartridge, D64 ACIA and ROM pair, CoCo artefact colours, ROM sets);
   LUT/BRAM saved per variant and what that headroom would allow (e.g. turbo,
   MMU, debug unit, 6309); cost in builds, test matrix and packaging; user
   experience (switching via the Next's core menu vs our F11 menu); risks for
   timing closure; test cost (a change local to one family only needs that
   family's gates; shared modules still need both). Also size the headroom
   against a possible much-later SuperSprite-FM+ cartridge (V9958 VDP, YM2149,
   YM2413; dragonpluselectronics.com). Deliverable: recommendation + numbers,
   before M7 starts.

## M7 video standard plan (agreed with the user 31 Oct)

* Dragon variant: PAL only. CoCo variant: NTSC default, PAL CoCo as a build
  option. Artefact colours: pixel-pair decode display option (CoCo on, Dragon off).
* **PAL CoCo 2 hardware (user's board photo, 31 Oct):** main crystal X1 =
  **14.237534 MHz** (not 14.31818 nor the Dragon's 14.218) -> E 0.8898 MHz, line
  15.611 kHz, 312 lines = 50.04 Hz; separate 4.433618 MHz PAL subcarrier crystal
  X2 (subcarrier not locked to pixels -> no stable artefact colours); padding by a
  Hitachi HD61J204P "TCC1000" custom chip; SN74LS785 SAM, MC6847P (not T1),
  TMS4464 x2 (64K), RP2D129 ROM. XRoar ticks all machines at 14.31818 MHz and
  uses CoCo PAL padding 16/24 + 256/26 lines; we follow XRoar's padding and use
  the real crystal for the PAL CoCo clock (as for the Dragon).

## Follow-ups from M6 (29 Oct)

* BRAM: M6 adds 4 RAMB36 (D64 ROM pair) -> ~47.5/50 tiles (95 %), unconfirmed in Vivado. **Done in M5h item 1, before M7 CoCo.**
* Re-run `make d64` with the user's alpha-basic.rom (CRC 84F68BF9, XRoar's preferred IC17 dump); the tested 60A4634C is labelled "[bad]" in XRoar's rom.c.
* Single cold start at power-on, in the d32next.cfg choice (D32, other DOS, D64): done on m6 (ac37447), 1.5 s cap.
* D64 HS inhibit during padding is ON by default (XRoar does so for every PAL dragon64).

## Giving back to XRoar (user, 31 Oct: keen to contribute)

* 31 Oct: report emailed to Ciaran Anscomb (CUE crash, PAL crystal rates, 6847 font
  confirmed vs die photo, PIA/VDG observations, offer of tracing patches).
* Ready on the Mac: `D32Next/xroar-contrib/xroar-cue-crash.zip` (test file,
  one-line fix for cas_pulse_in, readme; fix verified: no crash, normal CUE tape
  bus/events identical).
* Possible next contributions if wanted: per-machine tick rate (PAL Dragon
  14.218, PAL CoCo 14.237534 MHz); our tracing patches 0001-0006; hardware
  checks of the PIA corner cases and the D64 padding HS on real machines.

## XRoar upstream check (31 Oct; user's git clone in Resources/XRoar)

* 53 commits since 1.12.1 (now 1.13-dev): **no behavioural change** in anything we
  ported (SAM, VDG, PIA, WD2797/vdisk/vdrive, tape/CAS, 6809, sound, vdg_pal,
  6551, RAM): only comments, debug/GDB, UI status reporting and the removal of
  the ROM-CRC checks. Stay pinned to 1.12.1.
* Relevant for later: two HD6309 native-mode timing fixes (ORCC/ANDCC;
  NOP/SYNC/RTS/ABX) for M9.3; iMMUnity fix "only the $FFxx page of block $3F is
  internal RAM" for the 2 MB MMU reference; `cocosdc` cart stub (nothing
  implemented yet).
* **Crystal question: settled by the user's boards (31 Oct).**
  - PAL Dragon 32 (board "Side 2 Issue 2", 1982): main crystal XL2 = **14.31818
    MHz** (TEC), separate 4.4336 MHz subcarrier XL1, LM1889N, SN74LS783N.
  - PAL Dragon 64 (CD41505 Issue 3, 1983): XL3 = **14.218 MHz** (user read it by
    eye; photo shows "14.21..").
  - PAL CoCo 2: 14.237534 MHz.
  - Dragon 200 (user's, photo 31 Oct): same PCB as the D64 (P/N CD41505 Issue 3,
    1983), main crystal XL3 = **14.2180 MHz**, 4.433619 MHz subcarrier, 1.8432
    MHz ACIA crystal (SY6551), 8 x HM4864P-2, ROMs marked Dragon Data 1983
    41025/41026 as on the D64. So a Dragon 200 is a D64 for our purposes.
  So Ciaran's page is right (D32 14.31818; some D64s 14.218), and our board
  clock (2 x 14.21875 MHz for every Dragon) is right for the D64 only. **To do
  (after the M5h merge):** per-machine tick. D32 = 14.31818 (clk_sys 28.636,
  50.29 Hz out), D64 = 14.218, PAL CoCo = 14.237534. D32/D64 share a bitstream,
  so switch the MMCM via DRP at the machine-change cold reset (video re-locks)
  and recompute the genlock ratio; check HDMI/VGA accept 50.29 Hz.
  The user also has an NTSC CoCo 2 and a CoCo 3 (photos/captures on request;
  useful at M7 for the NTSC CoCo 2: crystal, MC6847 vs 6847T1, SAM variant, the
  hi-res burst-swap circuit behind artefact colour sets). Its VDG is the plain
  MC6847 (user, 31 Oct), so no T1 hardware to check against.
  Correction sent to Ciaran 31 Oct (D32 14.31818; D64 and D200 14.218; PAL CoCo 2 14.237534).
* asm6809 2.17 (GPL) is in Resources/XRoar: use it for hand-written test ROMs.

## M12 — Hotspot/JIT CPU and ROM flag markup (investigation, when suitable)

User's idea (31 Oct): a hotspot/JIT CPU for turbo, and marking up the ROMs where
an instruction's flag results are never used, so cheaper forms can run.
Architect's first view, to test in the investigation:
* In the FPGA, flag logic is parallel and nearly free, so skipping flags saves no
  time; the limits are cycles per instruction and memory latency. The hardware
  analogue of a JIT is a faster micro-architecture for turbo (pipelining,
  prefetch/instruction buffer, single-cycle BRAM access, fused common sequences,
  6309-style shorter cycle counts) behind the M10 turbo switch, with 1x untouched.
* Flag-liveness markup and dynamic translation pay off in software, i.e. a 6809
  JIT on the Pi Zero (M8), but the Dragon's RAM, ROM and I/O live in the FPGA,
  so SPI latency rules out transparent offload; it would need a Tube-style
  co-processor model (software that knows it runs elsewhere).
* Static ROM analysis (flag liveness, hot loops in BASIC/DOS) is still useful as
  data: which routines dominate, and what a turbo micro-architecture should
  speed up first. Needs care: self-modifying code, and RAM copies of ROM (D64).
Deliverable: options, expected speedups vs plain turbo, cost, and whether any
of it is worth doing. Prerequisites: M10 turbo, M9.3 (6309) findings.

## Validation extras (any time; need material from the user)

* Stewart Orchard's tmgtest_v1_3 Dragon timing suite: core vs XRoar.
* VDG: a write into a text row between its scanlines (Julian's point) vs XRoar.
* MC6847T1 font against silicon, if a decap turns up (MC6847 font: verified 28 Oct).

## Later pile

DOSPlus 4.9b / SuperDOS checks; exFAT; PAL composite colour rendering;
machine switch without reboot; hardware-evidence loop (Julian's SAM/VDG
captures); WAV tapes (via Pi); Dragon Professional (Alpha) and CoCo 3 are out
of scope unless requested. Much later: SuperSprite-FM+ cartridge (V9958 VDP +
VRAM, YM2149, YM2413; some of its software needs a 6309), which needs a
reference model to check against first. MAME's `bus/coco/dragon_msx2.cpp` IS
this board under another name (user, 29 Oct), but is said to have some known
problems, so it is a starting reference only: list its known issues (forum /
MAME tracker / hardware owners) before using it as ground truth, and get
hardware captures for the doubtful parts. The user owns a board (unassembled
as of 29 Oct; can be built and fitted to a Dragon/CoCo by then), so captures from
real hardware are possible.
