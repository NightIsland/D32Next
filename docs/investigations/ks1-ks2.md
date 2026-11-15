# Investigation: KS1 and KS2 boards

## Re-investigation 15 Nov 2026

Why: Phoebus has said publicly that all software should run on all Next
machines. The user doubts that this core can, and wants evidence before any
offer to the Next team (ROADMAP R v1.0 step (d)). This section re-checks both
31 Oct conclusions: "KS1: no usable toolchain" and "KS2: basic Dragon 64
build". The 31 Oct text stays below as the record.

Short answer:
- **The toolchain is no longer the reason KS1 is out. Fit is.** ISE 14.7 is
  still downloadable and the Next team and the BBC core build KS1 bitstreams
  with it today. But the core without turbo, MMU and debug monitor
  still measures **13.2k LUT and 29 BRAM36**. KS1 has 9.1k LUT6 and the
  equivalent of 16 BRAM36. The Dragon's 64 KiB RAM alone would fill every KS1
  block RAM.
- **KS2 doesn't fit as a "basic Dragon 64" without a big rework either**: it
  needs about 4.4k LUT (a third) removed. The only cheap KS2 build is one
  without the disk controller (tape, cartridges and SD tape images only).
- A CoCo build costs the same as a Dragon build (13,209 vs 13,203 LUT), so
  everything below applies to it too.

### 1. The Next team's statement

**Phoebus's statement: not found.** I searched specnext.com (latest distro,
multicore and firmware pages), the Crash Live 2026 talk listing (YouTube,
18 Oct 2026, Henrique Olifiers and Phoebus Dokos), Spectrum Computing,
theqlforum, stardot and MiSTer forum results, and Kickstarter updates. Several
of these could not be read from here: the proxy refused itch.io (the Leonis
"ZX Spectrum Next DB" devlog posts "Crash Live 2026: The Next Team Talks" and
"Unboxing Week + Zero Day" turn up in every search for this, and are the
likeliest written source), gitlab.com, kickstarter.com and the misterfpga and
spectrumcomputing forums. The Facebook group and Discord are not searchable.
**The user should ask for the exact wording or a link.**

The nearest published statement is from Henrique Olifiers (SpecNext Ltd),
interviewed by Damien McFerran in Time Extension, 24 Jul 2025, asked whether
existing owners would miss out once the KS3 has a bigger FPGA:

> "No, never. This is a core tenet of the project: anything we do has to run
> on Issues 1 & 2, there's no obsolescence, period."
>
> "The QL core runs on all three machines." [...] (a 68882 maths co-processor
> add-on) "it's likely it will only fit in the Issues 2 & 3."
>
> "That's how we ensure no one gets left behind once they join the Spectrum
> Next community."

("Issues 1, 2, 3" there are the KS1, KS2 and KS3 machines.)

What it does and doesn't require:
- It is about **what the Next team does** ("anything we do") and about not
  leaving owners behind: existing Next software, drivers and games must keep
  running on older machines. The text says nothing about community cores, and
  nothing about distro or firmware rules for them.
- The same interview accepts that **a feature can be too big for the older
  boards** (the 68882 for the QL core "only fit in the Issues 2 & 3"). The
  QL core already differs by board: its developer wrote "I can boost it at
  least in KS2, KS1 can't keep up" (lliont, theqlforum, 8 Dec 2024).
- The published rules for third-party cores (specnext.com/multicore) say
  nothing about supporting every board. Firmware 26.11 loads `core.bit` on
  issue 2 (KS1, and issue-3 clones such as N-Go), `core2.bit` on issue 4
  (KS2) and `core3.bit` on issue 5 (KS3). It checks the part in the bitstream
  header and refuses a core built for another board
  (docs/investigations/distro-26.11.md). So a core can be KS3-only, and KS1
  and KS2 owners get a clear message, not a crash.

### 2. Fit: measured costs

Method: yosys 0.33 `synth_xilinx` of the whole `ks3_top` (both clock chains,
HDMI, helper, OSD), in several configurations:
docs/investigations/ks12/synth.sh, results.txt and blocks.py (per-module
breakdown from a hierarchical run). Calibration: the flattened `abc9` run of
today's Dragon build gives **14,680 LUT / 37 BRAM36**. Vivado gave
**14,563** (default) and **14,791** (Explore), with 38.5 BRAM. So the
flattened yosys figures can be read as Vivado figures (±2 %; BRAM +1.5).
The hierarchical runs over-count by about 17 %: they can't push constants
across module ports. Use them only for the split between blocks, scaled.
Plain `abc` (the only mode yosys has for `xc6s`) over-counts a further
24 % on either family (xc7 19,837 vs xc6s 19,706 for the same build), so
**the LUT6 count of this design is the same on Spartan-6 as on Artix-7**.
Slice packing is worse on Spartan-6: half its slices (SLICEX) have no carry
chain or wide muxes.

| build (flattened, xc7) | LUT | BRAM36 | removed |
|---|---|---|---|
| Dragon today (full) | 14,680 | 37 | |
| no turbo | 14,386 | 29 | −294 LUT, −8 BRAM (the ROM cache) |
| no MMU | 14,382 | 37 | −298 LUT |
| **min**: no turbo, MMU, debug monitor | **13,203** | **29** | debug monitor ≈ −885 LUT |
| CoCo min | 13,209 | 29 | |
| min on xc6s (plain abc) | 15,884 | 28.5 (57 RAMB16 + 2 RAMB8) | (abc over-count, see above) |

Turbo was removed by tying the core's `turbo`/`fast_media` ports to 0 in a
scratch copy of ks3_board.v. DEBUG and MMU are existing dragon_core
parameters. No RTL in the repo changed.

**Per block, "min" build** (hierarchical run scaled to the 13.2k total;
treat each figure as ±15 %):

| block | LUT | BRAM36 | needed for a basic D64? |
|---|---|---|---|
| WD2797 FDC (XRoar wd279x/vdisk/vdrive port, 192 LUTRAM) | 3,550 | 0.5 | disks only |
| MC6809 CPU | 2,230 | | yes |
| helper: PicoRV32 1.0k + bus 0.55k + OSD font 0.12k | 1,680 | 10.5 (40 KiB) | SD media, menu |
| core glue: RAM/ROM ports, media port, keyboard, misc | 1,390 | 16 (Dragon RAM 64 KiB) | yes |
| board glue: loader, SRAM arbiter, genlock line buffers, OSD overlay, SD SPI, debounce | 1,390 | 1 | yes (part) |
| VDG 6847 | 950 | 0.5 | yes |
| SAM 6883 | 780 | | yes |
| HDMI encoder (TMDS, audio packets) | 490 | | VGA would do |
| tape player (CAS/cue) | 360 | | tape from SD |
| 2 × PIA 6821 | 340 | | yes |
| diagnostics template | 80 | 0.5 | no |
| top, membrane, joystick, SRAM ctl, DAC | 220 | | yes |
| **total** | **≈13.2k** | **29** | |

**Budgets.** Assumed routing margin:
- KS2 (XC7A15T-1): **≤ 85 % = 8,840 LUT** for a dependable build, 90 %
  (9,360) at most. Our KS3 builds already need Explore to close timing at
  71 %. The -1 part is about 15 % slower. Vivado placement on 7-series gets
  unreliable above about 85-90 %. BRAM ≤ 24 of 25.
- KS1 (XC6SLX16-2): **≤ 80 % = 7,290 LUT**, 85 % (7,745) at most. The SLICEX
  half and ISE's weaker packer and placer, and Spartan-6's slower fabric (the
  CPU→RAM path is already 32.5 ns of 34.9 on the KS3's -2 Artix-7). BRAM 32
  RAMB16 = 16 BRAM36.

| | KS3 today | KS2 | KS1 |
|---|---|---|---|
| LUT available / target | 20,800 / — | 10,400 / 8,840 | 9,112 / 7,290 |
| "min" core (13.2k) | 63 % | **127 %** (−4.4k to target) | **145 %** (−5.9k to target) |
| BRAM "min" (29) | 58 % | **116 %** (−5) | **181 %** (−13) |

BRAM notes (bram.md and the current RTL):
- The ROMs already come from SRAM (dragon_core `XROM = 1`): BASIC, IC18 and
  the DOS/cartridge use no BRAM. The 8 BRAM36 that turbo uses are its ROM
  cache (`xm_tc`, 32K × 9).
- What remains is the Dragon RAM (16), the helper (10.5), and small buffers
  (2.5).
- **KS1:** the 64 KiB Dragon RAM is 32 RAMB16, which is every block RAM on the
  LX16. So a KS1 build **must** move the Dragon RAM into SRAM (31 Oct item
  A1), whatever else is cut.
- **KS2:** −5 BRAM36. Either the helper firmware goes down to 20 KiB (or its
  code runs from SRAM, bram.md option B), or the Dragon RAM moves to SRAM.

Where 4.4k (KS2) or 5.9k (KS1) LUT could come from (estimates, not measured):
| change | LUT saved | cost |
|---|---|---|
| WD2797 diet (31 Oct A2: buffer to BRAM, shared counters) | 1.0-1.5k | 10-15 h + full disk/OS-9 gates |
| WD2797 split: the helper streams the track bytes (the vdisk/vdrive part in firmware, about 900 helper cycles per disk byte); the fabric keeps registers, CRC and byte timing | 2.0-2.5k | 25-35 h; exactness re-proved by all FDC gates |
| helper → Pi Zero link (31 Oct option) | 1.4k, 10.5 BRAM | 25-35 h; every user needs a Pi Zero |
| helper trim (no RVC decoder, smaller bus, 20-24 KiB firmware) | 0.3-0.5k, 4-5 BRAM | 6-10 h |
| no disk controller at all | 3.55k | loses DragonDOS and OS-9 |
| VGA only (no HDMI) | 0.5k | KS1/KS2 have a 3:3:3 VGA DAC |
| glue trims (one clock chain, no diag, smaller OSD) | 0.3-0.6k | 5-8 h |

A CPU or VDG diet isn't on the list: they are the exact parts.

**Timing:**
- KS3 today: the worst path is CPU → internal RAM address, single cycle,
  +1.9 to +2.4 ns of 34.9 ns.
- KS2 (-1, about 15 % slower): that path would be about 37 ns, so it fails.
  It needs either the reserved CPU → BRAM multicycle, or the Dragon RAM in
  SRAM (registered address, so the path disappears).
- KS1 (Spartan-6 -2, roughly 1.5-2× slower): every ce-gated path needs a real
  multicycle constraint (31 Oct A4), written again as UCF `TIMESPEC`/`TNM`
  groups for ISE.

### 3. Toolchain for KS1

- **ISE 14.7 is still offered by AMD** (legacy ISE page, release 23 Oct 2013):
  - the full Linux installer `Xilinx_ISE_DS_Lin_14.7_1015_1.tar`, 6.09 GB;
  - the full Windows installer, 6.18 GB;
  - "14.7 Windows 10 and Windows 11" `Xilinx_ISE_14.7_Win10_14.7_VM_0213_1.zip`,
    15.5 GB, 2020. This is the "ISE VM" (UG1227): a VirtualBox Linux VM with
    ISE installed.

  An AMD account is needed. The XC6SLX16 is a WebPACK device, with a free
  licence file from AMD's licensing site.
- **It is in active use for the Next's KS1:**
  - System/Next 26.11a ships core 3.03.03 "(Issues 2,4,5)". From 3.03.00 the
    KS1 Next core is split into HDMI and VGA builds to save flash.
  - The QL core ships `core.bit` for KS1.
  - The BBC core's `make_spec_next_release.sh` (Dec 2024, in
    ~/ref/nextcores) builds its KS1 bitstream with
    `/opt/Xilinx/14.7/ISE_DS/ISE/bin/lin64/xtclsh` on Linux. It builds the
    KS2 one with Vivado (`core.bit` = KS1, `core2.bit` = KS2).

  Community instructions exist for current distributions (e.g. "install ISE
  14.7 on Ubuntu 22.04"). There are also old Docker recipes
  (daverichmond/xilinx-ise, bring your own installer).
- **No open toolchain for Spartan-6:**
  - Project X-Ray and nextpnr-xilinx cover 7-series only.
  - prjcombine (prjunnamed) has Spartan-6 geometry and bitstream data marked
    complete. Speed data and verification are not started, and there is no
    place-and-route flow.
- **On the user's Mac** (Apple silicon: Parallels with Windows 11 ARM and
  Ubuntu 24.04 ARM64):
  - The ISE VM is out: it is an x86 VirtualBox image, and Apple silicon can't
    run it nested.
  - Route 1: the Linux installer in the Ubuntu ARM64 VM, with Parallels'
    Rosetta for Linux running the x86-64 binaries. Only the command-line flow
    is needed: xst, ngdbuild, map, par, bitgen, through `xtclsh` as the BBC
    core does.
  - Route 2: the Windows installer in Windows 11 ARM, under x64 emulation (as
    Vivado runs now). Use the command-line tools. Project Navigator is known
    to crash on 64-bit Windows 8+ (the libPortability workaround).

  Neither route is proven on this Mac. It is a **1-2 hour trial**: install,
  then build the BBC core's KS1 project unchanged. One risk: Apple has said
  Rosetta will be cut back after macOS 27, which could end route 1 later.
- The official Next FPGA tree: the copy here (~/ref/next) holds only the
  issue 5 project, and gitlab.com was blocked, so I could not re-check its
  issue 2 ISE project from here. The 31 Oct section used its issue 2/4 tops
  and pin files.

**Answer: KS1 can be built, with ISE 14.7 under emulation on the Mac, after
a short trial. "No usable toolchain" is no longer true. The KS1 blockers are
fit and timing (section 2).**

### 4. Board differences that matter

| | KS1 (issue 2) | KS2 (issue 4) | KS3 (issue 5) |
|---|---|---|---|
| clocking | 2 CMT = 4 DCM (DCM_SP/DCM_CLKGEN) + 2 PLL_BASE; PLL input ≥ 19 MHz, integer M ≤ 64, D ≤ 52 | 5 MMCM + 5 PLL (as KS3) | 5 MMCM + 5 PLL |
| our chains | possible, see below | as KS3 | 2 chains × 2 MMCM + BUFGMUX_CTRL |
| SRAM | 2 × 512K × 8 on one 16-bit bus: ram_addr[18:0], ram_ce_n[1:0] act as byte enables (the BBC KS1 top selects by A0); ce_n[3:2] = the 2 MB upgrade | 2 MB, ram_addr[19:0], cs + lb/ub | 4 MB, ram_addr[20:0] |
| VGA | 3:3:3 resistor DAC | 3:3:3 resistor DAC | 4:4:4 ADV7125, DDR pins, pixel clock pin |
| HDMI | yes (BBC core: ODDR2 at 135 MHz + inverted clock, PLL from 50 MHz) | yes (OSERDESE2 as ours) | yes |
| SD, PS/2, membrane (8×7), joystick (md6 + joysel), audio PWM, Pi GPIO accel_io[27:0], ESP | same signals (BBC KS1 top port list) | same as KS3 | |
| reboot to Next | ICAP_SPARTAN6 | ICAPE2 | ICAPE2 |
| firmware name | `core.bit` | `core2.bit` | `core3.bit` |

Firmware 26.11 refuses a bitstream built for another part. `resource=`,
`config=` and `userfile=` work the same on all boards. Avoid SRAM pages 16, 18
and 21 (specnext.com/multicore). On a 1 MB KS1, all of our pages must be below
64 (1 MB / 16 KiB).

Our clocks on Spartan-6 (worked out here, not built):
- Dragon 64 sys clock: DCM_CLKGEN 50 × 91/160 = **28.4375 MHz, exact (same as
  the MMCM)**.
- Dragon 32 / NTSC CoCo: 50 × 63/110 = **28.636364 MHz, exact**. That is
  better than the KS3's 28.637566.
- Pixel clocks: a second DCM_CLKGEN × 90/19 gives the 5× pixel clock (134.70
  or 135.65 MHz). Then a PLL (D = 1, M = 4) gives the /5 pixel clock and its
  +3 ns phase copy.

  This takes 2 DCM + 1 PLL per chain. Both chains would use all 4 DCMs and
  both PLLs, so a D64-only build would leave one DCM pair spare. The PLL can't
  do the 18/19 step itself: D = 19 drops the PFD below its 19 MHz minimum.
- Risks:
  - DCM_CLKGEN CLKFX jitter on the TMDS clock. The BBC core already feeds HDMI
    from a DCM → PLL chain.
  - Two cascaded DCMs.

  Both are untried.

### 5. Options

The effort below is agent-hours. The user's Vivado/ISE runs and a tester with
that board come on top.

| option | what the user gets | what is lost | est. LUT (target) | effort | risk |
|---|---|---|---|---|---|
| **K2-T: KS2 tape/cart Dragon 64** | D64 (and D32 timing if chain B kept), SD tape images (CAS/cue), cartridges, HDMI + VGA, OSD menu | disk (DragonDOS, OS-9), turbo, MMU, monitor, 6309 etc. | 13.2 − 3.55 (FDC) − 0.4 (helper trim) − 0.1 ≈ **9.2k (88 %)** | 25-35 h: TURBO/DEBUG/MMU/FDC build parameters, issue 4 top, 2 MB map, helper ≤ 24 KiB, -1 timing fix | medium: borderline LUT, but no new logic |
| **K2-D: KS2 D64 with disks, helper** | K2-T + DragonDOS disks | turbo, MMU, monitor | 13.2 − 2.3 (FDC split) − 0.4 − 0.5 (glue) ≈ **10.0k (96 %)** | 60-80 h (FDC split + full XRoar gates; K2-T work) | **high: likely doesn't route** at 96 %; also needs VGA-only (−0.5k) to get near 91 % |
| **K2-P: KS2 D64 with disks, Pi Zero media** | K2-D, media from the Pi | needs a Pi Zero fitted; helper OSD replaced | 13.2 − 2.3 − 1.4 − 0.5 ≈ **9.0k (87 %)** | 80-100 h (FDC split, Pi link + Pi software, board) | medium-high; moves M8 forward |
| **K1-B: KS1 bare Dragon** | D32/D64 with BASIC, cartridges loaded by the firmware (`resource=`), EAR tape; VGA + HDMI | **all SD media**, disk, menu (no helper) | 13.2 − 3.55 − 1.68 − 0.36 − 0.4 (glue) ≈ **7.2k (79 %)** + Dragon RAM in SRAM (mandatory) | 60-80 h (RAM to SRAM + full gates, ISE port of primitives/UCF/clocks, S6 multicycle timing) + toolchain trial | **high**: timing on S6 unknown; result hardly useful |
| **K1-M: KS1 with any SD media** | — | — | ≥ 8.7k with a Pi link and FDC split, ≥ 9.6k with the helper (> 9,112 LUT6) | — | **not possible** |
| CoCo on KS2/KS1 | same rows: CoCo min = Dragon min (13,209) | | | +5-10 h per board | same |

What carries over to KS3 anyway:
- the FDC split (−2k LUT of headroom, e.g. for the 6309);
- Dragon RAM in SRAM (−16 BRAM36);
- the CPU → RAM multicycle (timing margin).

Nothing in K2-T is useful on KS3.

### 6. Recommendation (opinion, separate from the facts above)

1. **Correct the record: toolchain no; fit yes.** Tell the Next team plainly
   that KS1 is out because of size: the core without its extras is 13.2k LUT
   against 9.1k, and its RAM alone fills the LX16's block RAM. This is the
   same reason the team gives for the QL 68882 on Issue 1. No KS1 build,
   unless the team wants K1-B (a bare machine without SD media), which I don't
   think is worth 60-80 h.
2. **Before offering anything for KS2, ask Phoebus for his exact wording** and
   whether it covers community cores. Henrique's published rule is about the
   team's own work and about not breaking existing software. Our core is a new
   extra and takes nothing away from KS1/KS2 owners. The firmware already
   rejects a KS3 bitstream on older boards with a clear message.
3. **If KS2 is wanted, offer K2-T** (tape + cartridges, ~25-35 h) as the only
   honest near-term KS2 build, after the KS3 release. Say that disks on KS2
   depend on the FDC split. Do the FDC split later on KS3's merits, measure
   it, and only then decide K2-D/K2-P. Don't promise disks on KS2 now: the
   31 Oct "about 9.5k after groundwork" was optimistic against today's
   measured 13.2k floor.
4. Run the ISE trial (1-2 h, route 1 then route 2) only if K1-B is ever
   chosen. It is not needed for KS2.
5. Small fix now: tools/next/package.sh writes our KS3 bitstream as
   `core.bit` too, "for older firmware". On 26.11, `core.bit` is the KS1 name
   (refused by the part check, so harmless). But it would clash with any real
   KS1 build, and it makes the folder look as if it supports KS1.

Sources:
- Time Extension, "I Wasn't Expecting This Level Of Success" (H. Olifiers
  interview, 24 Jul 2025):
  https://www.timeextension.com/features/interview-i-wasnt-expecting-this-level-of-success-spectrum-next-boss-on-crowdfunding-cores-and-commodore
- theqlforum, "ZX Spectrum Next (and compatibles) QL Core now available!"
  (lliont, 8 Dec 2024): https://theqlforum.com/viewtopic.php?p=60532
- Crash Live 2026 talk (YouTube, 18 Oct 2026):
  https://www.youtube.com/watch?v=q5RQJJjyyjM
- Leonis devlog (not readable from here):
  https://leonisx.itch.io/zx-spectrum-next-db/devlog/1715478/crash-live-2026-the-next-team-talks
- System/Next 26.11a: https://www.specnext.com/latestdistro/
- Multicore rules: https://www.specnext.com/multicore/
- AMD ISE 14.7 downloads:
  https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/legacy-ise/14_7-windows.html
  and https://www.amd.com/zh-cn/support/downloads/adaptive-socs-and-fpgas/legacy-ise/v2012_4---14_7.html
- UG1227 ISE VM for Windows 10: https://docs.amd.com/r/en-US/ug1227-ise-vm-windows10
- ISE 14.7 on Ubuntu 22.04 (gist):
  https://gist.github.com/aliemo/ce58ea570ee6ffa6dedfa569f87f1c1e
- daverichmond/xilinx-ise (Docker Hub):
  https://hub.docker.com/r/daverichmond/xilinx-ise
- Parallels, Rosetta for x86-64 Linux software:
  https://docs.parallels.com/parallels-desktop-developers-guide/software-development-specific-functions-of-parallels-desktop/using-rosetta-to-run-x86-64-linux-software-on-apple-silicon-macs
- prjcombine database status: https://prjunnamed.github.io/prjcombine
- Local: ~/ref/nextcores/BBC B and Master Core (KS1 ISE and KS2 Vivado
  projects, src/xilinx/bbc_micro_spec_next.vhd); docs/ROADMAP.md (Vivado
  figures); docs/investigations/bram.md, distro-26.11.md;
  docs/investigations/ks12/ (yosys script and results).

---

# Investigation: KS1 and KS2 boards (31 Oct 2026) — the record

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
