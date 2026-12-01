# D32Next roadmap — future steps (rewritten 31 Oct 2026)

Completed work, with its results and history, is in
`ROADMAP-to-2026-10-31.md` in the private chat archive. This file lists only what is still to do.

## Order

**v1.0** (user, 1 Nov): release the complete basics in time for the KS3
machines arriving later in November; everything else is a post-v1.0 extra.

1. **HW:** fixes from Tim's test. He has the 27 Oct package; package 2
   (`D32Next-KS3-pkg2.zip`, tag tester-pkg2) is ready to send after that.
   Plus the user's CoCo hardware checks (480p/524-line HDMI, artefact phase,
   60 Hz VGA 15 kHz).
   Plus System/Next 26.11 (docs/investigations/distro-26.11.md): core3.bit
   naming, author= and core.nxi (mknxi.py) done 6 Nov. The splashes are
   now the user's own Dragon 32 and CoCo 2 photos (tools/next/splash/, 17 Nov;
   NXI_IMAGE= overrides). Still open: a hardware check
   of the config block and the core browser.
2. **M7 CoCo 1/2** and **M9.1 OS-9 validation** done (merged 1 Nov,
   merge-m7-os9; CoCo main + FB meet timing in Vivado).
3. **M11** CPU debug monitor, phase 1: **done 6 Nov (merged; Vivado: Dragon WNS +3.38 ns, 13,998 LUT; CoCo +5.34 ns, 13,856 LUT)** (the one extra kept before v1.0: the
   Next team want CPU debugging in every core), alongside short variants of
   the slow gates (fmt, os9) for the smoke tier.
4. **Full suite green 8 Nov** (44/44, tag green-2026-11-08; the 7b2151a test package is from it).
   **Bug: sim/board fmt: fixed 8 Nov** (merged f31a501). A harness timing issue,
   not RTL: DSKINIT1,2 on DragonDOS 1.0 fails or passes by disk rotation phase
   and key ticks, in XRoar too; M11's firmware timing moved the board script's
   board-clock waits. The script now pins keys and the disk insertion to
   XRoar's machine ticks (tb `tick <n>`). **os9, os9-short, fmt-short and
   e2e pinned the same way (pin, 14 Nov**; docs/BOARD.md "Machine-tick
   pinning": D64 F11 tick 40 later; perturbed board bus traces = XRoar's).
   OS-9 with M10.3 fast disk: sim/system `os9fast` (FDC/turbo areas).
5. **R v1.0** release (KS3): docs, package, released freely by us.
   **Order (user, 15 Nov):** (a) CoCo ROM-page test + firmware headroom
   (branch tidy) and the user guide + release notes (branch guide), now;
   (b) full suite + package after (a); (c) the user tries it on real KS3
   hardware; (d) **re-investigate KS1 and KS2** first (Phoebus has said
   publicly that all software should run on all Next machines; the 31 Oct
   decision dropped KS1 for lack of a toolchain and limited KS2 to a basic
   D64 build, docs/investigations/ks1-ks2.md): what is actually possible on
   each, before (e) any offer to the Next team. **Decided 15 Nov (user,
   after reading the KS1/KS2 re-investigation):** no offer to the Next team
   (they would very likely require KS1/KS2); we release it freely ourselves,
   KS3 only. Other boards only if enough people ask (then see what they need
   and what is possible; K2-T is the known KS2 option).
   **Guide done 15 Nov** (docs/GUIDE.md, docs/RELEASE-NOTES.md). For the
   package step: tools/next/package.sh copies ROMs (fine for private tester
   packages; a public v1.0 package needs a ROM-less variant), the Dragon
   core.cfg `resource=` lines need the files or RESOURCES=0, and decide
   whether fallback (fb) builds ship. Seven "(to be confirmed on hardware)"
   points in the guide go on the user's hardware checklist.
   **Power cycle (user, 15 Nov), after tidy merges, before the suite:** a
   main-menu row "Power cycle" that does the existing cold reset (as a ROM
   change does) without changing anything; no hotkey. GUIDE: F4/F12/NMI+4/
   RESET = the Dragon's RESET button (BASIC warm-starts only if $71 = $55
   and $72-73 points at a NOP; POKE &H71,0 then RESET cold-starts).
   **Merged 15 Nov** (51ebb0c; board gates + smoke 0 FAIL): the last main-menu row (fw/menu.c
   R_PWR, reload("Power cycled")); sim/board romsel checks it (bus.4 =
   the golden cold boot); fw stack area 4040 B (968 B over the 3 KiB guard).
   **tidy merged 15 Nov** (9bf9781): romcoco + 1032 B fw headroom.

Post-v1.0 extras, in order (user, 7 Nov, after M12; docs/investigations/hotspot-jit.md):
1. **M10.2** turbo + posted I/O writes and **M10.2b** dead@1clk: **merged 7 Nov**
   (5c2d2d0). Vivado (7b2151a, after the ROM cache single-write-port fix):
   Dragon WNS +2.115 ns (c3_sys; c1_sys +2.364), WHS +0.075, 13,831 LUT,
   38.5/50 BRAM tiles; CoCo WNS +3.768 ns, WHS +0.078, 13,898 LUT, 38.5
   BRAM. D32_DEAD1=1 built (WNS +2.640) but NOT valid: ks3_timing.xdc's DEAD1
   self-detection found no tclk_reg cells (dead1check.tcl, 8 Nov), so the CPU
   kept its 2-clk multicycle. From that report: CPU->CPU worst arrival 26.6 ns
   (fits 1 clk, 34.9 ns); worst CPU->SAM 39.2 ns goes through a_bus (allowed
   2 clks). The single-cycle debug-stop path (CPU -> cep -> SAM) is unchecked.
   DEAD1 detection from the build setting: **done (m103, 14 Nov)**:
   build.tcl reads rtl/board/ks3_dead1.xdc after ks3_timing.xdc for a -d1
   build (a Tcl variable tested in the xdc did not apply: a935735's -d1
   exceptions.rpt = the default build's; tools/vivado/dead1real.tcl kept
   for older checkpoints). DEAD1 stays off until a Vivado -d1 build
   confirms it.
   **turbo-d1 T 19 vs T 18 (16 Nov): frame phase, not speed.** On 29 Nov
   the cart4k firmware's boot timing swapped them (release T 19, DEAD1
   T 18): the 1x loop takes ~55.5 frames, so TIMER 55 or 56 by phase.
   turbo.script now prints INT((TIMER+3)/4), 14 for TIMER 53-56.
   **M10.2c done (m103, 14 Nov)**: a 4-entry posted-write buffer: 16x
   PRINT 12.67 -> 13.96 (model 15.59; the rest of the gap: BASIC's other
   I/O accesses, which wait for the buffer to drain); for/arith/fp/str/gfx/
   sort unchanged.
2. **M9.2 done (merged 13 Nov, facfba8).** i-MMU-nity (user decision 12 Nov,
   replacing MOOH): menu MMU off / 512K / 2 MB; NitrOS-9 L2 boots on the
   Dragon 64 (`mfree` 1904K), bus-identical to XRoar's iMMUnity; with the MMU
   off OS-9 V1.2, V2.0 and NitrOS-9 L1 boot identically. +280 LUT +184 FF.
   Watch in Vivado: CPU->sam.b15 is ~84-86 levels (2-clk multicycle).
   Vivado Dragon build (13 Nov, b740144): WNS +0.373 (was +2.115), WHS
   +0.052, 14,049 LUT (+218), 38.5 BRAM. Worst path is single-cycle: CPU
   Inst1 -> MMU decode (mmu_w9/mmu_xa) -> SAM -> internal RAM ADDRB[15],
   47 levels, 33.8 ns of 34.9. Take the MMU decode off it before M10.2c/M10.3
   add logic there. **Done (m103, 14 Nov):** the SAM's register-write decode
   (the VDG/b15 glitch cone) takes the unmapped CPU address (sam6883
   wa/wrnw; a SAM register write maps to itself), mmu_map ends in one mux,
   and ce left the glitch cone: yosys CPU -> RAM address 53.50 -> 44.00
   levels (CoCo 47.90 -> 42.50; M10.2 was 44.25). The CoCo's loss was the
   same path (the MMU is runtime-gated there too; kept, as the menu offers
   it). Vivado to confirm.
   DEAD1 build (-d1): WNS +0.646, 14,132 LUT; xdc tclk detection missed
   again, so tools/vivado/dead1real.tcl re-timed the routed checkpoint with
   the DEAD1 constraints applied: WNS +0.646 / WHS +0.069 unchanged, CPU->CPU
   in 1 clk +6.44 ns (28 levels). DEAD1 fits; the xdc fix stays in M10.2c.
   CoCo build: WNS +0.796 (was +3.768), WHS +0.060, 14,103 LUT (was
   13,898), 38.5 BRAM; same single-cycle CPU->RAM ADDRB path (47 levels).
   User (14 Nov): keep the i-MMU-nity menu option in the CoCo bitstream too.
   Branch m103 a935735 (MMU decode off the CPU->RAM path), Dragon build
   14 Nov: WNS +3.900, WHS +0.049, 14,064 LUT, 38.5 BRAM; CPU->RAM ADDRB now
   +4.243 ns at 39 levels.
   CoCo build: WNS +2.905 (CPU CpuState -> RAM ADDRB, single-cycle), 14,056 LUT.
   Deviations: 2 MB leaves one drive; no SD boot; no MOOH flash. NitrOS-9
   ded6a14 krn is $EE0 not $F00 (vectors land at $FECE): to report upstream;
   tools/os9l2/build.sh pads its own copy.
   **Testing workflow (user, 13 Nov), branch gatefast:** content-fingerprint
   gate cache (unchanged inputs are not re-run), rebase-then-gate, short forms
   for per-branch testing (~1-1.5 h); long forms only in the full tier.
3. **M10.3** fast media in turbo (no rotational latency; user option):
   **done (m103, 14 Nov)**. Menu row "Fast disk" (saved as fastdisk=,
   helper TURBO bit 3); with turbo on, a read/write sector command's first
   search restarts the disk rotation 2 bytes before the sector's IDAM
   (wd2797 "fast media"); 1x unchanged (since fd1x, 16 Nov: at 1x too). DragonDOS DIR + COPY 32 sectors +
   DIR at 16x: 3.14x faster than without (16x alone: 1.00x, the FDC runs at
   1x). Gate: sim/system `fastdisk` (also in `turbo`); OS-9 with the option
   on: sim/system `os9fast` (pin, 14 Nov).
   **M10.2c + M10.3 merged 14 Nov (a7b8e15)** after full suite green
   (48 PASS, tag green-2026-11-14 on 8ce77c2). Vivado core-8fd1ea6 (same
   RTL): Dragon WNS +1.901 / WHS +0.066, 14,563 LUT; DEAD1 +1.423 / +0.052,
   14,521 LUT (DEAD1 constraints applied); CoCo +2.262 / +0.024, 14,483 LUT.
   Worst path in all three: CPU Inst1 -> EA adders -> internal RAM ADDRB,
   single-cycle (BRAM is not in the ce multicycle set), ~75% routing; the
   Dragon lost ~2 ns vs a935735 to congestion from the new logic.
   **Explore is now the default for every Vivado build** (user, 14 Nov:
   build time doesn't matter): build.tcl `explore 1` (ExploreWithRemap
   opt, Explore place/route, phys_opt before and after route). Reserved for
   need or a crisis: a CPU -> BRAM address multicycle and a CPU/RAM pblock.
   First Explore builds (core-04944c8 = master 04944c8, same RTL): Dragon
   WNS +2.420 (c1_sys +2.669) / WHS +0.049, 14,791 LUT (+228), 38.5 BRAM,
   12.5 min; CoCo +2.613 / +0.024, 14,711 LUT, 10.5 min. Worst path
   unchanged (CPU CpuState -> RAM ADDRB, 35/40 levels); ce worst +18.6 /
   +15.6.
   Firmware stack: 8 bytes spare of 4 KiB; budget it before the next
   firmware feature. **Done (romsel, 14 Nov):** guard lowered to 3 KiB
   (measured high-water 768-832 B; logged runs 448-936 B).
3b. **ROM selection (romsel, user 14 Nov): done.** The menu's ROMs row
   opens a ROM page: "Dragon 32" (16 KiB, rom=) / "Dragon 64" (IC17 +
   IC18, d64rom1= d64rom2=; IC18 = the IC17 name with its last '1' made
   '2') / DOS (8 KiB, dos=); CoCo Color BASIC / Ext. BASIC / DOS (8 KiB
   each). Any right-sized file in the family's ROM directory, or default;
   saved, cold reset (e.g. Steve Woolham's Enhanced BASIC). sim/board
   `romsel`; the CoCo page: `romcoco` (tidy, 15 Nov). Firmware text 33,082
   (+807), stack area 3,265 B of the 3 KiB guard. **tidy (15 Nov):** firmware
   text 32,256 (-810), bss 4,436 (-16): stack area 4,104 B, 1,032 B over
   the 3 KiB guard (high-water 880 B, romcoco); MEM_KB stays 40. By
   -fno-jump-tables -fno-caller-saves (-230 B; -mtune=size would save more
   only through misaligned accesses, which trap the picorv32) and merged
   duplication (settings keys in one table, menu title / reload / value
   column, media_new_tape into media_new, flush log): room for the M10.4
   patcher (~300-400 B).
4. **M10.4** turbo FP multiply (MUL). Phase 1 study done 14 Nov (branch
   m104, docs/investigations/patched-rom.md): in-place 94-byte routine at
   $9279-$92D6, fp x1.60 at 1x, byte-identical in 500 products; same
   addresses in Dragon 32 BASIC and D64 IC17 (32K mode); CoCo Color BASIC 1.3
   at $BAD0-$BB2E. User decisions 14 Nov:
   - Choose any ROM file from the menu first (branch romsel, "ROMs" page;
     Steve Woolham's Enhanced ROMs then run as the user's own file; we only
     link to the download, never ship them).
   - The routine is offered to Steve Woolham / Zephyr for the Enhanced ROMs,
     dedicated to the public domain (CC0; credit "Claude Opus and Ian
     Wellock"); the user messaged Zephyr 14 Nov.
   - **Wait until 5 Dec 2026.** No positive answer by then: build our own
     patch (phases 2-4 of patched-rom.md), applied automatically to the stock
     ROMs at load time and used only while turbo is above 1x; no menu row
     (Turbo shows "16x +FP"). Positive answer: test the updated Enhanced ROMs
     and point to them.
5. **M11** phase 2: **built 17 Nov (branch m11p2: line assembler,
   watchpoints, trace ring, symbols, I/O decode; yosys Dragon +299 LUT,
   +232 FF, +0.5 BRAM; 80-column OSD and FB frozen frame left for a 2b)**;
   phase 2b **built 17 Nov (branch m11p2b: 80-column OSD, not in -fb builds;
   FB frozen frame with seamless resume; `e` memory editor; yosys vs master:
   Dragon +39 LUT +13 FF, CoCo -41 / +13 (ABC noise), Dragon fb +30 / +25,
   CoCo fb -14 / +27, 0 BRAM)**;
   phase 3 (Pi) after M8; **M8** Pi Zero back end; **M13** KS2 basic Dragon 64
   build, if wanted; investigations **M14** serial, **M15** network, **M16**
   Dragon Beta, **M17** NextDOS, **M18** hard disks (below). Research
   write-ups for M14, M15, M17 and M18 done 15 Nov (docs/investigations/).
6. **Dual CoCo 2 / CoCo 3 cartridge files** (user, 30 Nov; not for v1.0).
   `Silpheed (1988) (26-3054) (Tandy) (Coco 1-2, Coco 3).bin`, 32 777
   bytes, is refused ("16 KiB at most"). It is a Disk BASIC LOADM file,
   not a raw dump: preamble `00 7FFF 4000` (32 767 bytes at $4000),
   postamble `FF 0000 4000` (exec $4000), around the 32 KiB CoCo 3 ROM pak
   less its last byte. Its first 16 KiB equal the CoCo 2 Silpheed pak
   (`Silpheed (1988) (26-3054) (Sierra).ccc`, which runs on the core and
   matches XRoar), as in the 32 KiB CoCo 3 dump. A CoCo 1/2 sees only
   $C000-$FEFF, so the core could: (a) recognise the LOADM wrapper (5-byte
   preamble/postamble with lengths that add up to the file size) and strip
   it; (b) take a 32 KiB image's first 16 KiB as the CoCo 2 cartridge
   (check which half a real CoCo 2 selects: the pak's A14 wiring; XRoar's
   behaviour first). Firmware only (fw/media.c): the CoCo cores need a
   rebuild.
7. **Reset without a video jump** (30 Nov, tester report). A reset
   (button, F4, or one held over while the debug monitor is open, which
   happens when the monitor is left) re-phases the Dragon's video as
   XRoar's soft reset does, so the genlocked HDMI output re-locks: one
   malformed frame (sim/board, branch rstmon: 1463 or 1478 lines instead
   of 624, with or without the monitor). Most screens recover; a tester's
   HDMI monitor lost sync after a reset pressed in the monitor. Options:
   keep the output running and let the core re-lock over a few frames, or
   blank HDMI's DE for the frame. Check against the M11 monitor too (Esc
   does not leave it; F9 or `g` does).
   **Done (1 Dec, branch rstmon, agent rstvid):** the output never re-locks.
   From the reset the board's video write side runs its own stream (border
   + OSD, as during a pause) while the core runs on; the core's second
   frame start of the new phase (the first one's frame is 287 lines: the
   VDG's PAL padding counter runs on over the reset) is held with the
   existing c_pause until the write side ends its frame, so the stream
   continues on the output's frame grid (ks3_board.v "Warm reset";
   dragon_core `warm` output). The Dragon stays XRoar-exact; only the
   moment it resumes moves (< 1 frame); 2-3 frames show the border.
   VIDEO_FB builds take the re-phased frames as before. Gate sim/board
   rstvid (red button, F4, reset in the monitor + F9; CoCo NTSC; FB), and
   tb.cpp now fails any write-side frame not 312 (262) x 912 ticks.
8. **XRoar 1.13.1 as the reference** (user, 1 Dec; source supplied,
   unpacked in /home/claude/resources/xroar-1.13.1-pkg). The reference is
   1.12.1 + tools/xroar-ref/0001-0011. Port the patches, rebuild, run the
   full suite (`full force`) and explain every difference before switching.
   First: 1.13's "Fix 6809/6309 memory access pattern for TSTA, TSTB"
   changes bus cycles the core matches to 1.12.1 (check against the 6809
   datasheet and hardware evidence; "XRoar wins unless hardware evidence").
   "6309 timing fixes" matter only for M9.3. The rest of 1.13 (CoCo 3 GIME,
   GDB, iMMUnity reporting, RAM dumps, SIGTERM, ide-dragon) does not touch
   the core. After the fast-tape build. Patch 0012 (D64 64K BASIC symbols)
   becomes tools/xroar-ref/upstream/0001, already against 1.13.1.

**M9.3 HD6309 is on hold** (user, 7 Nov): possibly only for a later CoCo 3
implementation, and it first needs a proper investigation of its benefits
(M12 measured 1.13-1.23× from 6309 native timings on BASIC; native mode
changes the interrupt frame, which breaks 6809 OS-9). **M12 is closed**:
no JIT and no ROM flag markup (flags are parallel in the FPGA: 99 LUT, 0
levels). FP acceleration by PC (option f) goes to the later pile.

## Milestones

| # | milestone | content |
|---|---|---|
| HW | KS3 test feedback | fixes from the tester's session, on master first |
| M7 | CoCo 1/2 (done in sim, 1 Nov; Vivado builds pending) | second bitstream from the same tree (MACHINE parameter); NTSC timing + 60 Hz output, CoCo keyboard, RS-DOS (WD1793 FDC), artefact colours |
| M9 | OS-9 validation + MMU / 6309 | release gate; M9.1 done (1 Nov); M9.2 i-MMU-nity done (13 Nov) |
| M10 | Speed: turbo | CPU-only turbo; see below |
| M11 | CPU debug monitor | regs/mem/dis/asm, breakpoints, step, save/load blocks, kept outside the Dragon's memory (helper OSD first, Pi front end later); docs/investigations/debug-monitor.md |
| M12 | Hotspot/JIT CPU + ROM flag markup | investigation, much later; see below |
| M8 | Pi Zero back end | block protocol over the KS3 SPI |
| R | v1.0 release (target: KS3 machines arriving late Nov) | docs, package, free release by us (no Next team offer, user 15 Nov); M9.1 green (done), HW fixes, M11 phase 1 |
| M13 | KS2 basic Dragon 64 build, **after release, if wanted** (KS1 dropped; user 31 Oct: KS3 releases first) | separate Artix-7 XC7A15T bitstream: D64 + tape/disk/cart/SD media only, no later features; first a D64-only Vivado synthesis for real LUT numbers, then groundwork (Dragon RAM in SRAM, WD2797 diet, helper trim, multicycle CPU paths), then the issue 4 board top + 2 MB SRAM map; docs/investigations/ks1-ks2.md |

## M7 — CoCo 1/2 (done in sim; Vivado builds pending)

* Video standards (agreed 31 Oct): Dragon PAL only; CoCo NTSC by default with
  PAL CoCo as a build option; artefact colours as a display option (on for CoCo,
  off for Dragon).
* PAL CoCo 2 clock: the real crystal, 14.237534 MHz (50.04 Hz), with XRoar's
  CoCo PAL padding (16/24 + 256/26 lines). The subcarrier isn't locked to the
  pixels, so PAL machines have no stable artefacts.
* The user's NTSC CoCo 2 (plain MC6847, not T1) and CoCo 3 are available for
  photos and captures (crystal, SAM variant, burst-swap circuit).
* The user will run the Vivado builds for the CoCo main and FB variants when
  the branch passes its gates.

## M9 — OS-9

1. **Validation (release gate, done 1 Nov):**
   - On the Dragon 64: OS-9 Level 1 v1.2/v2.0 and NitrOS-9 Level 1 (64K mode,
     DragonDOS controller, ACIA): boot, shell, disk I/O, multitasking.
   - Bus traces compared with XRoar running the same images.
   - Disks: `/home/claude/ref/os9`.
2. **MMU + 2 MB for NitrOS-9 Level 2** (docs/investigations/mmu-2mb.md) —
   done 13 Nov as i-MMU-nity, not MOOH (see Order). Original plan:
   - Design: MOOH semantics, keeping all 8 bits of the $FFAx page registers
     (256 × 8K = 2 MB in KS3 SRAM), through the CPU-cycle SRAM port M5h added.
   - Reference: XRoar's iMMUnity (`-ram 2048`); apply its upstream fix "only the
     $FFxx page of block $3F is internal RAM".
   - Still to check: MOOH's ROM/cart/$FFxx and constant-page behaviour, and that
     the Dragon NitrOS-9 L2 build has no 512K cap.
   - Estimate: ~200-300 LUT, 12-16 agent-hours, +8-12 for SD boot.
3. **HD6309** (docs/investigations/hd6309.md):
   - Approach: extend mc6809i behind `H6309`; ~+1.5-2.5k LUT + 1 DSP,
     30-45 agent-hours.
   - Reference: XRoar's hd6309.c with the two upstream native-mode timing fixes
     (ORCC/ANDCC; NOP/SYNC/RTS/ABX). It's marked unverified, so it needs
     hardware evidence where possible.
   - Also: NitrOS-9 6309 builds.

## M10 — Speed

* **M10.2 Turbo (docs/investigations/speed.md):**
  - Design: CPU-only steps of 1.8/3.6/7.1/14.2 MHz at the current clock; the
    VDG keeps normal timing; drop back to 1× while the tape motor runs or the
    FDC is busy.
  - Cost: ~150 LUT, 8-12 agent-hours.
  - Speed limits: measured fmax is 117 MHz for mc6809i alone and 30.6 MHz for
    the CPU+SAM path, so 28 MHz via a ~57 MHz CPU domain is plausible but not
    recommended yet (the BRAM round trip is the open question).
  - Hard rule: 1× stays bit- and cycle-exact (all gates).
  - **Built 7 Nov (branch m10; docs/investigations/speed.md section 5):**
    turbo 2/4/8/16× from the helper menu (Turbo row, saved per family),
    posted I/O writes, auto 1× on tape motor / FDC busy / warm reset, a 32K
    ROM cache in BRAM (+8 RAMB36; firmware builds read the ROMs from SRAM),
    debug monitor working in turbo. Gates: sim/system `turbo` (+`turbo-short`
    in smoke), sim/board `turbo`. **M10.2b** dead@1clk built as the build
    option `D32_DEAD1=1` (default off) with its own XDC block; needs a
    Vivado run before it becomes the default. **Merged 7 Nov.** Measured at
    16x: for 14.84, arith 15.69, fp 15.85, str 15.52, gfx 15.74, sort 15.72,
    print 12.67 (DEAD1: for 16.12, fp 16.86, sort 17.31, print 13.76).
    yosys +143 LUT, +85 FF, +8 RAMB36.

## M11 — CPU debug monitor

* Phases and design in docs/investigations/debug-monitor.md:
  - whole-machine stop at an instruction boundary;
  - RegData port and 8 breakpoints;
  - an SRAM overlay monitor `d32mon.bin` on the F9 hotkey;
  - D32DBG protocol for the Pi.
* Estimate: phases of 32-42 / 20-27 / 12-18 agent-hours.

## M12 — Hotspot/JIT CPU and ROM flag markup (when suitable)

* The idea (user, 31 Oct): a hotspot/JIT CPU for turbo, and marking up the ROMs
  where an instruction's flag results are never used.
* Architect's first view, to test:
  - In the FPGA, flag logic is parallel and nearly free. The hardware analogue
    of a JIT is a faster turbo micro-architecture (pipelining, prefetch,
    single-cycle BRAM, fused sequences, 6309-style cycle counts), with 1×
    untouched.
  - Software JIT only pays on the Pi (M8), and SPI latency limits that to a
    Tube-style co-processor model.
  - Static ROM analysis is still useful data on hot routines. Watch out for
    self-modifying code and RAM copies of ROM.
* Deliverable: options, expected speed-ups vs plain turbo, cost, and whether
  any of it is worth doing.
* **Closed 7 Nov:** docs/investigations/hotspot-jit.md. Turbo kept (M10.2 + posted writes, M10.2b, M10.3 fast media, M10.4 patched ROM); no JIT, no flag markup; FP acceleration by PC in the later pile.

## Giving back to XRoar

* Ready on the Mac: `D32Next/xroar-contrib/xroar-cue-crash.zip` (test tape,
  one-line cas_pulse_in fix, readme). Send it if Ciaran replies.
* Possible next contributions if wanted:
  - per-machine tick rates (PAL Dragon 64/200 14.218 MHz, PAL CoCo 14.237534 MHz);
  - our tracing patches 0001-0006;
  - hardware checks of the PIA corner cases and the D64 padding HS.
* Stay pinned to XRoar 1.12.1 (upstream since then has no behavioural change in
  the chips we ported). Re-check upstream before M9.2/M9.3.
* Use asm6809 2.17 (Resources/XRoar) for hand-written test ROMs.

## Validation extras (any time; need material from the user)

* ~~Stewart Orchard's tmgtest_v1_3 Dragon timing suite: core vs XRoar.~~ Done
  17 Nov (branch tmgtest): sim/system `tmgtest` (full tier) / `tmgtest-short`,
  all 61 pages identical to XRoar on the 32 and 64 (ISSUES 2026-11-17).
* VDG: a write into a text row between its scanlines (Julian's point) vs XRoar.
* MC6847T1 font against silicon, if a decap turns up.

## Post-v1.0 investigations (user, 1 Nov)

* **i-MMU-nity on the Dragon 32** (user, 14 Nov): the MMU RTL isn't
  machine-specific, but NitrOS-9 L2 has only a Dragon 64 recipe (stage0_d64).
  Check after v1.0: boot the L2 disk in XRoar `-machine dragon32` with
  immunity, then the RTL; OS-9's video-memory placement rule and the 32's
  memory pressure with the default software are the open questions.

* **M14 Serial out of the Next.** Can the Next's USB ports act as serial ports
  to and from the Dragon 64 (printers are the obvious use, so check the effort
  is worth it), possibly with the Pi Zero as the intermediary? Starting
  points: the D64 ACIA (MOS6551) is already modelled, so this is mostly
  routing it to a real UART; check what the KS3 USB ports actually connect to
  before anything else; Dragon printers were mostly parallel (PIA printer
  port), so a printer path may need that too.
  Write-up: docs/investigations/m14-serial.md (printer to SD file ~8-12 h; 6551 only with M15).
* **M15 Network via the ESP8266** (Phoebus's idea; KS2/KS3 have one on a
  UART). What is possible within the Dragon's memory and speed: ACIA ↔ ESP AT
  firmware for terminal/telnet-style use; DriveWire-style disk and network
  over serial (NitrOS-9 has Dragon DriveWire drivers); the ESP or Pi doing the
  heavy lifting (TCP, TLS, HTTP) behind a simple byte or block protocol.
  Shares the UART plumbing with M14 and M8.
  Write-up: docs/investigations/m15-network.md (Becker port + helper DriveWire server, then ESP channels; ~45-75 h).
  Discuss with the user before starting (16 Nov: questions on what DriveWire can support).
  Plan: docs/investigations/pi-storage-network.md (16 Nov, Pi-hosted hard disks + network: DriveWire over a Becker port bridged to the Pi's UART, staged P0-P11; ESP kept as non-Pi fallback).
  **P3 + P4 in XRoar (os9dw, 17 Nov):** tools/os9dw: own DriveWire server
  (pyDriveWire is Python 2 only), `dwgen.sh` adds rbdw/dwio/X0-X3/scdwv/N1-N4
  to the user's own OS9Boot (Dragon OS-9 V1.2/V2.0, Tandy OS-9 L1
  V1.00-V2.01, NitrOS-9 L1 D64) with a Level One patch (D.Clock poll hook,
  uncleared D.DWSubAddr), NitrOS-9 recipes (CoCo 1 booted over DriveWire,
  Dragon L2 + MMU); gate tools/os9dw:short/all. Sim halves wait for P1
  (the core's Becker port). Plan doc "As built".
  17 Nov (branch becker): P1 Becker port (DragonDOS $FF49/$FF4A, RS-DOS $FF41/$FF42, menu row "Becker: off / Pi"), P2 Pi UART on GPIO 14-17 (115200-2M, 921600 used), P0 Pi check script (tools/pi/pi-check.sh, NextPi and AlpineNext) built; NitrOS-9 L1 boots over DriveWire in sim (system + board). Next: P0 report from the user, sim front end for the tools/os9dw scenarios on the core (sim halves of P3/P4), P1m MPI, the Pi server from Boisy Pitre's C server (AlpineNext/musl; no Python 2 there).

* **M16 Dragon Beta / Dragon 128** (user, 1 Nov; first look by the Architect).
  - Hardware (MAME dgn_beta driver notes; World of Dragon forum, Phill's
    research): two 6809E at 2 MHz sharing one bus (TSC arbitration). CPU 2 is
    a DMA engine for the WD2797, woken by NMI through a PIA. A TTL/PAL MMU
    gives 16 task sets × 16 pages of 4K into 1 MB (256 blocks), with registers
    at $FE00-$FE0F and the task select in PIA 2 at $FCC0. 256K RAM (up to 768K).
    MC6845 CRTC with 80-column attribute text and 16-colour graphics; no SAM or
    VDG. 3 PIAs, a 6551 (address unknown), a 16K boot ROM with the OS-9 Level 2
    bootstrap, and an 8K character ROM.
  - FPGA cost is modest: a second mc6809i, a 6845, the MMU and a new video
    path; RAM in KS3 SRAM. It's a separate bitstream.
  - Blocker: no trustworthy reference. XRoar doesn't do the Beta. MAME's
    driver has been "not working" since MESS 0.138, and its open points
    include the system task, $C0, the palette, the graphics modes, the ACIA
    address and the CRTC clock. Schematics are partial, and only one or two
    boards are known.
  - So it can't be "XRoar-exact". First step: collect the boot/char ROMs, a
    bootable Beta OS-9 L2 disk in the right format, Phill's notes and the
    partial schematics, and ask the board owner (Richard) whether he can do
    checks. Then get a software model to boot OS-9 L2 before any RTL.
  - Update (user, 2 Nov): John Whitworth is currently bringing MAME's Beta
    driver back to working order. His videos show it booted and running
    graphical demos of the various modes. His fixed driver is the natural
    reference and software model; it answers most of the open points above.
    Ask him for his findings, and check its licence before porting from it.

* **M17 Patched DragonDOS or our own "NextDOS"** (user, 7 Nov). For speed,
  M10.3 fast media (an FDC with no rotational latency, in hardware) helps
  every program that uses the disk, so a DOS patch adds little on top of
  turbo. The real case for a DOS of our own is different: it could be
  shipped freely under GPLv3, so users would need no DragonDOS dump for disk
  support, and it could add SD-native features (DIR of the card, mounting
  images, long names). It would have to be a clean-room implementation of the
  DragonDOS command set, BASIC hooks and disk format (CoCo precedent:
  SDC-DOS and HDB-DOS). The FDC stays either way, for OS-9, other DOSes and
  games with their own loaders. Investigate after M10.3.
  **Disk images streamed from the SD card** (user, 15 Nov; goes with M17):
  hold only the tracks in use in SRAM (fetched by the helper during head
  steps, written back after) instead of whole 720K images. Removes the
  MMU/drive trade-off (today 2 MB leaves one drive, 512K three: the SRAM map
  has 56 pages left for disks with 2 MB, two full drives need 92) and
  allows larger or hard-disk images. ~40-60 h; risks: cycle-exact WD2797
  timing at 1x, turbo/fast disk. A 1 MB MMU option or image-sized slots
  were considered and declined (partial answers, no XRoar reference).
  Write-up: docs/investigations/m17-nextdos.md (streaming ~45-60 h first; NextDOS ~130-190 h, own decision).
  **Decision (user, 16 Nov):** NextDOS is dropped (no benefit we need and
  don't have). When the time comes, implement the streaming track/cylinder
  buffer as in the write-up (FDC timing stays exact). DriveWire (M15/M18) to
  be discussed later; the user has questions about what it can support.
  Timing-based copy protection is moot: VDK/JVC images hold only sector data.
* **M18 Hard disks** (user, 15 Nov). CoCo 3 OS-9 had hard-disk drivers
  (one is mentioned in Super Extended Basic Unravelled II; it turned out to
  be Jeff Vavasour's emulator-only virtual hard drive). Are hard disks viable
  for us, in OS-9 on both machines and on the Dragons under BASIC, perhaps as
  a NextDOS option? Needs SD-streamed images (M17) for anything larger than
  SRAM.
  Write-up: docs/investigations/m18-harddisk.md (DriveWire hard disks with M15, +6-10 h; Glenside IDE on demand ~35-45 h).
  Plan: docs/investigations/pi-storage-network.md (16 Nov, Pi-hosted hard disks + network; original OS-9 answer; BASIC access; MPI as stage P1m before IDE; corrects m18 on `ide-dragon` and on IDE needing M17).

* **Fast disk at 1x** (user, 16 Nov: worth having because it works).
  **Done (fd1x, 16 Nov; efa1985..d6ca659).** dragon_core passes fast_media to the WD2797 at
  any turbo (was turbo > 1x only): no rotational wait, ~2 byte times before
  the first byte, index pulses kept. Off by default; not cycle-exact while
  on; off, 1x stays bus-cycle-exact (gates unchanged). Gate: sim/system
  `fastdisk` = fdos (DragonDOS COPY at 1x fast: screen and disk = plain 1x,
  2.64x faster; 16x fast 3.14x) + frsdos (CoCo RS-DOS LOADM + DSKI$ at 1x
  fast = plain 1x, DSKI$ 1.73x faster). GUIDE section 11, RELEASE-NOTES updated.

* **Fast tape loading** (user, 1 Dec; branch tapefast): XRoar's `-tape-fast`
  ROM intercepts in rtl/cas_fast.v (CPU-substituted code, the tape held and
  fast-forwarded), setting `fasttape=`; trap logs and RAM = XRoar's on
  sim/system `make tapefast`. Design: docs/investigations/tape-fast.md.
  D64 64K mode (user, 1 Dec; branch d64fast): a second trap set for the
  64K BASIC in RAM, each trap only if the routine's first byte is BASIC's;
  XRoar gets the same symbols from our patch (tools/xroar-ref 0012, and
  upstream/0001 against 1.13.1 for Ciaran Anscomb). Open: pad_auto without
  fast, rewrite.

## Later pile

* DOS and filesystems: DOSPlus 4.9b / SuperDOS checks; exFAT.
* Video and media: PAL composite colour rendering; WAV tapes (via the Pi).
* Machine switch without reboot.
* FP acceleration by PC (M12 option f): bit-exact engine for the ROM FP
  routines; ×3.1-6.8 on FP-heavy BASIC on top of turbo; 600-1000 LUT,
  40-80 h per ROM family.
* Hardware-evidence loop (Julian's SAM/VDG captures).
* Out of scope unless requested: Dragon Professional (Alpha) and CoCo 3.
* **Much later: SuperSprite-FM+ cartridge** (V9958 VDP + VRAM, YM2149, YM2413;
  some of its software needs a 6309).
  - MAME's `bus/coco/dragon_msx2.cpp` is this board, but it has known problems,
    so it's a starting reference only. List its known issues before trusting it.
  - The user owns a board (unassembled) for hardware captures of the doubtful
    parts.
