# Machine snapshots: save and load the running core (investigation, 5 Dec 2026)

Request (user, 5 Dec, for v1.2): "I wonder if it's feasible to take and load
snapshots of the core during a run."

Sources read: docs/investigations/debug-monitor.md, docs/BOARD.md "CPU debug
monitor (M11)", "Helper SoC and OSD menu", "Keyboard"; the dragon_core.v
header (register map, MMU, turbo, ports) and the flop declarations of
dragon_core.v, mc6809i.v, sam6883.v, pia6821.v, vdg6847.v, wd2797.v,
cas_player.v, cas_fast.v; docs/investigations/bram.md; fw/media.c (SRAM map),
fw/menu.c (rows), fw/board_cfg.h (SD clock). XRoar 1.13.1 `src/snapshot.c`,
`serialise.c`, `part.c` and the `ser_struct` tables of `mc6809/mc6809.c`,
`mc6821.c`, `mc6883.c`, `mc6847/mc6847.c`, `wd279x.c`, `vdrive.c`,
`dragondos.c`, `rsdos.c`, `mos6551.c`, `ram.c`, `cart.c`, `dragon/dragon.c`,
`dragon/immunity.c`, `machine.c`; XRoar 1.12.1's tables for comparison.

## Summary

* **Feasible, and it can be cycle-exact.** A snapshot taken at a "snap-safe"
  instruction boundary and loaded into a fresh run continues with the same bus
  trace and the same frames as the uninterrupted run. The M11 debug unit
  already provides most of the machinery: it stops the whole machine at an
  XRoar instruction boundary, reads and writes the CPU registers and the RAM,
  and the helper reaches the MMU RAM in SRAM. What is missing is a way to read
  and write the ~1,600 bits of device state (SAM counters, PIA latches, VDG
  raster, FDC timing, tape position, MMU registers, ...). Today almost none of
  it is writable, and much of it is not readable either (§1).
* **RTL: a state chain.** In each module the flops that matter are chained
  into one shift register that moves only while the machine is stopped. The
  helper rotates it 32 bits at a time through two new `mr_*` registers: it
  reads the chain out (rotating leaves the machine as it was) or shifts a saved
  chain in. A chain needs one 2:1 mux per bit and no read mux, so it is the
  cheapest way to make state both readable and writable. A tool generates the
  chain's field table for the firmware and the test bench. It also checks that
  every flop in the chained modules is either in the chain or listed with a
  reason (§1.3).
* **Snap-safe point.** A new one-shot stop `SNAP` waits for the first boundary
  where: the VDG is building a non-active line and showing a non-active line
  (vertical blank or border); the FDC is idle; the tape motor is off; the
  recorder is not armed; the Becker queues are empty; turbo is at 1x with no
  posted writes. Memories (VDG line buffer, FDC layout RAM, tape prefetch) then
  hold nothing the resumed run needs. On a PAL Dragon this window covers ~38 %
  of every frame, so a snapshot normally takes <= 20 ms of machine time. During
  disk or tape activity the firmware waits up to 2 s and then reports "busy"
  (§2).
* **Cost: ~+900 LUT (range 700-1,300), ~+90 FF, 0 BRAM.** That takes the
  Dragon from 75.7 % to ~80 % LUT, the CoCo from 76.8 % to ~81 %. Firmware: ~5
  KiB in the existing SRAM monitor overlay (it has ~7 KiB free), nothing in
  BRAM. Save or load takes ~0.3 s for 32/64 KiB of RAM, plus 4-7 s when the 2
  MB MMU RAM is included (§5).
* **Format: our own chunked file `.D32S`** (RIFF-like chunks; device state as
  named fields, so a newer core loads an older file). Media are referenced by
  path, with their size and CRC-32. XRoar 1.12/1.13 snapshots (v2 tag format)
  can be imported and exported for dragon32/dragon64/coco machines with an
  idle FDC. Do this with a host converter (`tools/snap/xsna.py`), not in the
  helper. Its main value is as an independent check of our state mapping
  against XRoar (§3).
* **UI**: F5 / NMI+5 quick-saves to slot 1, F6 / NMI+6 quick-loads after a
  confirmation, and a "Snapshots" page in the F11 menu offers 4 slots, "Save
  as..." (named, in `machines/<core>/snaps/`) and "Load..." (the file browser).
  Every load first writes `undo.d32s` (§4).
* **Effort: phases 1-2 (RTL, tb, gates, firmware, UI) 32-46 agent-h**; polish
  6-10 h; XRoar interop 12-18 h (§7).

## Decisions (user, 5 Dec 2026; binding)

1. **Media by reference, never embedded**: a snapshot names each medium by
   file name with its size and CRC-32. On load the media are reloaded; if
   one can't be found or has changed, the user may continue anyway.
   * **Tape**: the snapshot stores the tape file reference and the exact
     position (pulse index within the .cas: byte `tape.pos`, bit/pulse
     `tape.nb`/`tape.np`, the CUE engine `tape.c_*`, the phase and the motor
     state, all chain fields). On load with the same file the tape is wound
     to that position, so a multi-load game continues at the right block.
     Missing or changed file: the user chooses "continue without tape",
     "keep the current tape at its position" or "keep it rewound". A real
     tape on EAR is noted, not restored.
   * **Recorder**: the file and the write position are stored; on load the
     default is to keep recording at the end of the file (never overwrite
     what was recorded after the snapshot).
   * A **tape counter** on the media menu's tape row is wanted (phase 2 UI);
     phase 1 exposes the position as the chain fields above
     (tools/snap/snap_layout.h).
2. **XRoar snapshot conversion**: later (phase 4), not now.
3. **Snapshots are in every build**: no build parameter leaves them out (the
   `SNAP = 0` parameter of section 5.1 is dropped).

## Phase 1 as built (snap1, 5 Dec)

* **Chain**: 296 fields, 1,815 bits + 9 pad = **1,824 bits (57 words)**,
  the same for the Dragon and CoCo builds (one layout id). Each module ends
  every always block that owns chained flops with `if (sn_sh) {fields...,
  link} <= {link_in, fields...};` (the last assignment wins, so nothing else
  in the block changes; a 1-bit link flop per segment). Differences from
  section 1.1: the CPU is chained whole (225 bits: no reliance on dead
  temporaries at a boundary); the tape player's running pulse (`cnt`,
  `active`, `ff_left`) and the prefetched unit (`rbyte`, `rvalid`) are
  chained too (the CUE engine reads one unit ahead, so a re-fetch would skip
  one); the VDG's `tail` is a flat 136-bit register; cas_fast is all
  SNAP-SKIP (snap_ok needs its hold low).
* **Registers** (dragon_core header, DEBUG): SCTL 0x0C4 W [2] SNAP, [0] shift
  32, [1] rotate; R [0] shifting, [3] stopped by SNAP, [15:4] length, [31:16]
  id. SDATA 0x0C5: bit i = the i-th bit out / in, so a save and a load use
  the same word order; the pad makes every transfer whole words. Stop reason
  9; DCTL R [29] SNAP armed.
* **Timing**: the chain shifts only in ce clks (`sn_sh = ce && ...`), so the
  chained flops stay in the multicycle set (no XDC change); snap_ok is made
  of ce flops (the every-clk conditions are sampled at ce into `sn_ok`); a
  shift waits until the media port and the FDC's disk port are idle
  (`sn_iq`), so no answer can arrive while the chain moves.
* **tools/snap/chain.py**: yosys `proc` (no flatten) of dragon_core for both
  builds; every flop and written memory must be chained or in a `//
  SNAP-SKIP: names (reason)` comment of its module; checks the segments'
  links; writes dragon_core's SNAP_LEN/SNAP_ID/SNAP_PAD and
  `tools/snap/snap_layout.h` (name, id = CRC-16 of the name, offset, width);
  `--check` fails if either is stale (sim/system `snapchain`). The layout and
  the format code (`tools/snap/snapfile.h`: chunks, CORE as named fields)
  live in tools/snap/ for now; phase 2 includes them from the firmware.
* **Keys** (so that phase 2 needs no RTL): helper MENU [3] = F5 / NMI+5,
  [4] = F6 / NMI+6, press edges, menu open or not, W 1 clears
  (rtl/board/helper/helper.v, ks3_board.v).
* **Cost** (sim/board `synth`, yosys synth_xilinx of ks3_top, 5 Dec, vs
  origin/main f19203e): LUT 18,591 -> 20,109 (**+1,518**, +8.2 %), FF 8,488
  -> 8,452 (-36: the flattened VDG tail and the link/controller flops are
  offset by flops yosys now merges), BRAM unchanged. Per module: wd2797
  +391, dragon_core +319 (MMU registers, controller, SCTL/SDATA read), vdg
  +221, mc6809i +182, cas_player +152, PIAs +95, sam +65. Yosys counts
  ~1.18x Vivado's LUTs on this design (18.6k vs Vivado's ~15.7k = 75.7 %),
  so expect **~+1,300 LUT in Vivado (~82 %)**: the top of section 5.1's
  range (700-1,300); the Vivado build (LUT, WNS) is the user's.
* **Test bench**: sim/system tb `--snap-save TICK FILE` (repeatable),
  `--snap-load FILE`, mutants `--snap-drop FIELD`, `--snap-flip FIELD`,
  `--snap-vbmut`. Gate `snap` / `snap-short` (tools/snap/snaprt.sh):
  scenarios bas (keys, sound), raster (mid-row writes), cart (autorun
  timer), d64 (64K mode, ACIA), dos (LOAD and RUN after the load: seek, rotation and index exact), tape (gapped file,
  motor stops between blocks), coco (NTSC CoCo), mmu (2 MB walk), mut.

## Phase 2 as built (snap2, 6 Dec)

* **Space** (the resident had 28 bytes over its 3 KiB stack guard; the
  guard and MEM_KB are unchanged): the overlay region grows to **56 KiB from
  0x112000** (ks3_board's frame buffers use lines 0-287 of each 512-line
  buffer, so 0x112000-0x113FFF was free too; media.c already asserted
  MON_BASE >= 0x112000). The same holes in buffers 0 and 1 take the
  monitor's symbol table (9 KiB, 0x0D2000, was overlay .noinit) and the
  snapshot work areas (6 KiB, 0x0F2000). The testbench-only write and SRAM
  tests (HW_TEST [1:0]) moved from main.c into the overlay (-1.1 KiB of
  BRAM text); one `crc32()` replaces media.c's inline CRC loops and serves
  the overlay. Result: resident 37,008 of 40,960 B (stack 3,952 B, was
  3,100), overlay ~47.9 of 57.3 KiB.
* **Resident hooks only**: F5 / F6 (MENU [3]/[4], menu open or not) call
  `hdr->snap(api, op)`; the menu's **Snapshots** row (drawn at row 2 above
  Drive 1, reached with Up from Drive 1; its index is the last, so no other
  row moved) calls the page; when the menu opens, `snap(api, 0)` refreshes
  the tape counter (SLOT_TCTR, SRAM page 14) that menu.c draws at the right
  of the tape row. The API gained bd_list, media_init/mount/eject/rewind/
  save/roms, crc32 and pointers to media_msg, fastfp, fp_new, fp_crc.
* **fw/snap.c** (overlay): the .D32S writer and reader as in section 3:
  HEAD {1, SNAP_ID, TICK}, CONF = the settings file text (d32next.cfg as
  media_save writes it: machine, ROMs, options and the media paths), MEDA =
  17 words (size and CRC-32 of the SRAM image of drives 1-4, tape, cart; 0 0
  for the recorder; the BASIC CRC FASTFP is for, FASTFP, ROMCRC), CORE (the
  chain as named fields, from a table fw/Makefile generates from
  tools/snap/snap_layout.h), RAM_ (64 KiB), MMUR. Files in ROM_DIR (not a
  snaps/ folder: the blockdev has no mkdir and adding one to the resident
  costs ~0.5 KiB): slot1-4.d32s, undo.d32s, NAME.D32S.
* **Load order**: checks first (family, media, fast FP rule), prompts, then
  SNAP stop + undo.d32s (the machine's tape fields kept for "keep the
  current tape"), a cold reset (HW_ROM [1]: the old program cannot touch the
  new media), CONF via media_init(0) (an MMU change: drives off,
  media_roms(1)), media, page 19 + FASTFP if the BASIC changed, SNAP stop,
  the chain (the machine's own, the file's fields over it by id/width;
  "older core" warning if fields are missing), RAM, MMU RAM, go. A load
  that cannot reach a snap point within 2 s still continues after the cold
  reset (no undo then).
* **Tape counter**: the position (tape.pos) as a percentage of the file,
  read through the chain at a SNAP stop when the menu opens (<= 62 ms of
  machine time). While the motor runs (no snap point) it is blank: a live
  counter needs a readable position register in the core (RTL, not done).
* **Video**: one relock after a load (section 2.2; phase 3 makes it seamless).
* Not done: the monitor's `snap` / `snapl` commands; a "truncate the
  recording to the snapshot's position" choice (the recorder always appends).

## Phase 3 (snap3) as built (6-7 Dec)

The user's UI decisions of 6 Dec, firmware and its test only (no rtl/).

* **Folders**: everything is on the boot card in ROM_DIR
  (`0:/machines/<dragon|coco>/`): `snaps/<NAME>.D32S` (named), `snaps/UNDO.D32S`
  (written before every load but its own) and `snaps/quick/SNAP<nnnn>.D32S`
  (quick saves). No D: listing, no navigation. `save()` makes the folders of
  the path it is given (`bd_mkdir` for `snaps`, then `snaps/quick`; "exists"
  counts as made), so the card needs no preparation. The names are long names
  (`.D32S` has four letters): each file costs the card a short name
  (`SNAP0001~1.D32`-style) too.
* **`bd_mkdir(path)`** (blockdev.h, blockdev_fatfs.c over `f_mkdir`: FR_EXIST
  gives 0; blockdev_stub.c) is the last member of `struct mon_api`; no other
  member moved. Resident 37,528 -> 37,884 B (+356: `f_mkdir`, `dir_clear`,
  `remove_chain`, `sync_fs` came in), stack 3,432 -> 3,076 B of the 3,072 B
  guard (unchanged). To keep the guard, menu.c's two "New blank disk" strings
  became one with the extension patched for the CoCo (same text, -26 B of
  strings). Overlay 47,908 -> 48,788 B of 57,344.
* **The page** (menu row Snapshots): two lines, "Save snapshot" and "Load
  snapshot". Save: the name form (A-Z 0-9, 8 characters), pre-filled with the
  stem of the first mounted of Cart, Drive 1, Tape (uppercase, only A-Z 0-9,
  cut to 8; blank when none is mounted or the stem has no such character);
  Enter on a blank name: "Type a name". An existing `NAME.D32S` asks
  "Replace NAME?" (Enter replaces; DELETE or any other key goes back to the
  form). Load: a list: "Undo last load" (`snaps/UNDO.D32S`, "Nothing to undo"
  when missing), "Quick saves (n)" (Enter: the second list, newest first;
  "No quick saves" when n = 0), then the named `.D32S` files in `snaps/`
  except UNDO.D32S, alphabetical without case (the long name is shown). Bksp
  or DELETE goes back one level (list -> quick list -> page -> the media menu);
  a failed load leaves the list open with the reason on the status row.
* **Quick save / load** (F5 / F6, NMI+5 / NMI+6; the key-release and menu
  handling of the F5/F6 path as in phase 2): F5 scans `snaps/quick/` for
  `SNAPnnnn.D32S` (exactly four digits, 0001-9999, any case; other names are
  ignored) and saves N+1 (SNAP0001 when none), toast "Saved SNAP0007";
  N = 9999: "Snapshot folder full". F6: "Load SNAP0007?" (ENTER load, DELETE
  cancel) for the highest N, or "No quick saves". One scan (`qscan`: a
  bitmap of the numbers in SRAM, the count and the highest) serves F5, F6 and
  the list.
* **Lists and caps** (SRAM 0x0F2000-0x0FFFFF, 56 KiB: ks3_board uses lines
  0-287 of each 512-line buffer, snap2): file data 2 KiB, a snapshot's CONF
  2 KiB, the quick bitmap 2 KiB (9,999 bits = 1,250 B), then the named list at
  +6 KiB, 40 B an entry. The quick list has no cap: the bitmap holds every
  number, so "(n)" is the real total and the list scrolls over all of them
  (Up/Down, PgUp/PgDn). The named list keeps 1,000 entries (the region would
  take 1,280); a sorted insert, so when more exist the alphabetically last
  ones drop out and the status row says "More snapshots not shown". 1,000
  rather than 1,280: the insert moves entries in SRAM and its worst case grows
  with the square of the count.
* **Removed**: the four slots, `slot_txt`, "Save as...", "Load...", the D: root
  listing, the S/L prompt. `snap.c`'s header comment is the design record.
* **Test**: sim/board `snap` (run 1: the card has no `snaps/`; F5 x2 with a
  POKE between them -> `quick/SNAP0001.D32S` and `SNAP0002.D32S` (checked with
  mtools and d32s.py); F6 + Enter loads SNAP0002 (the poke is back); Save
  snapshot TEST, Replace (DELETE back, then Enter), the Load lists as OSD rows,
  loading TEST, Undo last load; run 2: crafted `snaps/FPON.D32S` and
  `BADCRC.D32S`: "Nothing to undo", "No quick saves", the Fast FP refusal, the
  missing-media prompt, Undo). Gate results: docs/progress/snap3.md.

## M10.4 fast FP multiply (fastfp, 5 Dec): what phase 2 must do

dragon_core's `fp_on` (ROM 0 reads from the patched copy, FP_PAGE 19) is
chained, so a snapshot keeps which copy the CPU runs (a save in the middle of
a patched multiply resumes in it). The copy itself and FASTFP (media 0x021)
are helper state, not in the chain: before a load resumes the machine,
phase 2 must make page 19 for the snapshot's BASIC ROM and set FASTFP as at a
ROM load (main.c's `fp_new` path: the d32mon.bin overlay's patcher), or, if
it cannot (no fastfp.pat, another ROM), refuse a snapshot whose fp_on is 1.
A load that changes fp_on sweeps the ROM cache by itself (fp_tc). The ROM
cache, fp_tc and fp_clr are SNAP-SKIP.

## 1. State inventory

"R" = readable today (M11 debug map, helper registers), "W" = writable today.
"Chain" = what the design puts in the state chain. Bit counts are from the RTL
declarations (combinational `always @*` regs excluded) and are approximate.

### 1.1 Machine state

| part | state that matters to resume | R | W | snapshot needs |
|---|---|---|---|---|
| CPU (mc6809i) | A B X Y U S PC DP CC (112 bits) | yes (0x084-08A) | at a boundary | existing port, or chain them (uniform) |
| CPU interrupt/halt state | NmiPin, NmiVar, NmiArmed, NmiLatch(D), IRQ/FIRQ Latched + Sample2, HALTLatched, DMABREQ Latched/Sample/Sample2, SwiNoInt, UseHeld, SkipHalt, HeldNMI/FIRQ/IRQ, IdxArm (~22 bits) | no | no | chain. Mid-instruction state is excluded by stopping at `BOUNDARY` (CpuState = FETCH_I1, temporaries dead) |
| RAM | 64 KiB BRAM (D32: 32 KiB used, index {Zcol[6:0], Zrow}) | yes (RADDR/RDATA, stopped) | yes | window, as today |
| MMU RAM (M9.2) | 512 KiB / 2 MiB in SRAM pages 224-255 / 128-255 | yes (helper SRAM window) | yes | helper copies it |
| MMU registers | `mmu_tr` 128, `mmu_i0`/`i1` 16, `mmu_q` (taken at reset) | no | no | chain 144; `mmu_q` from the settings |
| SAM | CR 16 (V, F, P, R, M, TY: write-only on the chip) | yes (0x0B4) | no | chain |
| SAM video counters | b3, xdiv2/3, b4, ydiv2/3/4, b15, vin; hs/fs_prev (~33) | no | no | chain |
| SAM cycle | pos, n_q, running_fast, extend_slow (12) | no | no | chain. At a boundary the SAM is `at_start`. s_q, nwe_q, ras*, zrow/zcol are reloaded at the next cycle_start, so they are skipped (they sit on the 7 ns RAM-address path) |
| PIA0, PIA1 | CR 6, DDR 8, OR 8, CA/CB 1-2 lines, irq1/irq2 flags, irq out, cx2 out source/sink, the delayed IRQ/strobe/restore events (irq_q, stb_q, rst_q + counters 15), edge history 3 (~55 each) | DDR/OR/CR/pins (0x0B0-0B3) | no | chain 110 |
| VDG | mode inputs come from PIA1 PB (no own state); raster: pos 10, scan 9, PAL padding pad/pal_line 14, vfall/pfall, nb/issued 12, hr, vq_on/vq; render state as XRoar (GM, nA_G, CSS*, row, vram_bit, g/sg data, colours, border/bcol, render_mode, vram_index/remaining, l/r border remaining, beam_pos, h_*); one-tick delay d_* 22; output side o_* 27 + `tail` (34 x 4, the stale right edge); registered outputs 11 | vmode only | no | chain ~390. Not chained: `vram` (32 x 9 fetch buffer), `lbuf` (744 x 4 BRAM), `fat`, font: only pixels of the line being built/shown come from them, which the snap-safe rule makes border/blank (§2) |
| cartridge | ROM in SRAM page 47 (by CRC), autorun timer cart_cnt 21 + tgl/lvl | CARTCRC | via the menu | settings + chain 23 |
| DragonDOS / RS-DOS latch | drive select, density, NMI enable, motor (DragonDOS); HALT enable, INTRQ/DRQ flags (RS-DOS): `sel`, `dden`, `side`, `nmi_en`, `hen`, `iq`, `drq` in wd2797 | no ("no FDC latch shadow") | no | chain (in the FDC's segment) |
| FDC WD2797/2793 | ST TR SR DR CR tmp 48, state 5, pending event ev_q/ev_at 33, dir/side/dden/type1/int flags/is_step, step delay, bytes left 10, index holes 3; machine time `tick` 32; rotation and head: idx_at, ridx_at, tstart 96, hk/hr/rk/rr/rrem 37, the index event chain m_v/m_st/m_now/m_rk/m_rr ~52, head cylinders of 4 drives 32, wps, pres 4 (~375) | ST/TR/SR/DR/CR (0x0B5/6) | no | chain ~375. Not chained (rule: FDC quiet): the fast-media fetch `f_*`, time pipeline `p_*`, write-track `wt_*`/`fr_*`, grow/zero/layout toggles. `g_*` geometry is decoded again when the disk is inserted. `lay` (track layout shifts, 1024 x 8 BRAM): see §2 |
| ACIA (D64) | command 8, control 8 (status reads constant $10) | yes (0x0B7) | no | chain 16 |
| D64 ROM select, 64K mode | PIA1 PB2 (combinational), SAM TY/M | via PIA/SAM | — | covered by PIA/SAM; `d64` is a setting (cold reset) |
| CoCo PB2/PB6 link | combinational | — | — | nothing |
| tape player (cas_player) | pos 22, cur 8, nb/np 4, ph/bcnt 10 (content parse), section timing pw0/pw1 36, silence s_rem 24, CUE engine c_on/c_tp/c_pos/c_k/c_kind/c_a/c_end/c_w0/c_w1/c_sil/c_eot ~150, pres_q (~250) | no (CTRL/STAT: present, motor) | no | chain ~250 with the motor off. `cnt`/`active`/`ff_left` (a running pulse) only if motor-on snapshots are wanted (phase 3). The prefetch (rbyte/rvalid/rbusy/rdrop, every clk) is dropped on load and fetched again |
| fast tape (cas_fast) | trap state ~150 bits | no | no | rule: idle (it only runs with the motor on) |
| tape recorder | ring pointers, pulse FIFO, motor/flush state | some (RWP, STAT) | no | rule: not armed; the firmware closes a recording before saving |
| audio | DAC = PIA1 PA7-2, mux = PIA0 CA2/CB2, single-bit = PIA1 PB1 | — | — | covered by the PIAs; `bus_hi` (sound-bus level) chain 1 |
| keyboard, joysticks | live inputs (matrix and comparator are combinational on `keys`/`joy_axis`) | — | — | nothing (XRoar does not save them either); on load the firmware waits until all keys are released |
| turbo (M10.2) | tm, sc, tq, pd, pw_n/pw_r/pw_a/pw_d, tdiv, tclk, fq, pq... | — | — | rule: tm = 0 and the buffer empty (SNAP forces `tw` = 0 while armed). The turbo setting itself is a helper setting |
| warm reset | warm_req, warm_d, pia_late | — | — | rule: none pending |
| Becker port | 2 x 1 KiB queues (BRAM) + pointers | — | — | rule: both empty (a DriveWire transfer in flight delays the snapshot) |
| debug unit | TICK 40, CYC 32; breakpoints and watchpoints are user settings | TICK, CYC | no | chain TICK, so XRoar tick numbers continue after a load; the trace ring is cleared |
| misc glue | dbus 8 (XRoar CPU->D, seen by reads of undecoded addresses), fs_seen_low, started | no | no | chain 10 |
| Multi-Pak | not in the RTL | — | — | nothing |

Totals: about **1,600 chain bits**: CPU 134 (with the registers), SAM ~50,
PIAs 110, VDG ~390, FDC ~375, tape ~250, MMU 144, misc ~95 (ACIA, cart timer,
TICK, dbus, bus_hi...). The same chain serves Dragon 32 and Dragon 64, because
the D64 parts are always built into Dragon bitstreams. The CoCo build's chain
differs (RS-DOS latch, no ACIA), so it carries its own layout id.

### 1.2 Helper-side state

Everything here is already known to the firmware. It goes into the file as
settings, not as chain data:

* the machine (D32 / D64 / CoCo: bitstream + `d64`), the ROM files and their
  CRC-32s (BASIC, D64 IC17/IC18, CoCo ext/bas, DOS, ROM cartridge), the DOS
  choice;
* the media: drives 1-4 (path, card, size, CRC-32, write protect, VDK flag),
  the tape (path, size, CRC-32, CUE offset); the dirty-sector write-back is
  flushed before saving, so the image on SD matches the machine's RAM;
* settings: turbo, MMU size, fast disk, fast tape, Becker, artefacts, and the
  monitor's breakpoints (optional).

### 1.3 The state chain (RTL)

Each module with chained state gets three ports: `sn_sh` (shift in this clk),
`sn_i`, `sn_o`. Inside every always block that owns chained flops, the shift
becomes the first branch:

```
always @(posedge clk)
    if (sn_sh) {cr, ddr, orr, cx1, cx2, irq1, irq2, ...} <= {ddr, orr, ..., sn_i};
    else if (reset) ...           // the block as it is today
```

The segments of a module are concatenated, and dragon_core links the modules
into one chain that ends in a 32-bit shift register `SDATA`. Two new registers
in the DEBUG range control it:

* `0x0C4 SCTL`: W [0] shift 32 (the core runs 32 shift clks and then clears
  [0]), [1] rotate (the bits that leave the chain re-enter it: used for saves),
  [2] SNAP, a one-shot stop at the next snap-safe boundary (§2), reason 9.
  R: [0] busy, [15:4] chain length in bits, [31:16] layout id.
* `0x0C5 SDATA`: R the 32 bits shifted out last; W the 32 bits shifted in
  next.

`sn_sh` is allowed only while `dbg_stopped && BOUNDARY && snap_ok` (in the
same clks where a debug register write is allowed). Every chained flop then has
`cep` low, so the shift never overlaps machine time. The 1,600 bits move as 50
words, in well under a millisecond.

**Layout tool** `tools/snap/chain.py` (a Python script, run by `make`):

1. It reads the `if (sn_sh) {...}` lists and the declarations, and emits
   `fw/snap_layout.h` (field id, name, width, offset per build: Dragon /
   CoCo) and the tb's copy.
2. **Completeness check** (a lint gate): every non-memory, non-combinational
   reg of the chained modules is either in the chain or in a `// SNAP-SKIP:
   name ... (reason)` list (e.g. `zrow zcol (reloaded at cycle_start)`, `f_*
   p_* wt_* (FDC quiet)`, `snd_prev (trace only)`). When a new flop is added
   anywhere, the check fails until someone decides which side it belongs to.

Why a chain, not a word-addressed write port per register: both put one mux in
front of each flop's D input (~0.5 LUT per bit), but a chain needs no read mux
(~0.25 LUT per bit) and no address decode, and its field list exists once in
the source. Xilinx readback/GRESTORE (CAPTUREE2 + ICAP) was considered and
rejected: restoring goes through GSR, which hits the whole device (helper,
video, HDMI), and the RAM BRAMs are in use.

## 2. Restore fidelity and the rules

### 2.1 The snap-safe point

`snap_ok` (combinational, ~20 LUT):

```
snap_ok = BOUNDARY && !tm && pw_n == 0 && !tq        // 1x, no posted writes
          && vdg_vb                                  // !active(scan) && o_kind != L_ACTIVE (or PAL padding)
          && fdc_quiet                               // state idle, no fetch/write-track/zero/grow pending
          && !cas_motor && !recorder_armed
          && becker_empty && !warm_req && started
```

* **Why vertical blank.** The VDG's fetch buffer `vram`, the line buffer
  `lbuf` and `fat` hold pixels only: the CPU never sees them. Everything the
  CPU and SAM can observe (the fetch strobes, `nb`/`issued`, HS/FS timing, the
  SAM V counters) is in flops. So **any boundary would already give a
  CPU-exact resume**, and only the first one or two lines of pixels could be
  wrong. When the line being built and the line being shown are both border or
  blank (active scanlines are 38-229; `o_kind` for the output line), the
  output comes from `o_bcol`/`tail` (chained), and the resume is
  **frame-exact** too. The window is scanlines 230-261 + 0-37 + the 50 PAL
  padding lines: ~120 of 312 lines on a PAL Dragon (~7.6 ms of every 20 ms) and
  70 of 262 on an NTSC CoCo. The first boundary after a cold reset (tick 64,
  scanline 0, output blank) is inside it, which the load path uses.
* **FDC quiet** keeps the fast-media, time-pipeline and write-track machinery
  (~700 flops) out of the chain. The rotation, index pulses and head positions
  keep running while idle and are chained, so the next command after a load
  finds its sector at the same tick. A busy FDC means a command is in progress
  (the DOS polls or waits on NMI/HALT). It ends within one revolution, or
  within a few for a multi-sector command, so waiting is cheap.
* **Tape motor off.** Most programs turn the motor off between files, so
  snapshots work between the blocks of a multi-file tape and during the game.
  Snapshots in the middle of a block need the running pulse (`cnt`, `active`)
  and cas_fast in the chain: +~100 LUT, phase 3 if wanted.
* **Turbo**: while SNAP is armed the core treats turbo as off (`tw` = 0, as
  when the motor runs), so `tm` clears at the next slow access and the posted
  writes drain. Turbo is not cycle-exact anyway; the setting comes back after
  the load.
* **SYNC/CWAI/HALT**: these never reach a boundary while they wait. The usual
  case (SYNC until the FS IRQ) wakes at the start of vertical blank and the
  window follows at once. The firmware gives up after 2 s ("Busy: disk or tape
  active, try again") and cancels SNAP (DCTL [8]).
* **From the F11 menu**: the menu's pause stops at any tick, not at a
  boundary. "Save" therefore releases the pause, arms SNAP (<= 20 ms of
  machine time, one resume alignment) and saves at the stop. The user sees
  only the OSD message.

### 2.2 What a resumed run matches

| case | bus trace | frames | notes |
|---|---|---|---|
| own snapshot, same build | exact (cycle-exact from the stop on, TICK continues) | exact | the board relocks once (below) |
| own snapshot after the user ran DSKINIT/a format in that session | exact unless the formatted track is read again | exact | `lay` holds the formatted tracks' IDAM shifts (DragonDOS: -6). Without the optional `LAY` chunk (§3), a reload puts those tracks back on the standard timing, a few hundred ticks off per sector. Phase 3: a helper window on `lay` (~20 LUT) |
| fast disk / turbo / fast tape on | not exact (by design of those options) | — | functionally correct |
| DriveWire server mid-session | — | — | the queues must be empty; the server may see the guest retry after a load |
| XRoar import, idle FDC | exact if the field mapping is right (proved by the §6 gates) | first frame: up to 2 lines of the line being built/shown, when XRoar saved in the active area | XRoar saves at any boundary |
| XRoar import, FDC busy / unknown cart / other machine | refused | | |

**Board video on load.** The board's write side keeps its own copy of the
stream position (`wx`/`wl`, `pz_*`), which a load makes stale: the restored
VDG is at another line. Phase 2 accepts one relock (one picture roll on
HDMI/VGA or one mixed frame in FB builds), the same known limitation as a
debug stop before the first frame. Phase 3: two outputs from the core (the
restored VDG line and position after a load) let the board set `pz` from them
and release when its replacement stream gets there: seamless, ~30-40 LUT.

## 3. File format

### 3.1 Recommended: our own `.D32S`

RIFF-like: an 8-byte magic `D32SNAP\0`, then chunks of {4-char id, uint32
length LE, data, pad to 4}. Unknown chunks are skipped.

| chunk | contents |
|---|---|
| `HEAD` | format version, family (Dragon/CoCo), layout id, firmware build id, TICK, flags (frame-exact, imported) |
| `CONF` | machine, `d64`, ROM file names + CRC-32s, DOS, cartridge, MMU size, turbo, fast disk/tape, Becker, artefacts |
| `MEDA` | per drive: card, path, size, CRC-32, write protect; tape: path, size, CRC-32, CUE offset |
| `CORE` | the chain as named fields: {field id 16, width 8, value bits}. A loader maps by id. A field missing from the file gets its reset value plus a warning ("snapshot from an older core: the resume may differ"); fields it does not know are skipped. This handles RTL changes between releases the way XRoar's tagged `ser_struct` elements do |
| `RAM_` | 32 KiB (D32) or 64 KiB, raw, in our RAM index order ({Zcol, Zrow}, as RADDR); the XRoar converter translates to and from XRoar's `ram` part (`ram.c`, organisation per RAM_ORG) |
| `MMUR` | 512 KiB / 2 MiB, only when the MMU is enabled; blocks of 4 KiB that still hold XRoar's power-on pattern are written as a flag |
| `LAY_` | optional: the FDC layout table (phase 3) |
| `NOTE` | optional name, date (from the Next RTC if readable), 32 x 16 text-screen preview for the browser |

A D32 snapshot with 32 KiB of RAM is ~33 KiB; a D64/CoCo one is ~65 KiB.

### 3.2 XRoar compatibility

XRoar 1.12.1 and 1.13.1 write the same "v2" format (`snapshot.c:136-152`):
the header tag 0x23 + `"/usr/bin/env xroar\n# 6809.org.uk\n"`, then the
machine as a tree of parts (`part.c:468-483`). Each part has a DATA tag with
its name followed by its `ser_struct` elements: tag/length pairs as varints
(`serialise.c:119-138, 249-262`), with nested sub-parts. The element tables of
mc6809, mc6821, mc6883, mc6847, wd279x, vdrive and dragon are identical in the
two versions (diffed). So our xroar-ref (1.12.1) can write and read the same
files XRoar 1.13.1 users have.

What XRoar stores, and how it maps:

* **CPU** (`mc6809.c:65-91`): halt/nmi/firq/irq lines, the state-machine
  state, the registers, nmi_armed, the latches and `*_active`. XRoar yields
  only at the end of an instruction (`mc6809.c:1346-1354`), with state
  label_a (before the interrupt check). Our stop is after the check. On import
  the CPU is loaded at FETCH_I1 with the latches, and FETCH_I1 decides
  dispatch the way it does after a debug CC write. Export: state = label_a.
* **Events as relative times**: `ser_type_event` writes `at_tick - now`
  (`serialise.c:653-668`), `ser_type_tick` likewise. Our state is in
  absolute ticks (FDC `tick`/`idx_at`/`tstart`, PIA delay counters, VDG
  `pos`), so the conversion is `ours = TICK + dt`, or `dt = ours - TICK`.
* **SAM** (`mc6883.c:193-241`): S, Z/V row/col, RAS, nWE (per-cycle: ignored
  on import), rate flags, V/F/P/R/M/TY, the 8 V counters {input, value,
  output}: one to one with our b3/xdiv/ydiv/b4/b15/vin.
* **PIAs** (`mc6821.c:32-65`): CR/DDR/OR, cx1/cx2, irq flags, irq, the
  irq/strobe/restore events (our delay counters, patch 0010), source/sink:
  one to one.
* **VDG** (`mc6847.c:130-175`): mode bits, colours, render state,
  scanline_start (tick), beam_pos, scanline, hs fall/rise events, vram index,
  border counters; PAL padding via the dragon part. Our raster pos =
  TICK - scanline_start. Our one-tick-delayed copies (d_*) and output stage
  (o_*) have no XRoar field. At a boundary they follow from the others, but
  each needs a rule in the converter, and this is the riskiest part of the
  mapping. XRoar's vram buffer (`MC6847_SER_VRAM`) is pixels only.
* **FDC + vdrive** (`wd279x.c:40-70`, `vdrive.c:75-92, 253-260`):
  registers, state + state_event, flags, crc/dam/bytes_left; head
  position, track_start_cycle, index events, per drive the cylinder and the
  **disk filename**. Import requires the idle state.
* **DOS latches** (`dragondos.c:54-59`, `rsdos.c:54-59`), **ACIA**
  (`mos6551.c:31-33`), **i-MMU-nity** (`immunity.c:39-41` + its RAM): one to
  one.
* **RAM** (`ram.c:180-200`): raw bytes per bank.
* **ROMs and carts by name**, not contents: `machine_config` bas_rom /
  extbas_rom / altbas_rom are strings such as `@dragon32` or file paths
  (`machine.c:41-64`), and `cart_config` has the type (`rom`, `dragondos`,
  `rsdos`) and the rom name. Import: match the machine architecture and cart
  type and use our ROM settings, with a warning that ROMs are not verified
  (XRoar stores no CRC). Export: write XRoar's default names (`@dragon32`,
  `@dragon64`, `@coco`, `@dragondos_compat`...) so XRoar uses its own ROM
  list.
* **Not in XRoar snapshots**: the tape (neither position nor file),
  keyboard, sound, Becker. Import leaves our tape as it is (as XRoar does).
  Export loses the tape position.

**Feasibility.** Import and export are both feasible for dragon32, dragon64
(incl. 64K mode and the ACIA), coco/cocous with no cart, a ROM cart,
DragonDOS or RS-DOS, the i-MMU-nity, and an idle FDC. Cost:

* a tag-stream reader/writer (~150 lines of Python, or ~1.5-2 KiB of RV32
  code);
* the field mapping per part (~400 lines of Python; ~3-4 KiB on the helper),
  of which the VDG pipeline rules and the CPU interrupt state are the work;
* the xroar-ref patch 0011 (`XREF_SNAP_AT`: write a snapshot at the first
  instruction hook in the snap-safe window at or after a tick), and the gates.

**Recommendation.** Our own `.D32S` on the device, plus **XRoar import/export
as a host converter** `tools/snap/xsna.py`, in phase 4. On the helper it would
not fit the overlay's free ~7 KiB next to the snapshot code itself, and a PC
user who has XRoar can run the converter. The converter is worth having even
if no user asks for it: an XRoar-written snapshot loaded into our core and
compared against XRoar's own continuation is the strongest independent test of
the state mapping (§6).

## 4. UI

* **Keys**: **F5 / NMI+5** quick save to slot 1 (OSD toast "Saved slot 1",
  ~0.3 s). **F6 / NMI+6** quick load: the OSD asks "Load slot 1? Enter / Esc",
  because a load throws away the running state. F5 and F6 are unused today (F1
  F2 F4 F7 F9 F10 F11 F12 are taken, F8 is reserved for turbo); the NMI+digit
  convention is ks3_board's. Both keys go to the helper the way F9 does (a
  MENU bit, not a pause), so the stop happens at the snap-safe boundary.
* **F11 menu**: one new row, "Snapshots", which opens a page in the style of
  the ROMs page:
  `Slot 1-4` (Enter on one: save / load, with its date and machine shown),
  `Save as...` (a name form, as "New disk"), `Load...` (the file browser
  filtered to `.D32S`, either card), `Undo last load`.
* **Where**: `0:/machines/<dragon|coco>/snaps/` on the boot card:
  `slot1.d32s`-`slot4.d32s`, `undo.d32s`, named ones `<NAME>.D32S`. Named
  files can live on either card.
* **Monitor**: `snap "f"` / `snapl "f"` (the overlay holds both). From a
  breakpoint stop it runs on to the next snap-safe point before saving, and
  says so.
* **What is stored**: RAM + MMU RAM + chain + settings + media by reference.
  Media are not embedded (see question 1).
* **Load when things differ**:
  - other family (a CoCo snapshot on the Dragon bitstream): refused, with
    "needs the CoCo core";
  - other machine within the family (D32 <-> D64), other ROMs, DOS, cart,
    MMU size: the firmware applies the snapshot's settings (as the menu would:
    ROM pages reloaded, cold reset), then loads. A ROM whose file is missing,
    or whose CRC differs: "ROM <name> not found / differs: load anyway?";
  - media: drives and tape are mounted from the stored paths (skipped when the
    same file is already mounted). Size or CRC-32 differs: "Drive 1 changed
    since the snapshot: Load anyway / Load without disks / Cancel". This
    matters: the DOS in the restored RAM may hold a stale FAT and write it
    back. A missing file leaves the drive empty, with a warning;
  - layout id differs (newer core): load by field id, warning as in §3.1.
* **Load order** (firmware): settings and cold reset if needed -> mount the
  media while the core runs (the FDC must see an insertion at a tick before
  the chain overwrites its state) -> SNAP stop (<= 20 ms; after a cold reset
  the first boundary, tick 64) -> RAM, MMU RAM, chain -> clear the trace ring
  -> GO -> wait until all keys are released.

## 5. Cost

### 5.1 RTL (estimate; M11 phase 1 came out at 1.85x its estimate, so read
the range)

| part | LUT | FF | BRAM |
|---|---|---|---|
| chain muxes, ~1,600 bits at ~0.5 LUT/bit (many absorbed into existing D LUTs; one `en \| sn_sh` per distinct enable) | ~800 | 0 | 0 |
| SCTL/SDATA, 32-shift counter, rotate, SNAP one-shot + `snap_ok`, turbo off while armed | ~70 | ~80 | 0 |
| exports: `vdg_vb`, `fdc_quiet`, recorder armed, Becker empty | ~15 | 0 | 0 |
| board: SNAP key bits (F5/F6 -> MENU bits) | ~10 | ~4 | 0 |
| **total (phases 1-2)** | **~900 (700-1,300)** | **~90** | **0** |
| phase 3: board relock ~35, `lay` window ~20, tape motor-on (+cnt, active, ff_left, cas_fast ~200 bits) ~100 | ~155 | ~10 | 0 |

Result: Dragon ~16.6k LUT (~80 %), CoCo ~16.9k (~81 %). BRAM unchanged at
39.5/50. **Timing**: the chain mux adds a level in front of D only where the
existing D logic has no free LUT input. The critical single-cycle path (CPU ->
SAM -> BRAM address, ~7 ns slack) stays out because zrow/zcol/s_q are skipped.
The CPU registers are on multicycle-2 paths. (A `SNAP = 0` parameter was
proposed here; the user chose snapshots in every build, 5 Dec.)

### 5.2 Firmware

In the monitor overlay (SRAM 0x114000, 48 KiB, ~41 KiB used today):
chain/RAM/MMU I/O and the SNAP handshake ~0.8 KiB, chunk writer/reader ~1
KiB, CONF/MEDA apply (reusing media.c/menu.c functions through the API
table) ~1.5 KiB, the Snapshots page and key handling ~1.2 KiB, the field
table ~0.5 KiB rodata: **~5 KiB**. The resident (BRAM) only gains the F5/F6
dispatch (~0.1 KiB). Streaming goes through a 512-byte buffer in the
overlay's bss; no SRAM staging area is needed.

### 5.3 SD time

* RAM through the window: a PicoRV32 load/store loop at ~20 clks per byte
  = ~23 ms (32 KiB) / ~46 ms (64 KiB) at 28.6 MHz.
* SD writes: SPI at 7.1 MHz (`board_cfg.h:18`) is ~0.89 MB/s raw, and with
  polled bytes and FatFs ~300-500 KB/s: a 65 KiB file in **~0.15-0.25 s**, plus
  ~50 ms to open/create it. The write-back flush before a save adds up to ~1 s
  only if a disk is dirty.
* MMU RAM: 2 MiB = **~4-7 s** (512 KiB: ~1-2 s), with a progress bar.
  Skipping power-on-pattern blocks shortens this for a machine that has used
  little of it.
* Load: the same, plus mounting media that differ (as today: a 720K image in
  ~1.5-2 s).

## 6. Testing

1. **tb support** (sim/system): `--snap-save TICK FILE` arms SNAP at TICK.
   At the stop the tb reads the chain and RAM through the `mr_*` port, exactly
   as the helper does (rotate, so the run continues), and writes `.D32S` with
   the same C code the firmware uses (built for the host). `--snap-load FILE`:
   cold boot, SNAP stop at the first boundary, write RAM/MMU/chain, GO.
2. **Gate `snaprt`** per scenario and seed: run A uninterrupted for N frames;
   run A' with a save at T (the save itself must leave the trace unchanged:
   A' = A minus the stopped clks, as `--pause` is proven); run C = load the
   file and continue. Compare C against A from the stop on: bus trace (the tb
   offsets its tick by the restored TICK), frames, the RAM at the end, the
   FDC/tape event logs. Scenarios: BASIC with sound (DAC + single-bit), a
   raster-effect program (mode switches mid-frame), D64 in 64K mode with ACIA
   writes and the ROM switched, DragonDOS with a disk mounted (idle, then `DIR`
   after the load: rotation and index exact), a multi-file .CAS saved between
   files (motor off) and continued, CoCo RS-DOS, i-MMU-nity (`tools/mmutest`),
   cart autorun timer. 8 random T per scenario in the long form, 2 in the
   short one (~10 min).
3. **Completeness lint** (`chain.py --check`), plus mutants that must fail
   `snaprt`: one field dropped from the chain (PIA1 CRB, a SAM counter, FDC
   `tstart`), and `vdg_vb` forced to 1 (frames must differ, which shows the
   rule is needed).
4. **Idle equivalence**: with `sn_sh` = 0 the core must be today's core. All
   existing gates run with the chain built in. Optionally, a yosys
   `equiv_make`/`equiv_induct` run proves the `SNAP = 1` netlist with `sn_sh`
   tied low equivalent to `SNAP = 0`. Since phase 1 edits the always blocks
   of every device module, its targeted gates are the short gates of every
   area (cpu, vdg, sam/pia, dos, tape, d64, coco, mmu, turbo, dbg) + smoke.
5. **sim/board `snap`**: F5 -> a `.D32S` on the virtual card (the chunks
   checked); change the machine (type, poke); F6 + Enter -> RAM (peek), frames
   and registers match; the relock behaviour; a load across D32 -> D64 with a
   ROM change; the "disk changed" prompt; the helper stack high-water; save and
   load time in clks with the SD model.
6. **XRoar cross-check** (phase 4): xroar-ref patch 0011 writes a `.sna` at
   the first hook in the window at or after a tick, and keeps tracing. `xsna.py`
   converts it, our tb loads it, and C's trace must equal XRoar's from that
   tick. The other way round: our save -> `.sna` -> `xroar-ref -load` -> its
   trace must equal our continued run. Both directions over the snaprt
   scenarios; a VDG mid-active-line import is checked for the CPU trace only.

New gate area `snap` in tools/gates.sh: `snap-short`, `snap` (long), lint
`snapchain`, board `snap`. A later change to a chained module runs
`snap-short` (the area table lists all chained modules).

## 7. Phases, effort, risks, questions

| phase | content | agent-h |
|---|---|---|
| **1** | RTL: chain in mc6809i (aux + regs), sam6883, pia6821, vdg6847, wd2797 (+ `fdc_quiet`), cas_player, dragon_core (MMU, ACIA, cart timer, TICK, misc), SCTL/SDATA, SNAP + `snap_ok`, turbo off while armed; `chain.py` (layout + lint); ce_flops/XDC exceptions for `sn_sh` | 10-14 |
| | tb `--snap-save/--snap-load`, the host build of the format code, `snaprt` scenarios + mutants, the area gate runs, a Vivado check (LUT, WNS) | 8-12 |
| **2** | firmware: format writer/reader, chain/RAM/MMU I/O, CONF/MEDA apply, load order, Snapshots page, F5/F6 (+ board key bits), slots, undo, monitor `snap`/`snapl`; sim/board `snap`; BOARD.md/GUIDE.md/TESTPLAN | 14-20 |
| | **phases 1-2** | **32-46** |
| 3 | polish: seamless board relock, `LAY_` chunk + `lay` window, tape motor-on (cas_player pulse + cas_fast in the chain), MMU block skipping, text preview in the browser | 6-10 |
| 4 | XRoar interop: `xsna.py` both ways, xroar-ref patch 0011, cross gates, docs | 12-18 |

**Risks**

* **LUT budget.** +0.9k (up to 1.3k) on a device at 76-77 %: ~80-82 %
  after. That is room for snapshots but takes half of the remaining headroom
  a 6309 (~2k) would also want. Mitigation: the `SNAP` parameter; measure
  after phase 1's first Vivado run before starting phase 2.
* **Churn in every device module.** Each always block with chained flops gets
  a new first branch. A mistake changes the idle machine. The full gate list,
  the idle-equivalence check and the lint cover it.
* **Missed state.** A flop left out shows up as a rare divergence after a load.
  The completeness lint plus random-T `snaprt` over many scenarios find it.
  The mutants prove that the gate can see one.
* **Timing.** The extra D-input level on chained flops. Critical flops are
  skipped where they are reloaded anyway (SAM per-cycle latches); check WNS.
* **Media consistency.** A disk changed after the snapshot can be corrupted
  by the restored DOS. The CRC check and prompt (§4), or embedding
  (question 1).
* **Format evolution.** Named fields with defaults (§3.1); the layout id
  tells "exact" from "best effort".
* **XRoar mapping** (phase 4): the VDG's delayed/output stages and the CPU
  interrupt pipeline have no direct XRoar field, so the converter derives
  them, and the cross gates prove it.

**Questions for the user** (answered 5 Dec: see "Decisions" at the top)

1. **Disks: reference or embed?** Recommended: by path + CRC-32, with a
   "changed since the snapshot" prompt. The alternative embeds each mounted
   image (+180-720 KiB and ~0.5-2 s per disk on save and load), so a snapshot
   is self-contained and safe to share.
2. **XRoar snapshots for v1.2?** Recommended: own format in v1.2, with the
   XRoar converter (host tool, phase 4) as a follow-up unless you want to
   exchange snapshots with XRoar soon. On-device import is not planned (it
   would need overlay space).
3. **Keys and the LUT spend.** Are F5 / F6 (NMI+5 / NMI+6) with a confirm on
   load right, and is ~+0.9k LUT (to ~80 %) acceptable in every bitstream?
   The alternative is to leave snapshots out of some builds via `SNAP = 0`.
