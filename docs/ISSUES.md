# Open issues / spec questions

(Agents append here: date, module, issue, proposed resolution.)

## 2026-10-25 — PIA (pia6821.v)

1. **§6.3 interface adapted to XRoar pin semantics.** `pa_in/pb_in/pa_out/pb_out`
   are replaced by `pa_in_sink`, `pa_out_sink`, `pb_in_source`, `pb_in_sink`,
   `pb_out_source`, `pb_out_sink`. `ca2_in`/`cb2_in` become `ca2_in_sink`, `cb2_in_source`
   and `cb2_in_sink`. Outputs are `ca2_out_sink`, `cb2_out_source` and `cb2_out_sink`.
   `cs` is dropped because `access` already includes chip select. Hook strobes are added:
   `pa/pb_preread` (combinational) and `pa/pb/ca/cb_postwrite` (registered).
   Proposed: update §6.3 to match the header of `rtl/pia6821.v`.
2. **Postwrite latency.** The port/Cx2 outputs and `*_postwrite` strobes are registered,
   so a PRB write applied at tick T shows on `pb_out_*` one clk later. XRoar calls
   `mc6847_set_mode` (and the sound hooks) at tick T. The VDG/glue must treat a
   `pb_postwrite` seen in the clk after tick T as having happened at T.
3. **IRQ sampling point.** XRoar's `MC6809_IRQ_SET/FIRQ_SET` happen at cycle end, after
   events ≤ T and before the access. `irqa/irqb` are combinational and give exactly
   that value in the ce clk of tick T. §3/§4 say the 6809 samples on `q_fall`. The
   Architect must decide what the CPU sees (latch irq at `e_fall` and present it to
   the core's sampling, versus sampling at `q_fall`). The trace will check this.
4. **Same-tick event order (assumption).** Pin changes (Cx1 edges, Cx2 input updates)
   are processed before PIA-internal delayed events (IRQ +14, strobe +8/+16,
   restore +24/+48) that fall due on the same tick. This matches XRoar's queue for
   VDG HS/FS, which are queued ≥256 ticks ahead. A source that schedules its
   edge less than 48 ticks ahead (e.g. a cartridge's FIRQ driving CB1) could be ordered
   the other way in XRoar.
5. **Cx1 is edge-on-transition.** The RTL calls the equivalent of `mc6821_set_cx1` when
   the pin changes between ce ticks. XRoar also sometimes calls it with an unchanged level:
   the D64 `pal_hs_inhibit` padding HS rise. That call only matters right after
   `mc6821_reset` (cx1:=0 while the pin is high), so the difference is ignored.
6. **XRoar quirks deliberately reproduced** (possible XRoar bugs; flagging only):
   a) the "Cx1 restore" in `mc6821_set_cx1` fires for CR[5:3]=101 (the *E*-restore
   mode). In CR[5:3]=100 (strobe with Cx1 restore per datasheet), Cx2 is never
   restored by Cx1. b) An active Cx1/Cx2 edge with that IRQ disabled sets
   `irq = cr & 0x40/0x80`, which is always 0. This clears an IRQ already raised by the
   other source. c) `mc6821_reset` clears neither the CRx bit 7/6 flags nor pending
   IRQ/strobe/restore events. d) An IRQ delay event already queued still raises
   irq after a PR read or CR write disables it.

## 2026-10-25 — SAM (sam6883.v)

1. **IRQ sampling point vs `q_fall`.** XRoar (`dragon.c::cpu_cycle`) sets IRQ/FIRQ
   *after* advancing the clock through the whole cycle, i.e. with PIA state as of
   the `e_fall` tick. Spec §3 has the 6809 sample interrupts on `q_fall`, which the
   SAM places 4 ticks (fast cycle: 2 ticks) before `e_fall`. A PIA IRQ edge in those
   last ticks (e.g. from HS/FS) would be seen one CPU cycle later than in XRoar.
   Placement chosen: `q_fall` at position n-5 (n=15/16/17/25) or n-3 (n=8), with the
   E-low half absorbing the 15/17/25 stretch. *Proposed:* Architect checks how XRoar's
   mc6809 latches `irq`/`firq` against the bus trace, then either samples the
   interrupt inputs for the CPU at `e_fall` in dragon_core, or moves `q_fall`.
2. **XRoar lazy VDG fetch artefacts (not reproduced).** XRoar's VDG does its fetches
   in batches (at HS fall, and via `vdg_update` before SAM writes to V (FFC0-C5) or
   M (FFDA-DD) only). Two effects follow, and the RTL does not copy either because
   it fetches at the true tick: (a) at fast rate (R1=1), Vrow/Vcol = Zrow/Zcol of the
   CPU cycle *at the time XRoar catches up*, not at the fetch's own tick; (b) writes
   to R (FFD6-D9) don't call `vdg_update`, so in XRoar fetches still pending see the
   new R. These only matter in R1=1 mode or for mid-line R writes, and only for frame
   dumps. *Proposed:* accept as a documented divergence, and exclude R1=1 frames from
   frame-dump equality.
3. **HS/FS edge timing convention.** The SAM acts on an `hs_n`/`fs_n` edge in the tick
   during which the new level is first present on its input (combinational edge
   detect against the previous tick's level). So the VDG must drive the new level in
   the same tick as the XRoar event, not one tick later from a register. Likewise
   `vrow`/`vcol` are combinational in the `vdg_fetch` tick, so the RAM port must take
   the address in that tick.

## 2026-10-25 xroar-ref (XRoar reference harness agent)

Measurements are in tools/xroar-ref/README.md ("Timing facts").

1. **§3/§4 interrupt sampling ("sample on q_fall, 3/4 through the cycle").** XRoar has no
   q_fall. Each cycle K covers ticks (end[K-1], end[K]]. It runs all events with
   tick <= end[K], then sets cpu->irq/firq from the PIA outputs, and only after that does
   the K data transfer (PIA side effects). The CPU latches irq at the *start* of the next
   cycle. At instruction end, `irq_active` = latch taken at the start of the last cycle,
   so it is the level at the end of the **penultimate** cycle.
   Proposed: register IRQ/FIRQ at every e_fall from the PIA outputs *before* that
   cycle's access, including any event at tick == end[K] (beware same-clock
   ordering). Decide at instruction end from the value registered at the e_fall that
   ends the penultimate cycle. Drop the 3/4 q_fall placement for interrupts.
   NMI: nmi_latch |= nmi_armed & nmi at each cycle start (sticky).
2. **§6.2 VDG fetch timing vs XRoar's lazy fetch.** XRoar fetches the bytes up to
   "now" only at HS fall, SAM V/M writes and PIA1 mode changes, not at 184+16k.
   A CPU RAM write in between is displayed by XRoar but not by an RTL that fetches
   at the true time. The golden boot has 3 such bytes in dumped frames, 2 of them visible:
   frame 62 VDG scanline 42 k=0, and frame 63 scanline 62 k=19. Frames 0-9 have none.
   Proposed: keep true-time fetch in the RTL and have tracediff ignore frame-dump
   bytes that come from fetches flagged `HAZARD` in the XRoar event trace. That trace
   records lt, the line, k and old/new data. Related: SAM R/P/TY writes do not render
   first in XRoar, so an R1 (fast-rate) change mid-line changes the source of
   already-elapsed VDG fetches in XRoar.
3. **§6.2 blanking pixel values.** The spec does not say what `pixel` outputs
   outside the border+active area. To match the frame dump: in VDG lines, ticks 0..133 and
   878..911 after the HS fall are **0 (GREEN index)**, never written by XRoar. Padding lines are 8
   (BLACK) for all 912 ticks. A line is emitted at its ending HS fall, and byte x =
   tick HSfall+x.
4. **§6.3 PIA details the spec omits** (mc6821.c): the Cx1 flag sets immediately, but the IRQ
   output rises **14 ticks** later (EVENT_US(1)) when enabled. A CRx write enabling
   with the flag set raises it at once. The Cx1 input latch resets to 0, so the first
   FS fall at tick 209760 is *not* an edge.
5. **§4 SAM write cycle length.** The length of the cycle that writes
   $FFD6-$FFD9 uses the *old* R. The new rate applies from the next cycle.
   V/M writes call `mc6847_update` (render up to cycle start) before the change.
6. **Reset/HS phase (not in spec).** Cold boot: the VDG is at scanline 0, HS falls at
   912n (n>=1) and HS rises at 64+912n (n>=0). The first CPU cycle ends at tick 16, so every
   HS fall coincides with a slow-cycle end. The rise at 64 comes from machine creation,
   not reset, so after a later reset the HS rise is not re-phased. `vdg_pal`'s line
   counter is never cleared by reset. Only cold boot is defined for M1.
7. Minor: §1 says the reference lives at `Resources/xroar-1.12.1`. In this container
   it is /home/claude/ref/xroar-1.12.1.
8. Minor: M1 says "boots to OK" and "first 10 frames". The OK banner is only complete
   at frame 64 (tick ~18.5M), because the ROM's RAM test takes about 60 frames. The golden
   run therefore covers 70 frames. Frames 0-9 (ticks <= 3 107 184) are the prefix.

## 2026-10-25 — VDG (vdg6847.v)

1. **Mode input timing convention (consistent with PIA #2).** `gm/ag/css` must come straight
   from PIA1's registered PB output. A value first present in the ce clk of tick u+1 is
   treated as XRoar's `mc6847_set_mode()` at tick u. If the glue adds another register, the
   VDG is one tick late. Only changes are acted on (set_mode with the same mode is a
   no-op in XRoar). `vdg_fetch` is combinational from these inputs (¬INT/EXT = gm[0] and
   the 32/16-byte decision), so there is a PIA-reg → VDG → SAM → RAM-address path in one clk.
2. **Fetch bursts (deviation, 16→32-byte switch mid-line).** XRoar's nbytes arithmetic then
   fetches up to ~20 bytes in one call, and the RTL strobes them one per tick, keeping
   XRoar's count and ¬INT/EXT per byte. The known residual differences are:
   a) strobes still outstanding at the next HS fall are dropped. That needs a switch less
   than about (42 − bytes so far) ticks before the line end, typically in the last ~20–40
   ticks of an active line. It includes XRoar's extra fetch inside `do_hs_fall` at
   beam 912 with the mode set at 911.
   b) If an earlier 32→16 switch on the same line let rendering overtake fetching, XRoar
   renders a burst byte in the tick it fetches it. The RTL renders the stale `vram[]`
   entry instead.
   c) Burst bytes read RAM 1..20 ticks later than XRoar (only visible if the CPU writes
   that byte in between).
   The unit test excludes a)/b) from its stimulus and fails if b) is ever reached. A fully
   exact fix needs a multi-byte fetch per tick (SAM `vdg_bytes(n)` plus n RAM reads). I don't
   think it's worth it. *Proposed:* accept and document.
3. **Pixel stream timing / frame definition.** `pixel` replays the line XRoar hands to
   `render_line()` at HS fall T, as index i at tick T+2+i (registered). That is one line plus
   2 ticks behind the beam. This is needed because border lines are memset with the border
   colour at the *end* of the line. `frame_start` = the first line handed over after an FS
   rise (XRoar `vo_vsync`). The line handed over *at* the FS-rise HS fall (scanline 261)
   belongs to the previous frame, so §7 "lines from FS rise" should be read that way. A note
   on xroar-ref #3: indices 878..911 are not always 0. XRoar writes them when rendering
   overruns the right border (32→16 switch mid-line), and they then stay stale in later
   lines. The RTL reproduces this.
4. **Ports/parameters added to §6.2:** outputs `burst` (render_line burst argument, per emitted
   line) and `pix_blank` (the "blank flag" of §7: index <134 or ≥878, or a padding line). Parameters `T1` (MC6847T1, adds a 1.5 KiB font ROM), `PAL_STOP0/1`, `PAL_DELAY0/1`.
   `in_padding` is real-time (VDG paused), not aligned to the delayed pixel stream.
5. **Not modelled:** A/nLPR (no effect on a Dragon: `vdg_fetch_handler` ignores A),
   `inverted_text` (UI option, tied 0; a port is trivial if the OSD wants it), and
   frameskip. A Dragon 200-E style chargen would need the `row` counter exported.
6. **Reset (cf. xroar-ref #6):** `reset` clears the VDG and the vdg_pal line counter, and
   hs_n=fs_n=1, matching cold boot. After reset, XRoar's machine-creation HS rise at tick 64
   is not a pin edge here (hs_n is already 1). That only matters for the PIA's post-reset
   cx1 latch (PIA #5).

## 2026-10-26 — Integration (dragon_core.v, M1/M2)

Status: `sim/system` `make cmp` gives a bus trace identical to `sim/golden/d32_boot` (1 261 239/1 261 239
cycles) and identical frame dumps (70/70 frames; the 2 differing bytes are both XRoar HAZARD bytes, which are
masked). `make m2` (`66:PRINT 1+1\n`, 150 frames) is identical to XRoar too (2 683 959 cycles, 150 frames).
`make cputest` (tools/cputest/gen.py) gives identical traces on 4 seeds x 3 ROMs.

1. **Interrupt rule implemented in mc6809i.v (answers PIA #3, SAM #1, xroar-ref #1).** nIRQ/nFIRQ come
   combinationally from the PIAs and are sampled straight into `*Sample2` at `e_fall` (the q_fall stage
   was removed), so `*Latched` during cycle K = the level at the end of K-2. Glue-side registering alone could
   not work: the core's pipeline is one stage too deep. Proof: with Greg's original q_fall pipeline the boot
   diverges at line 1 186 858 (IRQ taken one instruction late); with the change, all 9 golden IRQ vector
   fetches match, and so do ~1 500 HS IRQs per test ROM in `make cputest` (IRQs at every point of every
   instruction). NMI: first stage moved to e_fall (same rule as IRQ, edge latch kept). HALT: latched at
   e_fall, and halted cycles are NVMA `$FFFF`, re-checked each cycle. **NMI and HALT are not verified**
   because nothing drives them in XRoar's Dragon 32 without a cartridge. Re-check both when the DragonDOS
   cartridge arrives (M4, HALT/NMI from the WD2797). Known residual: after a HALT, XRoar decides interrupts on
   its stale `irq_active`; the core uses the current latch.
   `q_fall` is now used only by DMABREQ, which the Dragon ties off. Proposed: drop q_fall from §3/§4.
2. **CPU bus-cycle differences, Greg Miller vs XRoar (all fixed in mc6809i.v, marked D32Next; list in its
   header).** Where these were measured from the boot, M2 or cputest: reset dead cycle after the vector; n16,R
   / [n16] / D,R / BSR / LBSR dummy addresses; TSTA/TSTB = 3 cycles; SWIx / CWAI NVMA counts; PSHx #0; DAA V;
   SEX N/Z; TFR/EXG CC/DP widening and overlap order; no IRQ check before a SWIx handler's first instruction.
   Upstream bug: **SWI3 used the SWI vector**. *Hardware question:* several of these differ from Greg's
   logic-analyser-derived behaviour (BSR target peek, n16,R PC peek, TSTA 2 cycles, DAA V). Per §1 XRoar
   wins, but a real-6809 capture would settle it.
3. **Undocumented opcodes not aligned.** XRoar models them per hoglet67 (e.g. $02 = NGC: NEG or COM
   by carry, $14/$15 HCF, $87/$8F immediate stores, $3E reset). Greg's "GHOST" mapping differs: a stray $02
   gave COM where XRoar gave NEG. cputest skips them. Proposed: a follow-up extends gen.py with the
   undocumented set and aligns the core. It matters only for software that relies on them.
4. **PIA wiring details (dragon_core.v).**
   a) Cassette input: XRoar's tape module calls `update_audio(0.5)` at connect, which pulls PIA1 PA0 low
   (`in_sink` bit0 = 0) with no tape. Golden `1568 ff20 R 00` confirms it. Port `cas_in` = level >= 0.5.
   b) PB1 single-bit-sound feedback: full sound.c rule incl. float thresholds (DAC >= 17/28/3 x4 by SBS
   state, tape always high, cart/AY low) and the hold state. Before the first `sound_update` (first FS rise
   or sound-state change) the pin is unconnected, so it reads 0. After that it is pulled high. Golden PB reads
   `00` at 1680 and `02` from 17.96M confirm this.
   c) Joystick: XRoar without a joystick returns 32767; `joy_axis` input, 16-bit XRoar scale.
   d) PIA0 CB1 (FS) is presented only after FS has been low once (PIA latch 0 at power-on, first FS fall
   is not an edge). PIA0 CA1 (HS) latch rises at tick 1 instead of XRoar's tick 64 (unobservable).
   e) No glue-convention mismatches found in SAM/VDG/PIA: **no changes to sam6883.v, vdg6847.v or
   pia6821.v.**
5. **Reset/tick phasing.** The first ce clk after `reset` is tick 0 (VDG at scanline 0). The SAM is held
   for that clk so that its first cycle ends at tick 16. The CPU gets extra e_fall strobes during reset and
   at tick 0 so that it starts in its RESET state with /RESET latched high. Reset must last >= 2 clks. Only
   cold boot is defined (as xroar-ref #6).
6. **Bus transfer** follows dragon_cpu_cycle: S3/S6 (no cartridge) and S7 reads leave the data bus
   unchanged (not $FF). An absent RAS1 bank reads $FF. S1/S2 *writes* put the ROM byte on the bus
   (`unexpanded_dragon32`), and that byte is what a TY=1 RAM write stores. A, R/W and the write data are
   captured at cycle start so that there is no combinational CPU -> SAM/PIA -> CPU D path.
7. **tracediff frame mask**: frames.bin byte i = tick (first FS rise) + i. A HAZARD fetch at logical tick lt
   masks [lt+54, lt+94) on its line. SAM R1=1 intervals mask whole lines (none in the boot).
8. **Sim speed**: about 1.1 Mticks/s (0.08x real time). 70 frames take 18 s, Verilator -O3, 1 thread.
   gprof: about 40% is Verilator's input-combinational settle, which runs on every eval. Not optimised further.
9. Spec §6.4 port list: proposed = dragon_core.v header (ROM load port, keys[56], joy_axis/joy_fire, cas_in,
   VDG stream, audio state, cyc_* bus observation, irq/firq, sam_cr, vmode).

## 2026-10-26 — CPU fidelity (mc6809i.v: undocumented behaviour, NMI, HALT)

Status: `make cputest` now covers everything XRoar 1.12.1's `mc6809.c` models (list in `tools/cputest/gen.py`
and the `mc6809i.v` header) and is identical to XRoar: 8 coverage ROMs x {HS IRQ only, plus a random scripted
IRQ/FIRQ/NMI/HALT schedule}, 9 HCF ROMs, 27 NMI-arming ROMs x 2 schedules (+1 with HALT over the reset vector),
2 SYNC ROMs with a HALT pulse swept around each wake-up. A mutation check (22 deliberate core bugs, one per
new behaviour) found that all 22 are detected.
This closes Integration #3, and the "NMI and HALT are not verified" and "known residual after a HALT" parts of
Integration #1. `make cmp` and `make m2` are unchanged.

1. **Stimulus hook (test only).** XRoar: new patch `tools/xroar-ref/0003-xref-scripted-cpu-lines.patch`
   (`XREF_IRQ/FIRQ/NMI/HALT` tick-interval scripts, level taken at each cycle end; NMI/HALT driven on change, as a
   cartridge does). RTL: `dragon_core.v` has a 4-bit `tst_lines` register that `tb.cpp` writes through Verilator's
   public access. It is not a port, so the `rtl/board/` instantiation is unaffected; nothing drives it in RTL, so it
   is constant 0 in synthesis. *Proposed:* keep it that way. If ports are preferred, the board top must tie them to 0.
2. **XRoar facts the spec may want (§3/§4):**
   a) Prefix chains: the **first** prefix wins (`$10 $11 op` = page 2, `$11 $10 op` = page 3; XRoar cases
   0x0211/0x0310). Greg's core already did this.
   b) NMI is armed only by the S-writing instructions XRoar lists (LDS, TFR/EXG to S, LEAS, PSHS, PULS, PULU S, RTI,
   S auto-inc/dec in an indexed mode). Interrupt/SWI stacking, JSR/BSR/RTS and PSHU S do not arm it. Greg armed on
   "S changed". An NMI edge before arming stays pending and is taken once armed, unless the line is released
   first. XRoar's dispatch clears an NMI edge seen during the stacking.
   c) No interrupt is taken before the first instruction after any vector fetch, including IRQ/FIRQ/NMI/RESET and
   not only SWIx. After a HALT, and after SYNC, the next decision uses the interrupt state from before the
   halt/wait. SYNC resumes without a HALT check, and CWAI wait cycles dispatch only with HALT released.
   d) HALT asserted at reset does not delay the reset vector: `mc6809_reset` clears `cpu->halt`, and the CPU halts
   after the vector fetch. Reset keeps A, B, X, Y, U, S and the other CC bits; they power up as 0. The S=$FFFD
   reset value is gone. Warm reset is implemented but untested, because the testbench does cold boot only.
3. **Not matched, or not observable** (nothing on the traced bus differs):
   BA/BS/AVMA/BUSY/LIC are left as Greg's (XRoar has no such outputs). DMABREQ is left as Greg's: XRoar's MC6809 has
   no DMA input, and the Dragon ties it off. XRoar's own TODOs (`$8F/$CF` flags when unprefixed, the address used
   by 1RRI1010 [dfffffff], whether `$18` advances PC) follow XRoar's code as written. An NMI/HALT/IRQ pulse
   that does not span a cycle end is invisible on both sides by construction.
4. *Hardware question* (as Integration #2): the undocumented set is XRoar's model of the hoglet67/dfffffff
   findings. A real-6809 capture would settle `$18`, `$3E`/`$103E`/`$113E`, `$8F/$CF` and the 1RRI1010/1RRI1110 timings.

## 2026-10-26 — Board (M3: rtl/board/, sim/board/; details in docs/BOARD.md)

Status: `sim/board` passes. The board logic plus `dragon_core` boots, and the core's stream with `ce` = every other
clk matches the XRoar golden (70 frames). Every 576p output frame equals the input frame it shows. Keyboard,
joysticks, buttons, the loader and the mixer are checked, and typing over PS/2 gives `PRINT 1+1` → 2. Not yet run
through Vivado.

1. **Core interface proposals (no core edits made).**
   a) *Cartridge ROM load port* for M4: `cart_we, cart_addr[13:0], cart_din[7:0]` plus `cart_present`, mapped as
      XRoar's ROM pack (S=3 reads, CART → PIA1 CB1 autostart). `ks3_board` already copies the cartridge page into
      ports of these names when config says it was selected. They are left unconnected for now.
   b) *Warm reset.* The reset contract covers cold boot only. The board's Dragon reset (RESET button, F4) uses
      the same full reset, which keeps RAM and the ROM BRAM, so BASIC's warm-start check still sees its flag. A
      real Dragon reset doesn't restart the VDG at scanline 0. *Proposed:* define a `soft_reset` input with XRoar
      `machine_reset(soft)` semantics when M4 needs it.
   c) *Cassette:* `cas_in` is tied to 1 (XRoar, no tape). The KS3 EAR input (`ear_port_i`) and MIC output are
      ready for M4. The DAC→MIC path needs the PA7..2 value, which `dac` already provides.
2. **ce at half rate:** `dragon_core` runs from a 28.4375 MHz clk with `ce` = every other clk on the board. It
   was only ever simulated with ce = 1 before. The boot is now verified identical with ce toggling. No glue
   assumptions broke.
3. **Disk image pages (Architect asked for a proposal):** inside 0..31 no contiguous run avoids 16/18/21 and holds
   a 180 KiB DragonDOS image (8–15 = 128 KiB, 22–31 = 160 KiB). The changelog (3.01.06) also says only even
   multiples of 256 KiB survive a core reboot, which makes pages 16–31 the at-risk block. *Proposed:* disks at
   pages **32–47** (256 KiB, even block, nextreg 0x04 is 7 bits on current cores; `cores.c` only refuses
   16/18/21). ROM 0, config 3, cartridge 4 stay in the safe block 0–15. `tools/next/core.cfg` uses this.
   Unverified: whether the firmware that runs on KS3 accepts pages > 31.
4. **576p with 624 lines** (deliberate: frame period = Dragon's, no frame buffer, no drops). Pixel clock is
   26.94 MHz (−0.22 %). Some strict HDMI sinks may reject a 624-line VIC 17; to be checked on hardware. The
   fallback would be a 625-line output, which needs a frame-rate converter (frame buffer in SRAM).
5. **Licence note:** the official HDMI files (`hdmi.vhd`, `encoder.vhd`, `hdmidelay.vhd`, `hdmidataencoder.v`,
   (c) Alexey Spirkov) carry a "non-commercial use" notice rather than GPLv3, as they do in the Next
   distribution. **Resolved in M4a:** replaced by our own `rtl/board/hdmi_tx.v` and removed (see below).
6. **Palette:** the board uses XRoar 1.12.1's actual default (palette "ideal", brightness/contrast 52). It is
   noticeably darker than the approximate table in `tools/xroar-ref/frame2ppm.py`, and BRIGHT ORANGE comes out
   equal to YELLOW. That is what XRoar's code produces, but it is worth a look on a real screen.

## 2026-10-26 — M4a (cartridge, warm reset, own HDMI encoder)

### Cartridge port (dragon_core.v, ks3_board.v)
Status: `sim/system make cart` gives identical bus traces and frame dumps to XRoar for two cartridges built by
`tools/cart/mkcart.py`: an autostart one (200 frames, 3 573 159 cycles: BASIC's CART FIRQ handler jumps to $C000; the
cart then takes 7 more CART FIRQs through its own RAM vector, reads the keyboard, does an S=3 write and an S=6 read)
and a plain one started with `EXEC 49152` (150 frames). Board: loader copies page 15 into the core (`make scan`).

1. **Ports** (board agent's proposal, plus one): `cart_we, cart_addr[13:0], cart_din[7:0]`, `cart_present`,
   `cart_autorun`. Semantics = XRoar cart type `rom`: S=3 read = ROM[A13..0]; S=3 write puts the ROM byte on the bus
   (unexpanded D32, as BASIC ROM writes); P2/S=6 is not decoded by a ROM cart (bus unchanged); EXTMEM never set.
2. **CART line.** XRoar does not tie CART to Q: `cart_rom_attach` queues an event that toggles CART every
   `EVENT_MS(100)` = 1 431 818 ticks, starting with level 0 (`do_firq`'s `static level`). Measured: CART events at
   k·1 431 818 from tick 0, so rising edges at 2 863 636 + 2 863 636·k. The RTL counts ticks from the cold reset;
   warm reset leaves it running (XRoar's soft reset doesn't touch the event either). Dragon BASIC's boot spends
   ~2 delay loops in its FIRQ handler (17.9M..34.7M ticks) before jumping to $C000 at frame ~122.
3. **8 KiB cartridges.** XRoar's rombank rounds the slot to a power of two and mirrors (8 KiB image → $E000 = $C000).
   The firmware loads only the file's length into page 15, so the board can't mirror: 8 KiB images must be doubled
   on the SD card (docs/BOARD.md). `tb.cpp --cart` mirrors as XRoar.
4. **Autorun on the board** is a parameter (`CART_AUTORUN = 1`, XRoar's default for ROM carts). A non-autostart
   cartridge still works with EXEC. A per-cartridge choice would need firmware support (a second userfile or a
   key); not done.
5. **ROMs in roms/**: `d32.rom` = Dragon 32 BASIC (CRC32 e3879310) = `dragon_ext.bin` + `dragon_bas.bin`;
   `dragon_*64.bin` = Dragon 64 halves; **`dratrs.bin` is not DragonDOS 1.0**: its strings say "SUPERDOS E7T"
   (CRC32 10fb1a72, unknown to XRoar's ROM list, which has SuperDOS E4-E6). XRoar would not recognise it as a DOS
   cartridge by CRC. For M4 DragonDOS work a ROM XRoar knows (DragonDOS 1.0 b44536f6, or SuperDOS E6) is preferable.
6. **sim/board fix:** the 15 kHz VGA check counted rows from the moment 15 kHz mode was seen, not from vsync; with
   the longer (cartridge) load it started mid-frame and was 7 rows out. It now restarts the row count at vsync.

### Warm reset (dragon_core.v `reset_warm`, ks3_board.v)
Status: `sim/system make warm`: boot, `POKE30000,77`, warm reset at tick 43 100 032 (BASIC idle at OK), then
`?PEEK(30000)` prints 77. Bus trace (4 462 359 cycles) and 250 frames identical to XRoar with patch 0004's
`XREF_SOFT_RESET` and `XREF_SOFT_RESET_VDG=0`. Against stock XRoar the trace is identical through the whole BASIC
warm-start path up to tick 43 460 512 (2 716 282 cycles, 360k ticks after the reset), where the first FS IRQ lands at a
different time because stock XRoar restarts its VDG.

1. **What XRoar's soft reset does** (`dragon_reset(m, RESET_SOFT)`, called between run slices, i.e. after a complete
   CPU step: an instruction, or an interrupt entry's stacking): `mc6821_reset` x2, cart reset (nothing for a ROM cart;
   the CART toggle event keeps running), `mc6883_reset` (CR=0, FS-rise preset, rate state), `mc6809_reset`
   (state reset, interrupt latches cleared, registers kept), **`mc6847_reset`** (scanline 0 and HS fall re-phased to the
   reset tick, HS rise not re-phased, FS level and the vdg_pal line counter kept), tape/printer reset. RAM is kept.
2. **VDG not reset (deviation from stock XRoar, needs the Architect's OK).** The MC6847 has no reset pin, so
   `mc6847_reset` on a soft reset is a model artefact; and vdg6847.v's `reset` is a full power-on reset (it also clears
   the PAL padding line counter, forces FS/HS high and restarts the pixel stream), which matches neither. Exact stock
   behaviour would need a soft-reset mode in vdg6847.v (pos/scan to 0 at the reset tick, keep HS-rise phase, FS level,
   pal_line). With the VDG left running, the RTL equals XRoar-without-mc6847_reset exactly. *Proposed:* accept (it is
   also what a real Dragon does), or have the VDG owner add the soft-reset mode.
3. **SAM reset kept as XRoar** although it is not clear the real SN74LS783 has a reset input (hardware question).
4. **CPU:** no mc6809i.v change. `nRESET` low at the e_fall ending the last cycle (that cycle still completes), one
   extra e_fall in the next clk with `nRESET` high (as the cold path), and with ce = 1 the SAM's next cycle start is
   forced to the $FFFF dead-cycle read in that clk. The board (ce = every other clk) gets the extra e_fall in the idle
   clk.
5. **PIA timing detail:** reset in the cycle-end clk, except a PIA that was read by that cycle is reset one tick later,
   because pia6821.v gives reset priority over the access while XRoar does the read (flag clear) first. Residual: an
   event of that PIA due exactly one tick after the reset (e.g. an IRQ delay ending then) is ordered the other way.
6. **Lint:** the warm path adds a false combinational loop of the documented e_fall kind (through pia6821_side's single
   always block); waived in rtl/lint.vlt.
7. The reset point on hardware is any cycle end; XRoar's is a step boundary. The testbench drives `reset_warm` at the
   cycle end XRoar logs (`RESET soft` event), so the two are compared at the same point.

### Timing: keyboard matrix (task 0 from the first Vivado run, WNS −160.9 ns on c1_sys)
1. **Fixed:** the ghosting closure (`keyboard_read_matrix`) was one combinational cone PIA0 → keys → PIA0 dout →
   CPU D (yosys proxy: 320 LUT levels; Vivado 190-295). It is now computed in registers: XRoar's two loops compute
   the least fixed point of the two ghosting rules (argument in dragon_core.v), which parallel half-steps reach in
   any order; four half-steps per clk, at most 14 hops in the 7+8 row/column graph, so the result is final 5 clks
   after any input change. A PIA0 read comes >= 8 clks after the PIA write that changes the inputs (>= 16 on the
   board). Keys changing within 5 clks of a read are seen late (asynchronous on hardware anyway; no test hits it).
   Evidence: `make cmp`, `m2`, `cputest`, `cart`, `warm` identical; new **`make ghost`** (xroar-ref 0004
   `XREF_KEYDOWN` / tb `--keydown`: rectangles, SHIFT combinations, SHIFT held while typing, and a 14-key chain that
   joins every row and column, the longest propagation, reads of $80) identical over 3 217 479 cycles, 180 frames.
2. **Depth proxy:** `sim/board make depth` (tools/board/logic_depth.py on a yosys synth_xilinx netlist of
   dragon_core; LUT = 1, CARRY4 0.25, MUXF 0.2). Now: CPU → CPU 20.5, PIA → CPU 20.8, CPU → PIA 22.4, VDG 22.5.
3. **Open (needs the SAM owner / Architect): the SAM register-write cone.** `sam.cr` (CPU address at cycle start)
   → `update_from_register` glitch sequence → `sam.n_b15` is ~65 LUTs + 15 CARRY4 (78.8 weighted from cpu.CpuState,
   of which 10 are CPU → address → cr); into `vin` 45, into `vrow/vcol` and RAM port B address 42.7. All inside
   sam6883.v, which M4a may not change. On the board these are 2-clk paths (CPU state changes at an e_fall ce edge,
   the SAM captures at the next ce edge, 70 ns), so either a multicycle constraint (CPU → SAM/RAM-B, setup 2 /
   hold 1; the warm-reset extra e_fall in a non-ce clk would then need the SAM's address input held at $FFFF through
   the following cycle start, a one-line glue change) or pipelining the glitch model inside sam6883.v. Not done here.

### Own HDMI/TMDS encoder (rtl/board/hdmi_tx.v, ks3_top.v)
Status: `sim/hdmi make` PASS (3 frames: 1 244 160 pixels, every blanking clk's syncs, 1 875 data islands, all BCH
and checksums, 2 884 audio samples equal to the input, N/CTS). `sim/board make synth` passes; Vivado not run yet.
The official HDMI files (`hdmi.vhd`, `encoder.vhd`, `hdmidelay.vhd`, `hdmidataencoder.v`, `hdmi_out_xilinx_a7.vhd`)
are removed; board-level interface (`hd_*` streams of ks3_board) and the 624-line 720x576 timing are unchanged.

1. **Written from the specs, not checked against a real sink.** Points taken from memory of HDMI 1.3/1.4 that a
   hardware test should confirm: channel 0 bit 3 = 0 on the first clk of *each packet* (widely used open encoders
   do this; some readings say "of each data island"); BCH bit order (data in transmission order, parity sent low bit
   first, generator x^8+x^7+x^6+1 with the first transmitted bit as the highest degree); the TERC4 table; IEC 60958
   channel status bit 25 = 48 kHz. The sim/hdmi sink model checks the encoder against the same reading, so it proves
   consistency and framing, not spec conformance.
2. **Audio sample rate** follows N/CTS exactly (fs = 47 999.625 Hz, -8 ppm), as the official encoder did; an exact
   48 kHz would need CTS to alternate 26940/26941. Sinks lock to N/CTS, so this is the safer choice.
3. **Bandwidth:** one island per line (also in vertical blanking): 31.2k audio packets/s for 48k samples/s
   (up to 4 per packet, queue of 4, never overflowed in sim) and 31.2k slots/s for ACR (1 kHz) and InfoFrames.
4. **`dac.vhd` (official, still used)** has no licence or copyright notice at all (XAPP154-style sigma-delta DAC).
   The other remaining official files (`membrane.vhd`, `md6_joystick_connector_x2.vhd`, `flashboot_256.vhd`) are GPLv3.

## 2026-10-26 — M4b-prep (multicycle timing, VDG soft reset)

### Multicycle constraint (rtl/board/ks3_timing.xdc, docs/BOARD.md "Timing")
1. **Audit.** Every always block in mc6809i.v, sam6883.v, pia6821.v, vdg6847.v and dragon_core.v was checked.
   - **ce-only:** CPU (two blocks, `e_fall`/`q_fall`; the e_fall input is `e_fall | reset | ce & (~started | warm_d)`);
     SAM (all registers are in `else if (ce)`; its reset input is `reset | ~started | warm`, where warm is
     ce-qualified); PIA sides (`if (ce)`; reset only acts with ce); VDG real-time, render and output state
     (`else if (ce)`), `fidx`/`fattr` (on `vdg_fetch`, which includes ce), `lbuf`/`tail`/`lb_rd`; glue `started`,
     `a_cyc`..`ras0_cyc` (cycle_start), `dbus` (e_fall), `warm_d`, `pia_late`, `fs_seen_low`, CART timer, sound
     state.
   - **not ce-only (excluded):** the keyboard matrix (`kin`, `r_low`, `c_low`, `row_lo`, `col_lo`, `col_src`, one
     step per clk); `warm_req` (follows reset_warm); the RAM/ROM read registers `ram_q`, `vdata`, `rom_q`, `cart_q`
     (read every clk); the VDG fetch capture `vdg/fv`, `vdg/vram` (written in the clk after `vdg_fetch`); and the PIA
     `data/control_postwrite` strobes (`<= ce & x` every clk, unused).
   - **Glue change:** the warm reset's extra CPU e_fall was in the clk after the reset (no ce on the board). `warm_d`
     is now held to the next ce clk, and the CPU strobe is `ce & warm_d`. That clk is the SAM's next cycle start,
     with the address forced to $FFFF. sim/system (ce = 1) is unchanged.
2. **Simulation check** (sim/board, every run): 248 flop/small-memory variables (yosys) of which 227 are in the
   multicycle set. None of the 227 changed on an edge without ce in any test (video 70 frames, scan, nocfg, keys,
   buttons, sound; 132M clk_sys edges in `sound`). All the excluded ones were seen changing on such edges except
   `vdata` and `col_lo`. These two are excluded on RTL grounds: they load every clk. `make ce-mutant` (old
   warm-reset strobe) fails the check (`cpu.CpuState`, `cpu.rnRESET`).
3. **yosys/ABC note:** `make depth` aborted in ABC (`&if` assertion) with the strobe written as
   `(ce & ~started) | (ce & warm_d)`. The equivalent `ce & (~started | warm_d)` maps fine. The ABC warning that was
   already there (`giaTim.c` assertion, non-fatal) is unchanged. Depth: CPU -> sam.b15 79.75 (78.75 before the
   VDG soft reset), -> sam.vin 45, -> RAM port B address 44.
4. **Vivado to confirm:** the filter `REF_NAME =~ FD* && NAME !~ ...` selects the intended cells (the
   `report_timing` names were checked against run 2: `board/core/cpu/Inst1_reg[1]`, `board/core/sam/b15_reg[8]`).
   `report_exceptions -ignored` / `report_timing -from board/core/cpu/Inst1_reg[1]` should show the multicycle
   applied. The CPU -> RAM BRAM address paths stay single-cycle (7 ns slack in run 2).

### VDG soft reset (vdg6847.v `soft_reset`, D32Next addition; dragon_core: `.soft_reset(warm)`)
1. **XRoar order** (`dragon_reset(m, RESET_SOFT)`, called after a complete CPU step, so `event_current_tick` = R =
   the end of the last cycle, all events <= R done). The calls are mc6821_reset PIA0, then PIA1 (its PB postwrite
   hook calls `mc6847_set_mode(0)`, rendering up to R first), cart reset, mc6883_reset (CR = 0, counter preset as at
   an FS rise), mc6809_reset, then **mc6847_reset**: memset pixel_data, beam 134, scanline 0, row 0,
   scanline_start = R, HS fall queued at R+912, set_mode(0), vram_index/bit 0, borders, vram_remaining. HS rise,
   FS level, `vram_nbytes` and the vdg_pal line count are not touched.
2. **RTL:** in the clk of R it re-phases the line (pos(R) = 0), sets scanline 0 and drops outstanding fetch
   strobes (the SAM is reset at R too). A pending HS rise keeps its absolute time (`hr`). In the render clk of
   g = R it forces set_mode(0) and the rest of mc6847_reset. The memset becomes `bcol` = GREEN, plus a `tail0` flag
   for pixel_data[878..911]; the first line handed over after a reset is always a border or blank line, so
   `lbuf` needs no clearing.
3. **Reset during PAL padding** (XRoar's VDG is paused). With one padding line left, the unpause re-phases as
   usual. With more, XRoar's queued VDG HS fall at R+912 still runs inside padding: it hands over a VDG line,
   makes an HS fall and scanline 1, and re-phases the padding. The RTL does the same (`vq`). **Deviation:** if
   that fall lands on a padding HS fall (reset exactly at a padding fall tick with >= 2 lines left), XRoar hands
   over two lines in one tick and the RTL only the blank one.
4. **Side effects:** `pal_line` now saturates at 511. With repeated resets FS can stay away for more than 512
   lines, and XRoar's unsigned counter never wraps back onto the stop values. A line cut short by the re-phase
   (in the warm reset, the line in progress at R) is longer than 912 ticks in the RTL stream; the output simply
   continues until the next hand-over. A line cut short inside padding is shorter.
5. **Evidence:** sim/vdg `make test` has 4 new runs with soft resets (random, HS low / edge positions, in padding
   with 1 or more lines left, bursts every 16 ticks), 1 330 resets in all, compared tick by tick (now also
   scanline, line position, pal_count, pal_line) and line by line with XRoar's mc6847.c/vdg_pal.c
   (`golden_soft_reset`). Three hand mutants (HS-rise phase, padding VDG fall, tail memset) each fail it. sim/system
   `make warm` is identical to **stock** XRoar (XREF_SOFT_RESET_VDG=1): 4 470 727 cycles, 250 frames.
6. sim/vdg Makefile: the tb binaries are now relinked when golden.a changes (Verilator did not track it).

## 2026-10-26 — Board: media port, variants, diagnostics, tape I/O (rtl/board/, sim/board/, tools/)

Status: sim/board passes against the core at e791f84 (`make CORE_REV=HEAD`; details and numbers in docs/BOARD.md
"Verification"). Nothing outside rtl/board/, sim/board/, tools/{board,next,vivado}/ and docs/{BOARD,TESTPLAN}.md was
edited.

1. **Media port (for the DOS and tape agents).** `ks3_board` serves `dsk_*` from SRAM pages 0-11 (byte access through
   the arbiter, media first): `dsk_ack` 4..9 clks after `dsk_req` in sim (max 9 with the frame buffer busy), never
   > 63. `dsk_present` = config +17 and not +18, `tape_present` = config +18, `dsk_size` = 0. Connected when
   `dragon_core.v` has the ports: build.tcl and sim/board's Makefile grep the file and define `D32_CORE_MEDIA`
   (`dsk_*`, `cart_dos`) / `D32_CORE_TAPE` (`tape_present`), so **the CAS agent only needs to add the
   `tape_present` input** (name as above) and multiplex its requests onto `dsk_*`. Without the ports the testbench
   drives the port (`tb_dsk_*`, Verilator only).
2. **DragonDOS loading.** core.cfg now has `resource=ddos10.rom,13`; with `DOS_LOAD` (Vivado default when the core
   has the DOS ports; sim: `-GDOS_LOAD=1`) the loader copies page 13 twice (8 KiB mirrored) into the cartridge port
   and sets `cart_present`, `cart_dos`, no autorun, unless a cartridge was chosen (cartridge wins). *Question for the
   Architect:* should DOS be on by default in the Friday build? It is now (a real D32 + DOS cartridge; BASIC works,
   boot shows DragonDOS).
3. **ce check vs wd2797.** wd2797's disk-port sequencer runs every clk, so its flops are in `ce_excl`
   (rtl/board/ks3_timing.xdc): `fdc/{dsk_req, dsk_we, dsk_addr, dsk_wdata, q_st, h, h_i, h_pres, h_rem, f_q, f_done,
   g_*}`. The ce-only check then passes. Any further every-clk flop in the core (e.g. the CAS player's port side)
   must be added there too. tools/board/ce_flops.py now also handles a memory yosys converts to flops (`h[]`).
4. **sim/board vs other agents' WIP.** `make CORE_REV=<rev>` builds against the machine RTL of a commit (copied to
   build/core/) instead of the working tree; the gates for the board commits were run with `CORE_REV=HEAD`.
5. **Bug fixed in tools/vivado/build.tcl (701965a):** `get_cells board/core/cpu/Inst1_reg[1]` without braces makes
   Tcl run `[1]` as a command, so the script stops with "invalid command name 1" *before write_bitstream* (after
   the timing reports, which may be why the run looked complete). Now braced; dry-run under tclsh with stubbed
   Vivado commands reaches write_bitstream for all four variants. Please check that run 3 actually produced
   `ks3_top.bit`.
6. **Images > 192 KiB.** The firmware loads a userfile's whole length from page 0, so a larger tape/disk runs into
   pages 12+ (ROM, DOS, config, cartridge) or is overwritten by them, depending on the firmware's load order. The
   board can't see file sizes. The diagnostics screen shows `MAX 192K` beside the flags, and a wrong ROM CRC or
   `CONFIG 0` after choosing a big image reveals an overrun. Truncation itself is not detectable on the board.
7. **HDMI fallback design** (VIDEO_FB): SRAM triple buffer at pages 48-71, dot-resolution storage (justified by the
   VDG rendering in tick pairs: true for every pixel of the golden boot and for XRoar's beam_pos steps), 49 % of the
   SRAM time. Line-locked alternatives rejected (BOARD.md "HDMI fallback").
8. **Yosys estimate** (whole design, incl. wd2797): see BOARD.md; wd2797 alone is ~2 650 LUTs, 2 DSP48, 300 CARRY4
   (the tick arithmetic), the largest single block after the CPU. Fits, but worth a look if timing gets tight.
9. **Merging the tape branch (worktree-agent-a7461640f31763c4f) with the board work.** Its edits to board files are
   already covered on master: take master's `rtl/board/ks3_board.v` (connects `tape_present` under `D32_CORE_TAPE`,
   `dsk_*` under `D32_CORE_MEDIA`, `cart_dos`/`dsk_present` under `D32_CORE_DOS`, all auto-defined from
   dragon_core.v), `rtl/board/ks3_timing.xdc` (already has `tape/{rbyte,rvalid,rbusy,rdrop}`; ce_flops.py skips
   patterns for an instance the core doesn't have yet), and master's `sim/board/{Makefile,depth.ys,synth.ys}` (they
   read every `rtl/*.v`, so cas_player.v is included). The merged dragon_core must multiplex wd2797 and cas_player
   onto one `dsk_*` and keep both `dsk_present` and `tape_present` inputs. `make cas` (sim/board) is the board-level
   CAS end-to-end test (TEST.CAS from tools/next/mkcas.py, checked in XRoar). Two `mkcas.py` now exist
   (tools/tape/ and tools/next/); the board one only makes the packaged test tape.

## 2026-10-27 — DragonDOS (rtl/wd2797.v, dragon_core cart_dos/dsk_*)

Status: `sim/system make dos` identical to XRoar 1.12.1's DragonDOS cartridge for DragonDOS 1.0 (b44536f6) and
1.2a (d4041f0a): boot without disk (200 frames) and DIR, LOAD"HELLO", RUN, SAVE"NEW", DIR on a mkdisk.py disk
(900 frames, 16 021 959 cycles): bus trace, frames and the disk image after the run (XRoar's write-back vs the
RTL's disk memory). Disk-port acks after random 1..63 clks. Progress note: docs/progress/dos.md.

1. **Spec correction: DragonDOS does not use HALT.** XRoar's dragondos.c wires DRQ to the cartridge FIRQ line (CART,
   PIA1 CB1) and INTRQ to NMI (gated by latch bit 5, set only on an INTRQ rising call, cleared on every falling call);
   the ROM waits for DRQ with SYNC (FIRQ masked). HALT is RS-DOS (CoCo). No autorun: XRoar gives a "dragondos" cart
   autorun 0, and the CART line is the DRQ alone.
2. **Board inputs needed:** `cart_dos` = 1 with the DOS ROM in the cart port, `cart_autorun` = 0; `dsk_present`;
   `dsk_size` (with 0 a raw image is taken as 40 cylinders x 1 side and bytes past the real image are read from
   whatever SRAM holds; VDK headers are still read). ks3_board currently ties dsk_size to 0.
3. **Formats:** VDK (header length, cylinders, heads, write-protect flag) and JVC/DSK with 18 x 256-byte sectors,
   first sector 1 (headerless, or a header saying so), XRoar's headerless OS-9 check, double-sided by header.
   Anything else is treated as no disk. Images up to 192 KiB (dsk_addr 18 bits). Writes go to the image in SRAM and
   are lost at power-off (there is no write-back to the SD card).
4. **Not modelled (reported by $display in simulation, none seen in make dos):** write track (DSKINIT/FORMAT),
   transfers of other than 256 bytes (command bit 3 = 0), deleted data marks, single density, an event due within 2
   ticks of being scheduled, a CPU write to TR/SR/CR/latch or a force interrupt exactly one tick before an FDC or
   index event, an access during the (<= 4 clk) zero-time chain after an event, and XRoar re-raising NMI when INTRQ is
   set again while the line is still high (needs a CPU change: the 6809 core is edge-triggered on nNMI).
5. **xroar-ref:** run.sh `--dos ROM --disk IMAGE`; patch 0005 adds FDC/NMI/latch/index lines to the event trace only.
6. **Depth/resources:** wd2797 ~2.0k LUT, 860 FF, 197 CARRY4 (yosys estimate); deepest FDC path 23 levels (CPU state
   through e_fall). All its ce-side flops are ce-only; the disk-port sequencer is in ce_excl.

## 2026-10-26 — TAPE (rtl/cas_player.v, dragon_core media port, xroar-ref 0006)

Status: `sim/system make tape` gives bus traces, frame dumps and tape MOTOR/TAPE event lists identical to XRoar
1.12.1 (`run.sh --tape`, patch 0006) for 5 scenarios, all with the media model's random ack latency (1..63 clks):
`basic` CLOAD + RUN, then CLOAD again at end of tape (5 351 559 cycles, 300 frames, 5 552 level changes);
`mc` CLOADM + EXEC of a 3-block binary (7 307 799 cycles, 410 frames); `two` CLOAD"SECOND" from a two-file tape,
dsk_size given (6 596 439 cycles, 370 frames); `gap` gapped ASCII program, motor stopped and restarted by BASIC
between blocks (6 774 279 cycles, 380 frames); `warm` soft reset with the motor running, then CLOAD from the
remaining tape (5 715 433 cycles, 320 frames, ?IO ERROR in both). Test tapes: `tools/tape/mkcas.py`.

1. **XRoar tape options matched** (run.sh `--tape`): `-load-tape FILE -no-tape-fast -no-tape-pad-auto
   -no-tape-rewrite`. XRoar's defaults are tape-fast **on** and tape-pad-auto **on** (both ROM-call breakpoint
   traps: fast = BITIN/CBIN/sync emulated outside the CPU; pad = motor-delay/leader-sync skipped for CAS files with
   < 114 leader bytes on a Dragon), rewrite off. `-load-tape` (not `-run`/autorun): no auto-typed CLOAD and no
   CSRDON "press play" trap. The Dragon's deck starts playing (`default_paused = 0`), so only the motor controls it.
   tape-pan/hysteresis/ao-rate only affect audio-file tapes. With these the tape is pure emulation, so cycle
   exactness on hardware is possible.
2. **CAS waveform (tape_cas.c, CAS with no CUE trailer = one raw section):** bytes LSB first, each bit = two
   pulses, level 0 then level 1, each half the bit cycle. Cycle = IDIV_ROUND(813·16, 64) = 203 samples (bit 0)
   or IDIV_ROUND(435·16, 64) = 109 samples (bit 1), 64 ticks per sample: **pulses of 6 496 / 3 488 ticks**, i.e.
   1 102 / 2 052 Hz at 14.318 MHz (XRoar picks mid-window values for the ROM's detector, not 1200/2400 Hz).
   Nothing is inserted between blocks: leaders, sync, block decoration all come from the file; no silence.
   End of tape: the pulse read after the last byte returns -1: level **0.5** and the player stops (the motor
   stays "on"); every later motor-on or CRA write with the motor on re-reads -1. Level 0.5 = no tape: PA0 pulled
   low. CUE data (XRoar-written CAS with "[CUE" trailer), K7 and ASCII conversion are **not supported** (a CUE
   file would play its trailer as data); timing silence in CUE files would need a silence entry.
3. **Motor (tape.c update_motor/waggle_bit).** XRoar's motor = PIA1 CA2 at each CRA write (control_postwrite);
   `tape_reset` (cold and warm reset) clears it without a postwrite, so CA2 = 1 after a PIA reset does **not**
   start the tape. Motor on with no pulse running: the next pulse is read at the write tick T (level visible from
   T+1), it ends at T+w. A pulse end at X is an event: the level changes before a PIA read at X. Motor off (or
   reset) drops the running pulse's remainder; XRoar has already read it, so the tape position is the pulse after
   it. The input level holds while the motor is off. **Cold boot with a tape:** the ROM switches the motor on at
   tick 1024 and off at 1424, which reads the first pulse (level 0, PA0 then reads 1) and loses it, so a boot
   with a tape inserted differs from one without from the first $FF20 read after 1024. The RTL decodes the new
   CA2 from the CRA write data (`CA2 = 0` only for CRA[5:3] = 110) in the write's own e_fall clk, so a pulse
   ending at T+1 is correctly not taken. Not followed: CA2 changes by the PIA strobe modes (CRA[5:4] = 10;
   XRoar would call the motor hook from the strobe/restore events); BASIC never uses them on PIA1 CA2.
4. **Tape position:** kept across warm resets (as XRoar, which never rewinds). A **cold reset rewinds** to
   byte 0 (the board has no other way to rewind; XRoar's hard reset keeps the position, but every reference run
   starts with a fresh tape).
5. **End of image, dsk_size = 0 (firmware passes no size):** the image ends at the first byte *between blocks*
   that is not $55, $AA or $3C (the player follows the block structure: $3C, type, length, data, checksum), or at
   192 KiB. Exact for files made of leader/sync/blocks (all CSAVE-style and XRoar-written CAS files without CUE);
   a CAS file with other bytes between blocks (junk, silence bytes) ends early, and SRAM contents after the file
   that happen to start with $55/$AA/$3C extend it (only matters once BASIC reads past the last file: XRoar
   then sits at level 0.5 forever). With dsk_size given: exactly `size` bytes. The sim uses fill 0 after the file
   (`--tape-fill`); `two` runs with the size given, the others with size 0.
6. **Media port use (cas_player rd_* = dsk_*):** read only (`dsk_we` = 0, `dsk_wdata` = 0); one outstanding
   request; sequential addresses from 0, < $30000; one byte prefetched, so one request right after reset (needed
   by tick 1024) and then one per byte played (every 56 000-104 000 ticks while the motor runs). `dsk_req` is
   `ce`-qualified combinational (one clk). An ack for a request made before a cold reset is dropped. Assumes the
   latency contract (< 64 clks): the next byte is needed >= 3 488 ticks after the previous request.
7. **Merge notes (dragon_core.v, Architect).** TAPE lines: the `dsk_*`/`tape_present`/`dsk_size` port block
   (the DOS agent's version replaces it), `wire tape_level`, PIA1 `pa_in_sink({7'h7f, ~(cas_in & tape_level)})`,
   PIA1 `.ca2_out_sink()` (p1_ca2 no longer used), and the `cas_player tape (...)` instance with the
   `dsk_we`/`dsk_wdata` assigns before the VDG section. With both media: feed `cas_player.rd_ack/rd_data` from the
   mux (only one medium is present, so `tape_present` can select) and OR/mux `rd_req`/`rd_addr` into `dsk_*`.
   **Semantic change:** `cas_motor` is now XRoar's tape motor state (was the CA2 pin; differs only after a
   reset until the ROM writes CRA). Board: `ks3_board` ties the media port off (no tape on hardware until the
   media controller and a tape `userfile` page exist); `ks3_timing.xdc` ce_excl gains `tape/rbyte, rvalid, rbusy,
   rdrop` (load on dsk_ack/dsk_req in any clk); all other player state is ce-only.
8. **Not done:** .WAV / real-tape EAR input (cas_in is ANDed with the player level, so an EAR comparator can
   drive cas_in later), tape output (MIC, CSAVE to SD), XRoar's fast/pad options, CUE data.

## 2026-10-27 — Integration (tape merge, sd_dac, Friday build)

Status: tape branch (f023d25) merged into master (f29d911). Gates on the merged tree: sim/system cmp m2 cart warm ghost
cputest tape (6 scenarios) dos (5 runs); sim/vdg; sim/hdmi; sim/board video scan nocfg keys buttons sound media fb
fbfast fbslow standalone sados diag tape dac cas, ce-mutant, lint, synth, depth (dos: see progress/integration.md).
Progress note: docs/progress/integration.md.

1. **Media port arbitration (dragon_core.v).** `tape_present` selects the port statically: with it, `dsk_req/addr`
   come from cas_player and `dsk_ack` goes only to it, and wd2797 sees `dsk_present & cart_dos & !tape_present`
   (no disk) and no ack; without it the FDC has the port (`dsk_we` forced 0 for the tape). Pure combinational mux,
   no added latency, so each medium's timing is exactly that of its own tests. No change to wd2797.v or
   cas_player.v. A runtime change of `tape_present` with a request in flight is undefined (the board sets it at
   load time only).
2. **Merge fix:** cas_player's CRA write decode uses `a_cyc[1:0]` (master's `a_cyc` is 4 bits; `a_cyc == 1` missed
   the $FF25.. mirrors).
3. **Tape + DragonDOS** (the default hardware configuration: DOS cartridge loaded, tape chosen) had no test; new
   sim/system `make tape` scenario `dos`: identical to XRoar (`--dos ddos10 --tape`).
4. **sim/system tb:** keeps both media models unchanged (`--disk` DOS model, `--tape` tape model; exclusive), so
   the existing make dos/tape runs keep their exact ack timing. XRoar reference rebuilt with 0001-0006
   (`/home/claude/ref/xroar-build`; the DOS-only build is kept as `xroar-build-dos-only`).
5. **sim/board:** `media`'s disk+tape run drove tb traffic into the port while the core's CAS player prefetched
   (one requester at a time): tb artefact, tb traffic removed from that run. `depth`/`synth` wrote their json/stat
   to a hard-coded `build/` (broke with `B=`): now `$(B)/`. yosys-abc still aborts (giaTim.c assertion) in
   `depth` and `synth` with yosys 0.33, also on pre-merge 701965a; depth numbers comparable (sam.b15 79.00 vs
   79.50 before the merge).
6. **DAC:** `rtl/board/sd_dac.v` (GPLv3) replaces `next/dac.vhd`: bit-identical stream (sim/board `make dac`: C
   model of XAPP154, 24M clks; the same tb passes on GHDL's conversion of the old VHDL and fails on a mutant).
7. **Sim speed:** cmp 0.63 Mticks/s on this box; pre-DOS 701965a measures 0.73 here (the 1.1 figure isn't
   reproducible on the current machine). gprof: ~57 % of the time is Verilator's "ico" region (logic depending
   on top-level inputs such as `ce`/`keys`, re-run on every eval); wd2797 + cas_player ~9 %. Tried: FDC
   activity guard 0.65, ce & cart_dos 0.66, ce constant in the core 0.69, negedge input-latching sim wrapper
   0.71. None is worth changing verified RTL before Friday; not changed.
8. **build.tcl** has `gui(...)` settings at the top (and accepts D32_* Tcl variables) for Vivado's Run Tcl Script.

## 2026-10-27 — M5b media core (dragon_core media/register port, wd2797 drives 0-3, cas_player, pause)

Spec: docs/MEDIA.md M5b.  Interface: dragon_core.v header (`pause`, `med_*`, `mr_*` with the register map).
Progress note: docs/progress/m5b.md.

1. **Interface change.** `dsk_*`/`dsk_present`/`tape_present`/`dsk_size` are gone.  `med_*` = the SRAM port (full
   22-bit byte address, base + offset added in the core, one request in flight, any latency); `mr_*` = the register
   port (CTRL/STAT/BASE/SIZE per medium, DIRTY bitmap words).  The core arbitrates FDC and tape (FDC first; each
   has at most one request outstanding, so the other waits at most one access).  ks3_board ties the register port
   to today's behaviour (CTRL written every clk with `{tape, 3'b0, disk}`, BASE/SIZE 0 = page MEDIA_PAGE, size
   unknown) and keeps adding MEDIA_PAGE; ks3_timing.xdc ce_excl gains mp_*, med_*, mr_*, fdc/dsk_drv, fdc/h_*.
2. **XRoar insert/eject semantics** (vdrive.c): a drive is inserted when its header has been decoded (the
   decoder runs every clk, also in reset and pause, so a drive present before the reset is inserted at tick 0 as
   with -load-fdN); insert and eject call update_signals (ready, write protect, rotation restart only if the
   index event isn't running).  Head cylinder per drive (vdrive current_cyl, kept across eject).  The FDC's write
   protect state is sampled at update_signals (insert/eject, latch write, SSO, step, DOS reset), as XRoar, so a
   CTRL write-protect change shows at the next of those.  Effective protect = CTRL bit | VDK header flag (the
   helper can add protection, not remove a VDK's).
3. **Side select comes from the WD2797 SSO (command bit 1), not the $FF48 latch**: dragondos.c's latch has drive
   select (D1..0), motor, density, precomp and NMI enable only; the task text said "side select from the latch".
4. **DragonDOS drive numbers are 1-4** (latch 0-3 = XRoar fd0-fd3): "DIR2" is the second drive.
5. **Geometry**: as vdisk.c incl. the JVC rule "≥ 88 single-sided cylinders → double-sided 720K" (a headerless
   737280-byte image is 80T DS) and +1 cylinder for a partial one ≥ 1 sector; up to 255 cylinders (XRoar 256).
   DragonDOS 80T DS layout (tools/dos/mkdisk.py, checked byte for byte against XRoar's DSKINIT 2,2,80): SPT 36,
   LSN*256 = image offset, directory/backup on side 0 of tracks 20/16, bitmap sector 1 = LSN 0..1439, sector 2 =
   1440..2879, tail bytes 50 24 AF DB.  XRoar writes a DS JVC back with a 2-byte header (18, 2).
6. **Tape**: base/size per descriptor, positions up to 4 MiB with a size (192 KiB limit only with size 0).  A tape
   present change rewinds and drops the prefetch; the running pulse ends normally (XRoar tape_open_reading keeps
   the waggle event).  Change tapes with the motor off or paused (not cycle-defined in XRoar either).
7. **Dirty bitmap**: one bit per 256-byte SRAM block (16 Kibit, 512 x 32 BRAM), set for every FDC byte write,
   read/W1C by the helper; not cleared by reset.  An unaligned image (VDK 12-byte header) marks 2 blocks/sector.
8. **pause** gates ce for the whole machine (`cep = ce & ~pause`).  Outputs that are levels (pix_valid, pixel...)
   hold during a pause: the board must qualify the pixel stream with `ce & ~pause` (M5a).
9. **Header reads may come at any time, also during the core's reset** (that is how a disk present before the
   reset is inserted at tick 0).  ks3_board's arbiter serves media only after loading, and sim/board's tb fails a
   core request older than 63 clks, so the tie-off sets the present bits only after loading (the disk is then
   inserted a few hundred ticks after tick 0; harmless on hardware).  The M5a arbiter should serve med_* in any
   state (latency is free for the core; < 64 clks keeps margins).
10. **Verification (sim/system `make media`, all identical to XRoar 1.12.1: bus trace, frames, every disk image after
    the run, TAPE/MOTOR events; dirty bitmap read back and W1C-checked by the tb in every run):** two drives (COPY to
    drive 2, DIR2, LOAD/RUN from drive 2) with DragonDOS 1.0 and 1.2a; 80T DS 720K (LOAD/RUN a file on side 1 of
    cylinder 79, SAVE, DIR) with both ROMs; write protect (CTRL bit vs XRoar VDK flag; and the VDK flag in the RTL):
    ?WP ERROR; tape + disk (CLOAD, RUN, SAVE to disk, DIR); the same with 60 random pauses (1..20000 clks).  All
    earlier gates pass unchanged.  Synthesis: ~11.1k LUT (was 10.1k), +1 RAMB18 (bitmap); depth unchanged
    (sam.b15 79.75), new paths <= ~19 levels.
11. **Open:** the board/helper must qualify the pixel stream with `ce & ~pause`; tape insertion while the motor runs
    is not cycle-defined; a header decode of a drive ejected and re-inserted within the decode re-runs it (STAT
    shows when it is done); write track (DSKINIT) still unsupported in the RTL (format images with mkdisk.py).

## 2026-10-27 — M5c media manager (merge of m5b, helper ↔ core wiring, fw/media.c, menu, e2e)

Spec: docs/MEDIA.md M5c.  Design: docs/BOARD.md "SRAM loading" (region map) and "Helper SoC and OSD menu".
Progress note: docs/progress/m5c.md.

1. **Merge of m5b** (only ks3_board.v conflicted: the core instance).  M5b open points fixed in the board:
   the arbiter serves `med_*` first in every state, also while loading; the video path is qualified for the
   pause (see 2).
2. **Pause and video.**  `pause` holds the core's pixel stream (level outputs), and the OSD is composited
   on the write side, so plain qualification would freeze the line buffers and hide the menu.  The board
   instead runs its write side on by itself during a pause (912 x 312 cadence, last border colour, OSD) and
   lets the core resume only when that stream is back at the paused position (<= 1 frame after the request
   ends): genlock and the frame buffer never see a gap.  The pause starts only after a core frame start
   since the last cold reset (before it, the board's line count isn't aligned with the core's frame: the
   first e2e run lost the lock when F11 came during the RAM test); a cold reset ends a pause.
3. **Firmware userfiles dropped** (core.cfg: ROMs + config only): cartridges are loaded at run time through
   the loader (CART register, cold reset); disks/tapes only from the helper.  `MEDIA_PAGE`, `CART_PAGE`,
   `*_UF` parameters are gone.  sim/board's `--disk/--tape/--cart/--image` are gone; `media` now drives the
   arbiter path at page 72, `dos`/`cas` are the end-to-end `e2e`.
4. **Tape swap / rewind while paused**: the core sees a present change only at a tick, so an eject and
   re-insert inside one pause would neither rewind nor reset the player.  The firmware defers the insert
   until the core has run (PAUSE bit 1 = 0), i.e. until the menu closes.  A disk swap inside one pause is
   seen by the FDC as the new disk at the next tick (no eject in between; the header is re-decoded).
5. **Reboot to the Next waits for the write-back** (REBOOT register handshake, 9.4 s fallback).
6. **Open**: KS3 SD CS mapping still unconfirmed (fw/board_cfg.h); tape position is not persisted (the
   core doesn't expose it); write-back is detected from changes of the dirty bitmap (a rewrite of an
   already dirty block doesn't restart the 2 s timer, harmless: bits are cleared before the copy); loading
   a 720 KiB image takes ~1 s at 7.1 MHz SPI with single-block reads (no CMD18 / DMA yet).

## 2026-10-28 — VDG review by Julian Brown (email via the user)

No hardware measurements; no RTL change. Points checked against vdg6847.v / XRoar:
* "42-byte cache instead of re-reading rows": not so. The 42 is XRoar's per-scanline
  cap on DA0 fetches (mc6847.c `vram[42]`, `nbytes > 42`), refilled every scanline
  from RAM through the SAM; row repeat is the SAM clearing address bits at HS.
  So CPU writes into a text row between its scanlines do show on the next
  scanline, as on hardware (and our bus trace = XRoar's, VDG DMA cycles included).
  TODO (small): a targeted sim/system test of a mid-character-row write vs XRoar.
* DA0/FS: the SAM address counter reset at FS is as XRoar. SAM pausing the VDG
  clock to re-phase is not modelled (XRoar doesn't either; always in phase).
* Per-byte mode changes (CSS, GM, INV/SG from data bits, INT/EXT = GM0): as XRoar.
* SG4/SG6 bit/colour mapping in his example matches ours.
* Internal character ROM: he recalls a die scan of the mask ROM; if found, compare
  with our font (taken from XRoar).
* His PAL spreadsheet is generic 625/50 display timing at 14.31818 MHz (917 clk lines),
  not Dragon measurements; Dragon PAL here is 14.218 MHz, 912 ticks/line as XRoar.
* No data on colour levels or the MC6847T1.
* ("John" in his mail = John Whitcombe, DragonPlus remake, from another thread.)
* Follow-up (Facebook): DA0 has no exact timing, only a window within a phase of
  the quadrature clock, steered by the video clock; it toggles from the byte
  before the left edge of the viewport until the front porch (~42 reads), only on
  viewport lines; padding (VDG clock stopped) can shift it slightly. Matches
  the RTL/XRoar: first fetch at line tick 184, cap 42 (22 in 16-byte modes),
  active lines 38-229 only, VDG paused through padding. Our DA0 is deterministic
  (XRoar's tick model); hardware jitter within the window is invisible at the
  bus level because the SAM samples DA0 within its own cycle.

## 2026-10-28 — MAME mc6847.cpp (suggested by Rebecca Bryan)

Read for comparison; nothing to change. MAME renders whole or partial scanlines
on bus activity (coarser than XRoar's per-tick model we follow). Agrees with us:
228 VDG clocks per line (= our 912 ticks; datasheet's 227.5 is wrong, per
SockMaster and drgnfire); 13 vblank + 25 top border + 192 + 26 + 6 = 262 lines;
PAL padding 25 + 25; "some Dragon 64s turn off HS during padding" (our M6 item).
Two leads: (1) MAME's MC6847 character ROM is "extracted from decap imagery"
(mc6847_charset.bin, 0x118 bytes, CRC 3b22d071) — compare it with XRoar's
font-6847.c (needs the file; not shipped). (2) Stewart Orchard's tmgtest_v1_3
Dragon timing test suite (MAME still fails many tests; XRoar's SAM glitch model is
from Orchard) — run it on the core vs XRoar as a validation step (needs the test
image).

## 2026-10-28 — M5e disk formatting (wd2797 write track, image growth, New blank disk)

Spec: docs/ROADMAP.md M5e.  Design: rtl/wd2797.v header ("Write track"), dragon_core.v header (STAT, GEOM),
fw/media.c, docs/BOARD.md.  Progress note: docs/progress/m5e.md.

1. **No raw tracks.**  XRoar keeps every track raw (6400 bytes with an IDAM table); our images stay linear
   18 x 256 sector arrays in SRAM.  A written track is reduced to (a) its sector data, placed in the image by
   ID field exactly as XRoar's `vdisk_read_sector` finds them when it saves (first IDAM of a sector number,
   first FB within IDAM+7..+49, 256 bytes; a missing sector is zeroed, a 128-byte one is zero-padded), and
   (b) one layout value per track (`lay`: IDAM shift against the standard layout, or "no IDAM"), which keeps
   later reads/writes/read-address of that track bus-exact.  DragonDOS DSKINIT (1.0 and 1.2a) writes regular
   tracks with shift -6, so `make fmt` is bus-identical and image-identical.  **Deviation (decided):** a track
   that is not regular (not 18 IDAMs 338 bytes apart with ID = (cylinder, side, interleave-2 sector, size 1),
   F7 CRCs and FB at IDAM+44 — e.g. other interleaves, sector sizes or counts, deleted marks, IDs with another
   cylinder/side) is reported in simulation; its data still lands in the image as XRoar would save it, but
   accesses to it until the disk is re-inserted use the standard slot timing with its first IDAM's shift.
   Also: F7 (CRC) bytes inside a sector's data are not stored (XRoar would store the CRC value); an FE inside
   data starts a new IDAM in the parser; the WD2797 CRC of written ID/data fields is assumed valid.  A
   track whose write is aborted (force interrupt) gets the layout of what was written so far.  Single
   density write track: unsupported (as all single density).
2. **Layout table**: 1024 x 8 LUTRAM (drives x cylinders 0-127 x sides), cleared at each insertion
   (sweep, 256 clks, before STAT shows the drive) and kept across a cold reset (XRoar keeps its in-memory
   disk).  Cylinders >= 128 always use the standard layout.
3. **Growth** (`vdisk_extend_disk`): the first byte of a write track to a missing track grows the image to
   cylinder+1 / side+1; new tracks are "no IDAM" and their bytes 0 (the firmware zeroes the drive's SRAM
   slot beyond the file at mount; the sim tb's SRAM starts 0).  A single-sided image that gets side 1 keeps
   side 0 in place and puts side 1 at header + 368640 ("split"; <= 80 cylinders) instead of re-laying the
   image out (the core can't move 360 KiB in time).  Growth that doesn't fit the 736 KiB slot (`DRV_MAX`
   parameter = fw/media.c DRV_MAX) or 128 cylinders is refused (reported): the track stays missing, as if
   XRoar's allocation failed.  Readback: STAT [15:12] grown, GEOM d (0x004+d) cylinders/sides/split/grown.
   XRoar's `MAX_CYLINDERS`-style limits beyond that are not modelled.
4. **Write-back of a grown image** (decided): the firmware rewrites the whole file as XRoar's
   `vdisk_save_vdk/_jvc` does (VDK: XRoar's header template, cylinders, sides, name length, extra header
   bytes kept, flags 0; JVC/raw: header {18, 2} when double-sided, none when single-sided; cylinders rounded
   up by `standard_disk_size`), at every flush until the disk is re-mounted (no incremental mapping from the
   split SRAM layout).  ~0.7 MiB per flush on the SD card for a grown 720K disk.  Non-grown images keep the
   M5c incremental write-back (header bytes as loaded: XRoar would rewrite a foreign VDK header).
   A JVC file of 2 header bytes (what XRoar and we write for DS) now mounts (any size % 128 <= 4).
5. **New blank disk** (menu): `<NAME>.VDK` (A-Z 0-9, <= 8 characters) in the root of the external card,
   XRoar's VDK header with the chosen 40/80 cylinders and 1/2 sides, all data 0 (XRoar loads that as a
   formatted disk with zero sectors; XRoar's own "new disk" is unformatted, 0 cylinders, which our linear
   images can't express).  Then it is mounted on the chosen drive.  DSKINIT formats it; more tracks or
   sides than chosen make it grow.
6. **Read track** stays XRoar's stub (INTRQ at once, BUSY stays set until a force interrupt).
7. **Test cost**: DSKINIT takes 60-170 s of machine time (sim/system ~2.3 frames/s, sim/board ~0.4):
   `make fmt` (sim/system) ~1.5-2 h on 2 cores; sim/board `make fmt` ~3 h; neither is in `all`.

## 2026-10-28 — MC6847 character ROM checked against a die photo

Source: the decap photo of the MC6847 mask ROM on Wikipedia's "Motorola 6847" page
(64 characters x 5 columns x 7 bits, annotated; supplied by the user, not committed).
The white dots were detected automatically, mapped to the annotated grid, and
compared with XRoar's font-6847.c (which vdg6847.v uses). Result: characters 1-63,
2205 bits, **0 mismatches** (dot = lit pixel, bit 0 = top row, column 0 = left; the
other 7 orientations give 354-2205 mismatches, so the mapping is unambiguous).
Character 0 (@) is drawn as the coloured legend in the photo and also matches.
So the internal font is confirmed against the silicon. Not checked: the MC6847T1
font (the page's screenshots are emulator/monitor captures, not silicon).

## 2026-10-28 — M5f tape recording (dragon_core recorder, fw/caswr.c, record slot)

1. **Split of XRoar's writer between RTL and C** (deviation from "port the decoder as RTL"): XRoar's
   .CAS writer (tape_cas.c) buffers 400 pulses, sorts them and takes 5 %-trimmed float means
   (`int_split`) to find the bit widths, keeps a CUE list (silences, timing, data offsets) and rewrites
   a CUE trailer at every motor-off, and on open parses an existing trailer to decide between appending
   and zeroing the file.  That is a sort, float arithmetic and file-level state: in the core it would
   need a sorter, a divider and BRAM.  Decided: the tick-exact part (everything that depends on the
   machine's timing: XRoar's `tape_update_output` calls at PIA1 PA/DDRA writes, CRA writes, the 500 ms
   flush event, the PIA reset; the output sense, `pulse_ticks` and the silence loop of
   `cas_sample_out`; `cas_motor_off`'s last pulse) is RTL and hands `pulse_out` / silence / motor-off
   records to the helper through an SRAM ring; the rest is `fw/caswr.c`, a line-by-line port shared
   with sim/system's tb.  Turbo or custom savers behave as in XRoar because nothing assumes the ROM
   routine (sim/system `make rec` poke: a BASIC POKE saver).  No BRAM; the ring is drained every 50 ms
   (48 KiB = ~4 s of ROM-speed records); a full ring or FIFO drops records and sets STAT [17] (the menu
   says "Recording: data lost").
2. **XRoar's float arithmetic**: `int_mean` sums in float; three double expressions round silences to
   ms.  All are exact integer forms in caswr.c (the helper has no FPU and soft-float would not fit 48
   KiB): the double forms checked on the host against XRoar's for every argument, int_mean's float
   emulation against real IEEE single precision on 3 M random pulse sets plus all-equal sets.
3. **Options** (our reference = XRoar defaults): tape-rewrite off (XRoar's default, set off
   explicitly by run.sh), so the CAS writer path is `cas_sample_out`; tape-fast / tape-pad-auto only act
   on reading (ROM traps) and are off in the reference; no `-tape-rewrite-leader/-gap-ms` effect
   (rewrite only).  XRoar's -tape-write is opened after its start-up reset; ours is armed from the menu
   (or the settings file at power-up).
4. **Opening an existing file is XRoar's**: a .CAS with a CUE trailer is appended to (new data at the
   end of the data, trailer rewritten); a .CAS without one (any ordinary CAS) gets a CUE trailer at the
   first motor-off and is **zeroed at the first sample** (XRoar sizes the old data with unknown bit
   widths, 0 samples, and treats the tape as rewound).  So "append" works only for files XRoar or
   D32Next wrote.  sim/system `make rec` app / plain cover both.
5. **Reset while recording** (decided): XRoar's `dragon_reset` (warm or cold) calls `tape_reset`,
   which closes the output tape (flush, CUE trailer); XRoar then writes nothing until the user attaches
   a file again.  D32Next does the same close and then opens the same file again at once (the motor-off
   record carries a close flag; caswr re-runs the open on the file image), so recording continues after
   a reset without a trip to the menu.  The file is identical to XRoar's up to the reset (make rec warm).
6. **Arming while the motor runs** (rare; the menu pauses the core): XRoar's reopened tape counts its
   first chunk from tick 0 and has no flush event until the next CRA write; ours counts from the arm.
   Not XRoar-exact; documented only.  CA2 strobe modes (PIA CRA 0x28/0x20 with strobes) are not followed
   for the motor, as in cas_player (BASIC never uses them).
7. **Playback of a recorded file**: cas_player plays a .CAS as one raw section (no CUE support,
   unchanged): a file with a CUE trailer plays its data as recorded (silences were already written as
   dummy leader bytes), the trailer bytes after the last block are played as data.  CLOAD works
   (sim/board `make rec`); XRoar would play CUE silences as silence and use the CUE bit widths, so
   playback of CUE files is not bus-exact.  Open point if needed later: CUE-aware cas_player.  **Done in M5g** (below).
8. **Slots**: a separate "Record" slot (the tape player is independent: one tape can play while
   another records, as XRoar's input/output tapes).  The same file in both slots is refused.
   Read-only files are refused.  Cap: 128 KiB file (SRAM pages 4-11), 512 CUE entries.

## 2026-10-28 — M5g CUE-aware tape playback; VDG mid-row write check

1. **Split** (as M5f): XRoar reads the CUE trailer at open (`read_cue_data`) into its cue list and
   `cas_pulse_in` follows it.  Parsing needs the file end, divisions (`IDIV_ROUND(CAS_RATE, hz)`) and
   XRoar's float silence length, so it is helper C: `fw/caswr.c cw_table` runs the M5f port of
   `read_cue_data` itself (reading defaults 203 / 109) and emits a compact table instead of the list
   (end / silence N samples / section S..E / timing C0 C1; cas_player.v header).  The firmware puts it
   after the image in the tape slot (4-aligned) and sets the new CUE register (0x01E, offset from the
   tape BASE; 0 = plain).  The playing is RTL (cas_player CUE engine): pulse widths C*32 ticks, silences as
   XRoar's pulses of min(remaining, 2237) samples at level 1, entries ending exactly as XRoar's sample
   offsets make them end.  Plain files (no or invalid trailer) take the old path unchanged (cue = 0).
2. **What the helper drops** is what XRoar's reader skips: entries of 0 samples (0 ms silences, empty
   sections), unknown entry types; malformed trailers make the file plain (XRoar: one raw section of the
   whole file, trailer included).  A section past the end of the file is cut at the end and ends the tape
   (XRoar's read returns EOF there, -1 = end of tape).  **Tie:** a valid trailer with no playable entry
   (e.g. only TIMING) crashes XRoar 1.12.1 (`cas_pulse_in` dereferences a NULL entry); ours is an empty
   tape (end at once).
3. **Table size**: <= the trailer's size + ~1 byte per TIMING; a table that does not fit the 400 KiB
   slot after the file is refused at mount ("Tape: CUE data too large"); any file <= ~200 KiB fits.
   The parse keeps the recorder's state (a tape can play while another records).
4. **Engine timing**: one unit (byte, whole silence, end) is fetched ahead in any clk (ce_excl
   `tape/c_*`); the next unit needs <= 15 media reads (TIMING + section entries + a byte); a byte lasts
   >= 16 x 96 ticks (C >= 3, i.e. any hz <= 65535), a silence >= 223 x 64 ticks (>= 1 ms), so the media
   latency contract (< 64 clks) is enough for every legal trailer.  Pulse counter widened to 23 bits
   (C up to 2^18 - 1 samples, 1 Hz).
5. **sim/board rec**: the CLOAD stage is now compared with XRoar playing the same file (MOTOR/TAPE events
   relative to the CLOAD's motor-on).  The script gives the tape one short motor pulse (A=65313:B=52:POKEA,60:POKEA,B, 37 824 ticks) after mounting it,
   because XRoar's start-up motor pulse (ticks 1024-1424) consumes the tape's first pulse (a 10 ms
   silence chunk) when the tape is in from power-on; the board mounts it later, so the pulse gives the
   same tape position.  Not a core deviation.  (F4 was tried first: a Dragon reset re-phases the VDG and the
   board test fails on the genlock; MOTORON:MOTOROFF lasts 0.5 s.)
6. **Helper size**: +672 B text; the 3 KiB stack guard was hit, so main.c's start-up tests share one
   700-byte buffer (raw_test's 512 B static gone).  48 KiB unchanged.
7. **VDG mid-row write (validation, TASK 2)**: sim/system `make cart` midrow: a cartridge program (EXEC)
   synced to FS/HS rewrites two bytes of text row 5 (columns 31 and 26) on its scanlines 4 and 9, early
   in the line (before the VDG's fetch of those bytes, so no XRoar lazy-fetch HAZARD: checked 0), so the
   row shows old / new / newer bytes in its scanline bands.  Bus trace and frames identical to XRoar: the
   VDG re-reads the row's bytes on every scanline as XRoar does; no RTL change.

## 2026-10-28 — M5d machine ROMs from the SD card

1. **Order of (a) firmware ROMs and (b) SD ROMs — decided: start with the firmware's ROM, reload
   if the SD choice differs (a second cold reset), never a slower first start.**  Whether the SD
   choice differs is known only after the helper has initialised the card and read d32next.cfg and
   the files (~0.1-0.5 s on hardware), so a delayed first reset would slow every boot, including
   the common case where nothing differs (the requirement for (a) is an unchanged boot).  So the
   board holds the core after the power-on load (`hold`), the helper reads the loaded BASIC's
   CRC-32 from the loader (ROMCRC) as its very first action, and a known one releases the core
   inside the loader's existing 1023-clk reset tail: the start is clk-for-clk as before (sim/board
   checks it on every run with the firmware ROM; `video` compares the bus trace with the golden).
   Then the helper loads the chosen files into pages 12/13; if their CRCs (DOS: of the 16 KiB
   mirrored image, as the loader's) differ from the loaded ones, it reruns the loader's ROM step
   with a cold reset.  With no known firmware ROM the core is still held, so the SD ROMs give its
   first start (no extra reset).  (Superseded by M6 #10: the core is now held until the choice is known, so a
   non-default DOS or machine=d64 starts once; the second reset remains only as the fallback.)
2. **XRoar-cleanliness of that second reset: every cold reset is now XRoar's hard reset, RAM
   cleared** (`dragon_core` `RAM_CLEAR`, set by ks3_board; `ram_clear` with ram_init "pattern",
   the golden's ram_init.bin; the board holds reset >= 33 791 clks).  Without it a cold reset after
   BASIC has run is a BASIC *warm* start ($71 = $55): a new DOS would not initialise (its hooks
   are installed at cold start).  This applies to every cold reset, so it also changes M5c's
   cartridge insert / eject (XRoar: an autorun cartridge insert is a hard reset, RAM cleared; ours
   used to keep the RAM) and the hardware power-on (RAM = XRoar's pattern instead of the BRAM's
   zeros; in sim RAM_INIT already was that pattern, so the power-on boot is unchanged).  sim/system
   is unaffected (RAM_CLEAR = 0).  The trace from such a reset equals XRoar's fresh boot
   (sim/board rom12a, bus.1 vs XRoar -cart-rom ddos12a.rom; bus.3 vs the golden plain boot).
3. **Which loaded ROM counts as "the firmware's"**: a BASIC whose CRC is in the known table.  An
   unknown firmware ROM (a custom BASIC) keeps the core waiting for the SD check (it then starts
   with the SD file, or with the loaded one if the file is missing: see 4); garbage (no resource
   lines) can't pass.  Pages 12/13 survive a core reboot, so a ROM left by an earlier launch counts
   too (if the file on the card has changed since, the reload fixes it).
4. **Missing / wrong-sized / unreadable file**: keep what the core runs if the loaded BASIC is a
   known one ("<file>: missing, firmware's kept"); otherwise BASIC -> error: the core is released
   anyway (it runs whatever is in its ROM, as before M5d: the video must run for the OSD) and the
   menu opens with "No BASIC ROM in 0:/machines/dragon/" and "<file>: missing"; DOS -> no DOS.  A
   read error half-way through a page cancels the reload (the page is no longer what the core
   has); the next change reads the files again.  Only the first problem is shown (row 21).
5. **Known-good CRC table** (`fw/media.c rom_known`): XRoar 1.12.1's `crclist d32` (E3879310,
   FF7BF41E, 9C7EED69) and its DragonDOS-cartridge ROMs (rom.c P_DRAGONDOS: DragonDOS 1.0, 1.3A,
   1.5, 4.0-4.2, DOSplus 4.8/4.9B, SuperDOS E4-E6), plus DragonDOS 1.2a (D4041F0A, the user's;
   not in XRoar's table).  Only 1.0 and 1.2a are verified against XRoar here.  Unknown CRCs are used
   with a warning ("<file>: unknown CRC XXXXXXXX").
6. **Choice**: `rom=` / `dos=` lines in d32next.cfg (written first, read before the media lines;
   names up to 12 characters, the card's 8.3 names), `dos=none` = no DOS (the cartridge port stays
   empty: no WD2797, as XRoar without a cartridge).  The menu changes only the DOS (spec); the
   chooser lists `none` and files of exactly 8 192 bytes in 0:/machines/dragon/, and stores the
   short name.  The BASIC is chosen in d32next.cfg only.  A DOS change while a ROM cartridge is in
   reloads BASIC + the cartridge with a cold reset; the new DOS appears when the cartridge is
   ejected.  DOS_LOAD = 0 builds ignore the DOS choice; STANDALONE builds ignore both (menu:
   "built in (standalone)"; no hold).
7. **Safety**: the hold also ends when the helper traps or after 2^27 clks (4.7 s), so a broken
   helper can't stop a core that booted before M5d; if the SD load finishes later, the reload's
   cold reset still gives a clean start.
8. **Helper BRAM (48 KiB kept)**: M5d adds ~1.8 KiB code.  Paid by FatFs `FF_FS_TINY = 1` (files use
   the volume's sector buffer: -1 KiB bss; same results, slightly more sector reads on partial
   writes), reading d32next.cfg a line at a time (-1 KiB), and main.c's test buffers on the stack.
   Stack 3 352 -> 4 104 B.
9. **Timing of the reload on hardware** (estimate): SD init + FAT + 32 KiB read (DOS read twice for
   its mirrored CRC) + nibble-table CRC ~0.1-0.5 s, so with a non-default DOS and the resource lines
   the Dragon restarts once about that long after the first start.  Removing the resource lines
   avoids it (README.txt); keeping them keeps the old boot path as a fallback for the first
   hardware test.
10. **CPU registers across a cold reset**: like XRoar's `mc6809_reset` (state -> reset, CC |= F|I, all
    other registers kept), our 6809 keeps its registers over a reset, so the trace from a cold reset
    after the machine has run equals XRoar's fresh boot only until a kept value reaches the bus (in
    rom12a's last reset: the H flag in the CC that BASIC pushes at the cartridge check, cycle
    1 120 262; the DragonDOS 1.2a reset happened to match XRoar's fresh boot over all 1.97 M cycles).
    XRoar's own hard reset behaves the same, so this is not a deviation; the test compares that far.

## 2026-10-29 — M6 Dragon 64 (dragon_core d64, board machine select)

1. **Model = XRoar 1.12.1 `-machine dragon64`** (dragon64.c, machine config "ram 64", PAL): 64K
   RAM as one RAM_ORG_64Kx1 bank (index {Zcol, Zrow}; RAS1 still an absent bank, $FF), XRoar's
   power-on pattern over 64K (= the 32K pattern twice, checked against XRoar's dump); ROM 0 / ROM
   1 by `PIA_VALUE_B(PIA1) & 4` at every moment (XRoar's hook runs on every port B update,
   reset included), PB2 with a pull-up; relaxed PIA decode off (PIA0/PIA1 need A2 = 0, also for
   the tape motor/recorder hooks on CRA/PRA); writes to S1-S3 keep the CPU's byte (no
   `unexpanded_dragon32`); MOS6551 at S4 + A2 (mirrored $FF04-$FF07 ... $FF1C-$FF1F).
2. **ACIA = XRoar's stub** (mos6551.c "completely non-functional"): status $10 always, receive
   data 0, command/control read back, $FF05 write = programmed reset (command bits 4-0 := 00010),
   reset by every machine reset (hard and soft).  **No IRQ/FIRQ wiring**: XRoar never connects
   the ACIA's IRQ (dragon64.c has none; the field is never set), so the core has none either.  A
   real 6551 IRQ would go to the CPU's IRQ on a Dragon 64 (hardware evidence needed before M9/OS-9
   serial work; OS-9's ACIA driver is a likely M9 item).
3. **HS inhibit during PAL padding (item 5 of the brief): on, unconditionally, for the D64**.
   XRoar sets `vdg_pal.pal_hs_inhibit = 1` for every PAL dragon64 (dragon64.c finish), so it is
   not an optional D64 variant there but the model; with it off the D64 would not be XRoar-exact
   (SAM row counter clears and PIA0 CA1 flags during padding differ).  Deviation from the brief
   ("default off"): decided for XRoar.  vdg6847.v already had the input (unit-tested vs XRoar's
   vdg_pal.c with inhibit 1), so only the tie-off changed.  MAME's note that only *some* D64s do
   this is the open hardware question; dragon_core parameter `D64_HS_INHIBIT` (default 1) gives
   the D32 behaviour (a cfg flag would be one core input more once there is evidence).  Measured:
   with it 0 the D64 cold boot (70 frames, bus + frames) is still identical to XRoar, so our tests
   can't tell; the difference is PIA0 CA1 flags and SAM HS clears during padding.
4. **ROM banking BRAM: +4 RAMB36.**  The D64's two 16 KiB BASIC ROMs are both live (PB2 switches
   them under a running program: the 64K boot copies ROM to RAM from code that is in both ROMs),
   so neither can be reloaded on demand; serving one from SRAM would put a 16-clk real-time read
   on the board's SRAM arbiter (frame buffer, helper, media) and the D32's ROM path too.  So the
   ROM array is 32 KiB (dragon_core parameter D64; STANDALONE builds set D64 = 0: no ROM images
   for it in the bitstream and no room).  BRAM 43.5 -> ~47.5 of 50 on Vivado's M5c count.  If
   that is too much for M7, the next candidate is the helper RAM (ROADMAP "Watch").
5. **D64 ROM CRC.**  The tested IC17 image (60A4634C, from the CoCo2 core) is in XRoar's crclist
   d64_1 (accepted silently), but rom.c labels it "Dragon 64 32K BASIC (Dragon Data Ltd) [bad]";
   its banner says (C) 1982 / 1.0.  XRoar's preferred dump is 84F68BF9 (the user's
   alpha-basic.rom, on the Mac).  Both are in fw/media.c's known table; a re-check with
   84F68BF9 is cheap (sim/system `make d64` with that file as roms/d64_1.rom).
6. **Machine select = cold reset** (menu "Machine", `machine=d32|d64` in d32next.cfg, saved first).
   (Superseded by #10: the core now starts once, directly as the Dragon 64; formerly it started
   as a Dragon 32 and restarted as a Dragon 64 once the helper had read the card.)  Missing or wrong-sized
   d64_1/d64_2: the Dragon stays (becomes) a Dragon 32 and the menu says "<file>: missing, D32".
   The board holds a D64 cold reset >= 66 559 clks (RAM clear of 64K); the D32 keeps 33 791.
7. **PIA0 CA1 call during inhibited padding HS (PIA #5 above).**  XRoar's padding HS rise calls
   `mc6821_set_cx1(1)` although the pin never fell; after a PIA reset (cx1 = 0) inside padding this
   sets cx1 without an edge, so XRoar counts the first HS fall after the padding, the RTL (which
   acts on pin changes only) does not.  Only a warm reset inside a padding block can show it, and
   only in PIA0 CRA bit 7 before the next PRA read.  sim/system `make d64` warmp (warm reset at
   tick 40 070 048, two padding lines left, 64K mode) has an identical bus trace (7.1M cycles),
   so it is left as is (fixing it needs a "call" strobe from the VDG to pia6821's side A).
8. **Frames after a warm reset inside padding** differ by one line in the frame dump (warmp; and
   the same on the Dragon 32: not an M6 issue): the padding line XRoar hands over 496 ticks after
   the reset is cut short in the RTL pixel stream by the VDG line at R+912 (VDG soft reset #4: "a
   line cut short inside padding is shorter"), so the tb's frame assembler has one line fewer.
   The bus trace is identical; warmp compares bus + events only.
9. **Tests** (sim/system `make d64`, all vs XRoar -machine dragon64, bus + frames + events): boot
   100 frames (1.79M cycles); m64 EXEC -> 64K mode, upper-32K RAM test, VDG shown from $8400
   (17.1M cycles, 960 frames); acia (18.9M cycles, 1060 frames: status 16, command 10, control
   152, data 0, mirror 16; writes read back 11/30; programmed reset -> 2; $FF24 = bus 126);
   warm (64K-mode warm start survives, MEM 41241; 7.1M cycles); warmp (bus); dos DragonDOS 1.0
   DIR/LOAD/RUN/SAVE/DIR (16.0M cycles, 900 frames, disk image identical).  sim/board `make rom64`:
   the machine select through the menu (D32 -> D64 -> D32, bus traces vs XRoar).
10. **One cold start at power-on, in the d32next.cfg choice (supersedes #6's restart and M5d #1's
    "never a slower first start").**  The helper no longer releases the core on a known ROMCRC; it
    mounts the internal card, reads d32next.cfg (`media_init(0)`, before the external card) and
    `media_roms` decides: the defaults (machine=d32, rom=d32.rom, dos=ddos10.rom) with a known
    firmware BASIC release at once (files that differ from the firmware's reload later, as
    before); any other choice is loaded into pages 12/13/15 first and the loader's ROM step
    (`rom_go`) starts the core.  Firmware only (board unchanged: a held `rom_go` already gave
    romsd its single start).  Cap: with a known firmware BASIC the helper starts the core 1.5 s
    after it began (`fw/sd.c` HOLD_CAP, checked on every SPI byte, so a hanging card or a
    timeout loop can't overrun it); `media_roms` then reloads with a cold reset if the choice
    differs (the old behaviour).  Without a known firmware ROM the old hardware cap (2^27 clks,
    trap) applies.  The start time moves, the start is unchanged: sim/board `make roms` checks
    that each case has exactly one power-on start (no bus.1 before the menu's own resets) and
    that its trace equals XRoar's: romfw/romsd d32 + DragonDOS 1.0, rom12a DragonDOS 1.2a,
    rom64 (cfg machine=d64) dragon64.  Delay after the loader in sim (the helper CPU is exact,
    the SD model answers at once): romfw 964 062 clks (34 ms), romnone 1 334 021 (47 ms), romsd
    10 240 816 (360 ms), rom12a 11 840 413 (416 ms), rom64 19 111 178 (672 ms); most of the
    loading cases is the helper's nibble-table CRC + copy of 32-48 KiB.  Hardware estimate:
    add card init (ACMD41, ~10-100 ms) and ~0.2-1 ms read latency per 512-byte block: defaults
    ~0.05-0.15 s, a non-default DOS ~0.45-0.6 s, Dragon 64 ~0.75-0.9 s (under the cap; a much
    slower card falls back to the old restart).  sim/board tb: keys/buttons start after the
    core's first start (they used the loader's end), the NMI-at-power-on diagnostics check waits
    3 frames after the release instead of 2 (fbslow shows an older input frame, and the start
    moved), the frames of a later cold reset are skipped while it lasts plus 3 (e2e's power
    cycle `restart` now holds the core ~170 ms while the helper reads the card, as at power-on;
    the tb used to skip 3 frames from the reset's start), and the "within 1023 clks" check is
    now "within the 1.5 s cap".  All harness changes, no firmware change for them.  Helper memory: the
    change cost ~150 B code (stack 3 224 -> 3 080 B, 8 B above link.ld's 3 KiB guard), so
    media.c's transfer buffer is now 2 KiB (write-back chunks of up to 8 dirty 256-byte blocks
    instead of 16; a VDK header is kept up to 2 KiB on a grown-image rewrite, real ones are 12+
    bytes): text 32 588, data 76, bss 11 376, stack 5 112 B.

## 2026-10-30 — M5h optimisation pass (branch m5h, from m6 ac37447)

1. **ROMs from SRAM (bram.md option D), decisions.**  `dragon_core` XROM = 1 (KS3 firmware
   builds; STANDALONE keeps XROM = 0 with the BRAMs and the copy).  The core raises `xm_req`
   in the clk after `cycle_start` (not at it): the CPU address can still change in the
   cycle_start clk (warm reset: the extra CPU strobe there), the D64 ROM select can change at
   the end of it (a PIA reset deferred by a read, `pia_late`), and `s_cyc` is known only
   then; from that clk to `e_fall` all three hold, so the byte is the one the BRAM read at
   e_fall gives.  The request costs one more clk of the 15-clk budget (worst case ack at
   C+10, data used at C+14).  Pages are 16 KiB aligned: CARTBASE bits 13..0 are now ignored
   (the firmware always used page 47); the loader's CRC pass uses the same aligned address.
   The board loader keeps its read pass (ROMCRC/CARTCRC, the diagnostics values, the same core
   start time), only without the BRAM writes.
2. **Rewriting a page the core runs from.**  With the BRAMs the core kept running its copy
   while the helper overwrote pages 12/13/15/47; now it would see the new bytes at once.  The
   firmware pauses the core (`core_stop`, PAUSE register; not while the board holds it, which
   never starts a pause) before the first word that differs (`media_roms`) or before loading
   a cartridge over a mounted one (`media_mount`), and restores the pause after the reload's
   cold reset.  An identical file (the firmware's own resource ROM, the usual case) is not
   rewritten and the core is never paused.  Left as is (tie, decided): a read error half-way
   through a changed ROM or cartridge leaves the core (after the pause) running the
   half-written page, where it used to keep the old copy; with BRAMs a read error kept a
   working machine.  The menu already shows the error; a power cycle reloads.
3. **sim/system**: the ROM port is modelled with a random 1..5-clk ack (5 = the latest that
   ce = 1 allows for an 8-tick cycle) and the core counts late answers (`xm_late`, must be
   0); the ROM load-port writes are kept so the reset lasts as long as before.  sim/board
   prints the worst latency (`rom port: latency <= N clks from cycle start, 0 late`) and the
   frame buffer FIFO high-water mark; new gate `make fbrate` (in `all`): VIDEO_FB build,
   media traffic, SAM at R1 (POKE 65497,0).
4. **Depth tool** (`tools/board/logic_depth.py`): LUTRAM writes are synchronous now (only
   the address pins lead to the outputs; the old count ran CPU -> mp_rff write data ->
   mp_rbw through the RAM64M as if it were a wire), and `--xdc` lists the single-cycle paths
   only (`make depth` prints both).  With it: fdc.hr's 31-32 levels are a multicycle path
   (CPU -> fdc.hr, both in the set; its worst single-cycle path is ~25); the real single-cycle
   hot spot was CPU -> recorder (mp_rpt/rov/rfw/rff 30.75) via the SAM's `e_fall`, which
   depended structurally on the CPU address (see item 5).
5. **SAM e_fall without the CPU address (task 3).**  `sam6883.v` derived `e_fall`, `q_fall`,
   `e`, `q` and the position wrap from `n_eff = at_start ? n_new : n_q`, so every e_fall-gated
   path (PIA/ACIA writes, RAM write enable, the tape recorder, the FDC registers) started
   structurally at the CPU state: CPU -> address decode -> n_new -> e_fall.  It never is a real
   path: in the cycle-start tick pos = 0, and none of these terms can be true there for any
   length >= 8 (n_q and n_new are always 8, 15, 16, 17 or 25).  They now use n_q only; same
   behaviour by that argument (sim/sam lockstep with mc6883.c, all gates).  Effects: yosys
   single-cycle depth (new `--xdc` mode) CPU -> mp_rpt/rov/rfw/rff 30.75 -> gone from the top
   30 (<= 23), everything single-cycle except the pre-existing `ce` -> sam.b15/vin cone <= 26.5
   (fdc.ev_*/p* from fdc.lay_done; fdc.hr 25 -> 23.5); the Verilator UNOPTFLAT false loop
   (lint.vlt waivers for dragon_core cyc_end / sam is_*) is gone, waivers removed.
   **Open (Vivado to confirm):** yosys shows a 44.5-level single-cycle path from the board's
   `ce` flop (a toggle, not in the multicycle set) into `sam.b15` / `sam.vin` at the baseline
   too (now 45.5 / 29); Vivado met timing on friday-cp2, so its path is shorter or absent, but
   timing_cpu_to_sam.rpt should be checked for `ce_reg` sources in the M5h build.
6. **Helper buffers in SRAM page 14 (task 2, decided).**  Page 14 holds the Next firmware's
   256-byte config block, which the board reads once at power-on; the rest of the page was
   unused.  The firmware now keeps its 2 KiB transfer buffer at 0x038800 and the menu's entry
   list (96 x 52 B) at 0x039000 there.  The menu sorts through a 96-byte index in BRAM instead
   of moving 52-byte entries (SRAM accesses are ~3x slower than BRAM).  Media loads read from
   the card straight into their SRAM slot (no copy): the bytes after an image's end up to the
   next 4-byte boundary keep their old SRAM content where the old word copy wrote buffer
   garbage there (nothing reads them).  `-flto -msave-restore` (save/restore through libgcc
   calls: slightly slower calls, ~2 KiB less code).  HELPER_KB 40 must match the committed
   fw/helper_fw.hex (fw/Makefile MEM_KB): a 48 KiB image in a 40 KiB helper puts the stack
   outside the BRAM, the helper hangs and the board's hold cap starts the core after 4.7 s.
7. **Board inputs registered (task 4, decided).**  `mem_keys`, `mem_ext`, `joy_l`, `joy_r`
   get one more clk_sys register in ks3_board.  They come from ks3_top's scanners (already
   clk_sys registers), so this only adds 35 ns of latency to a human input; the machine's
   behaviour for any input sequence is the same shifted by one clk.  Reason: Verilator
   evaluates all logic that depends combinationally on a top-level input in its "ico" phase
   at every eval() (6 per clk_sys period in sim/board); the key map functions and the PIA
   joystick comparators were 56 % of the board model's time.  sim/board 1.6x faster.
   sim/system has the same effect (49 % of its time is ico: the FDC's next-state and the
   keyboard ghosting logic depend on the core's inputs), but there the inputs are the
   tick-exact stimulus; tying `ce` to a constant gained nothing, so it is left as is.
8. **Verilator threads (task 4).**  `--threads 2` on this two-core container: 10 frames of
   sim/system 23.9 s vs 4.2 s single-threaded (second core idle), so it is not used.
9. **fbrate gate (task 1).**  The frame buffer's repeat/drop count can't be checked on a
   static BASIC screen (identical input frames match each other), so fbrate types the POKE,
   then F10 (diagnostics: every frame distinct) and runs with `--want any`; whole frames in
   order, the ROM port latency and the FIFO are checked (fb keeps the repeat/drop check).
   With R1 and media traffic: ROM port <= 10 clks after cycle_start (bound 11, e_fall at 14),
   writer FIFO high-water 16 of 32 (the threshold where the writer gets priority).

## 2026-10-31 — pkg2: helper RAM packing, per-machine crystal tick (branch pkg2, from master ca3ffdc)

1. **Helper RAM as ten explicit banks (decided).**  Vivado (core-m5h util_hier.rpt) put the
   10240 x 32 byte-write array into 16 RAMB36: it rounds the depth up to 16 K and uses
   4K x 9 per byte lane.  `helper.v` now has MEM_KB / 4 banks of 1K x 32 (a generate loop,
   one RAMB36 in 1K x 36 with four byte write enables each), the bank output registers and a
   registered bank number feeding a 10:1 mux: the same 1-clk read latency and the same
   read-first behaviour as before.  Attributes instead (`ram_decomp = "power"`, cascade
   height) were not taken: they cannot be checked without Vivado and the explicit banks map
   the same way in any tool.  `$readmemh` stays per bank: `FW_HEX` is now a path prefix and
   bank b reads `FW_HEX_bb.hex` (1024 words, zero-padded; words past the image were zero in
   hardware and with Verilator's x-initial before).  build.tcl writes the bank files into the
   build directory from the committed `fw/helper_fw.hex`, and fails if the image is larger
   than fw/Makefile's MEM_KB or if MEM_KB differs from ks3_board's HELPER_KB; sim/board's
   Makefile does the same split (awk, MEM_KB from fw/Makefile).  The tb's stack high-water
   check reads the ten banks (`HB(0..9)`; a HELPER_KB change needs that list changed, the
   build fails otherwise).  yosys mapped both versions to 10 RAMB36 (it never had the
   problem); its LUT count for the helper alone grows 1778 -> 1890 (the mux).  **Vivado to
   confirm: util_hier `hlp` = 10 RAMB36 + 0.5 (OSD).**
2. **Per-machine tick: second MMCM chain + BUFGMUX_CTRL, not DRP (decided).**  Dragon 32 =
   2 x 14.31818 MHz, Dragon 64 / Dragon 200 = 2 x 14.218 MHz (the user's boards; ROADMAP).
   DRP reconfiguration of the existing chain would stop clk_sys during the relock of both
   MMCMs (~100 us), and the helper, which triggers the change, runs on clk_sys: it would
   need a clock of its own or a clean stop/resume, the DRP controller would need the 50 MHz
   clock, and the register values (XAPP888 lock and filter tables for two settings of two
   MMCMs) would be hand-computed and checkable only on hardware.  A second complete chain
   (MMCM3 -> MMCM4) runs beside the first; BUFGMUX_CTRLs select clk_sys, clk_pix5, clk_pix
   and clk_pix_ph.  BUFGMUX_CTRL switches on its S pins, which are resynchronised to each
   input inside the buffer, so the select may change asynchronously and, with both inputs
   running, the output never glitches (one stretched low phase); everything on clk_sys,
   helper included, simply keeps running.  Cost: 2 MMCMs (4 of 5 used; VIDEO_FB 3), 1 BUFG
   more, ~25 LUT/FF for the sequencer; Vivado computes and DRC-checks all parameters.  The
   PAL CoCo 2 (14.237534, M7) can't be a third chain in the same bitstream (5 MMCMs), but
   ROADMAP's split investigation gives the CoCo its own bitstream anyway.
3. **Chain B parameters (brute force, BOARD.md limits).**  MMCM3 50 / 2 x 54.125 = 1353.125
   MHz, /47.25 = **28.637566 MHz (+42.0 ppm vs 2 x 14.31818)**, /19 = 71.217 MHz;
   MMCM4 /3 x 40 = 949.561 MHz, /7 = 135.652 MHz clk_pix5, /35 = **27.130326 MHz clk_pix =
   18/19 clk_sys exactly**, clk_pix_ph /35 at 29.571 deg (+3.03 ns).  10 sets reach < 60 ppm,
   all +42.0 ppm with M = 54.125; this one has the highest VCO1 and a low clk_x.  clk_pix is
   **+0.483 % vs CEA 27 MHz: inside the ±0.5 % limit, but only 0.017 % from it** (fixed by the
   crystal and 18/19, not by the chain).  Output 50.3218 Hz (crystal: 50.3197), lines 31.40
   kHz.  A chain sharing MMCM2's parameters would need clk_x = 10 x clk_sys: >= 1240 ppm.
   **Vivado to confirm:** MMCM3 uses fractional M (54.125) and fractional CLKOUT0 (47.25)
   together (chain A has fractional M with an integer CLKOUT0); I know of no rule against it,
   but the DRC/clock report must show 28.638 MHz on mmcm3/CLKOUT0.
4. **Switch sequence (ks3_board, clk_sys; decided).**  `clk_d64` follows `m64` 63 clks
   after it changes; `vid_hold` (TMDS serialiser reset in ks3_top: CLK and CLKDIV come
   through different muxes, which switch at different instants) and the core reset cover
   all 512 clks of `ck_t` (the loader holds the core much longer anyway).  Nothing else is
   reset: the clk_pix side free-runs and the genlock relocks at the first frame start after
   the cold reset, as after any cold reset.  Power-on = Dragon 32 chain (BUFGMUX_CTRL I0, the
   loader's default machine); `machine=d64` switches during the helper's reload before the
   core's release, so the single cold start holds (sim/board rom64: 2 switches, bus traces =
   XRoar d64 then d32, lock acquired twice, never lost).  `por` clears `m64`, so a power
   cycle in sim returns to the Dragon 32 chain, as a real reconfiguration does.
5. **Timing.**  Both chains are analysed (Vivado propagates both clocks through each mux);
   chain A and chain B clocks are `-logically_exclusive`, clk_sys / clk_icap / video stay
   asynchronous groups, the BUFGMUX_CTRL S pins are false paths.  Chain B's clk_sys (34.92
   ns, multicycle 69.8 ns) is the tighter: -0.70 % on every clk_sys path compared with the
   last build (WNS +2.116 ns there: expect ~+1.6..1.9 ns).  The ce multicycle set and ce_excl
   are cell-based and unchanged.
6. **HDMI audio CTS stays 26941 (tie, decided).**  hdmi_tx derives its sample instants from
   CTS and the pixel clock, so the ACR stays exactly consistent with the samples, but a
   Dragon 32 sends 48.34 kHz (+0.70 %) labelled 48 kHz.  A per-machine CTS (27130) would
   need a run-time CTS in hdmi_tx (verified module); sinks regenerate the audio clock from
   the ACR, so this is left as is.  **Hardware to check:** HDMI sound on a Dragon 32 (Tim).
7. **Timers on clk_sys.**  The helper's TIMER, the SD SPI divider, debounce, the diagnostics
   window and the reboot timeout count clk_sys: 0.70 % faster on a Dragon 32.  Nothing
   depends on that precision.  The core's event timing is in ticks (unchanged).
8. **sim/board clocks.**  tb.cpp models the muxes: half periods 18k / 19k units, k = 970
   (Dragon 32) or 977 (Dragon 64), a switch delays both clocks' next edges at unrelated
   instants; VIDEO_FB tests give `--halfs` for the Dragon 64 and the tb scales clk_sys by
   970/977 for the Dragon 32.  All tests now start at the Dragon 32 period: the old 18/19
   units scaled by 970 (with the phase), so the event order is the old one.  The FB tests
   start on the Dragon 32 chain (fb: nominal, fbrate: any, fbfast: repeats, fbslow: drops);
   new `fb64` (in `all`) runs it at the Dragon 64 rate (the pre-pkg2 fb), so both nominal
   rates and both directions of the triple buffer are covered.
9. **Docs**: BOARD.md had the two frame rates swapped ("49.9684 Hz instead of 49.9701 Hz"):
   chain A gives 49.9703 Hz, the 14.218 MHz crystal 49.9677 Hz.  Corrected.

## 2026-10-31 — Dragon 64 IC17 ROM dumps

The tested d64_1.rom (CRC 60A4634C, XRoar "[bad]") differs from XRoar's preferred
dump (84F68BF9, the user's alpha-basic.rom) in 2 bytes only: $BFF0-$BFF1 = "64"
(36 34) instead of 00 00, i.e. the 6809's reserved vector at $FFF0 (someone tagged
the image). Identical on a 6809 (sim/system make d64 with 84F68BF9: all 6 scenarios
PASS, bus identical to XRoar, disk image identical). On an HD6309, $FFF0 is the
illegal-op / divide-by-zero trap vector, so use 84F68BF9 from now on (package 2
ships it; tests should switch to it).

## 2026-10-31 — M7 Tandy CoCo 1/2 (branch m7, from master 07615d7)

1. **Model = XRoar 1.12.1 `-machine cocous`** (coco.c on dragon.c; NTSC, ram 64): dragon_core
   COCO = 1 (COCO_PAL = 1: `-machine coco`; VDG_T1 = 1: coco2b/coco2bus).  64K as one
   RAM_ORG_64Kx1 bank (as the D64; XRoar's 64K power-on pattern checked = the 32K one twice),
   SAM '783 (XRoar takes the '785 only for RAM_ORG_16Kx4, not for its CoCo 2 configs; the
   user's PAL board has a '785 but XRoar wins), relaxed decode on both PIAs, writes to S1-S3
   keep the CPU byte (no unexpanded_dragon32), no printer BUSY pull-up on PIA1 PB0, the 64K
   link PIA0 PB6 <-> PIA1 PB2 (each port B read sees the other's output bit), no ACIA, no
   ROM banking.  ROM = XRoar's two 8K slots as one 16K image: extbas at $8000, bas at $A000.
2. **Keyboard**: dragon_core's `keys[]` stays in Dragon DSCAN codes (the board's PS/2 and
   membrane tables unchanged: both machines have the same legends and XRoar uses the same
   chord table for both); the core wires rows to the CoCo matrix (dkbd.c: row (r+4)%6,
   row 6 kept).  sim/system keys/ghost are bus-identical to XRoar.
3. **Not modelled (as before / XRoar UI-only)**: coco.c's serial printer ROM trap
   (`serial.printchr` breakpoint: skips the bit-banged printer routine when XRoar has a
   symbol table for the ROM; a speed-up trap, not hardware), RAM sizes other than 64K (XRoar
   allows 4/16/32K; the menu shows a fixed "CoCo 2, 64K": "at most a RAM-size option" -
   left out), the CoCo 3, Becker port.
4. **RS-DOS** (rsdos.c + wd279x.c WD2793) in wd2797.v behind RSDOS = 1: FDC at A3 = 1, latch
   at A3 = 0 (D0/D1/D2/D6 drive select, D6 side, D5 inverted = double density + NMI
   enable, D7 HALT enable), no SSO (side from the latch), no length flag (always 256
   bytes: a first version took CR bit 3 as the 2797's length flag -> 512-byte reads,
   fixed), HALT = enable & !DRQ combinational to the CPU like NMI (post-access value at
   e_fall; a write-track or immediate-INTRQ command clears it in its own access), INTRQ
   clears the enable, a latch write enabling NMI with INTRQ pending raises NMI, CoCo
   interleave 5 (xroar.c sets 5 for coco machines; slot s = sector 11 s mod 18 + 1).
   Reset: single density, drive 0 (rsdos_reset's latch_write(0)).  The C-flag side
   compare of the WD2793 is not modelled (RS-DOS never sets C).
5. **Video (NTSC)**: 262 lines x 912 ticks, no padding; HDMI 720x480p genlocked: one input
   line = two 858-px lines, clk_pix = clk_sys x 143/152 exactly; 524 output lines (CEA 525:
   one back-porch line dropped, as PAL 624/625); 240 visible input lines from 14 (active
   38..229 centred); VIC 2.  Clocks: MMCM3 50/2 x 55.125 = 1378.125 MHz, /48.125 =
   28.636364 MHz = 2 x 315/22 exactly (0 ppm), /19 -> MMCM4 x39/3 = 942.93 MHz, /7
   clk_pix5, /35 clk_pix 26.940789 MHz: -0.22 % vs 27 MHz, -0.12 % vs 27/1.001 (CEA
   +-0.5 %), line 31.399 kHz, frame 59.923 Hz.  FB: 858 x 525 at 27.000 MHz (the existing
   MMCM2 setting, 59.94 Hz; one input frame repeated about every 60 s).  15 kHz VGA:
   1716-px lines, 262 lines.
6. **PAL CoCo** (build option D32_COCO_PAL): XRoar padding 16/24 + 256/26, hs_invert to PIA0
   CA1, 576p as the Dragon (V_START 14: XRoar's active area is one line earlier than the
   Dragon's); the user's crystal 2 x 14.237534 MHz: best chain 50 x 25.625 = 1281.25 MHz,
   /45 = 28.472222 MHz (-99.9 ppm; nothing closer exists under the MMCM limits,
   tools/board/mmcm_chain.py), MMCM4 x60/3 = 1348.68, /10, /50 = 26.973684 MHz (18/19).
7. **Artefact colours (decided)**: XRoar's "simple" 2-bit renderer (vo_render_tmpl.c
   render_cmp_2bit, cmp_lut_2bit), not XRoar's default 5-bit LUT (the brief asked for the
   simple one).  Applied on the board's write side in 4-tick groups aligned on tick 254;
   a group whose ticks 0 and 2 are BLACK/WHITE (XRoar's is_black_or_white of the CoCo
   palette: only those two, xroar_palette.c) takes the LUT colour; phase KBRW (XRoar's NTSC
   default, cmp phase 180) or KRBW swaps the blue/orange entries at the palette.  The OSD,
   diagnostics and pause border are excluded.  Built only into CoCo bitstreams (Dragon:
   no logic, no delay); default on for NTSC, off for PAL CoCo; menu row "Artefacts".
   sim/board checks every output frame against a C model of render_cmp_2bit on the core's
   stream (cocoart: PMODE 4 typed in BASIC).  XRoar's renderer runs in its video output
   (no headless dump), so the palette source is documented rather than frame-compared.
8. **CoCo palettes**: XRoar's "ideal" palette with the CoCo's 100 deg chroma lead/lag
   (dragon.c, MC1372) and the NTSC colourspace (PAL CoCo: PAL colourspace), brightness/
   contrast 52 as before (tools/board/xroar_palette.c 100 ntsc / 100 pal).
9. **tracediff**: HAZARD masks are placed through the LINE events (a soft reset re-phases
   the VDG lines, so tick - frame base no longer indexes the dump; CoCo `warm` hit a hazard
   after the reset).  Frame size from the events (262 NTSC lines).
10. **Firmware**: one helper_fw.hex for both families (HW_ROM bit 6 = CoCo, bit 7 = PAL
   CoCo): settings/ROMs in 0:/machines/coco/ (ext=, rom=, dos=, artefact=), "New disk" makes
   a JVC .DSK (35/40/80 tracks; 2-byte header when double-sided).  The firmware grew ~1.1
   KiB: link.ld's stack guard is now 5 KiB (was 6; measured high-water 0.6-1.3 KiB) rather
   than a 44 KiB helper (+1 RAMB36).  core.cfg for the CoCo has no resource= lines (the
   firmware loads a file at a page start only; the two 8K BASIC ROMs share page 12).
11. **Board**: `m64` never set in CoCo builds; the cold reset is the 64K-clear length; chain
   A (Dragon 64) stays instantiated in the CoCo bitstream but is never selected (it still
   gives clk_icap); the helper VIDEO register (0x38) is new.
12. **RS-DOS HALT and the write-track chain**: at the index the WT2B -> WT3 zero-time chain
   step (first track byte, DRQ set) runs one clk after its tick; the HALT seen by the CPU
   counts a pending WT3 step as DRQ set (else the CPU left HALT one cycle late: dskini,
   35 x 1 tracks, found and fixed; now bus-identical over 38.8M cycles).
13. **Diagnostics screen on the NTSC CoCo**: the 36-row template is cut to the 30 rows of
   the 240-line window (tape pins, buttons and the tone line are below it).  Left as is
   (a hardware-test aid; the PAL CoCo and the Dragon show all rows).
14. **Not run at board level for the CoCo**: the SD-card e2e (menu -> RS-DOS disk ->
   write-back), roms (CoCo ROM loading from the card), rec/fmt through the helper.  The
   paths are shared with the Dragon (gated there) and RS-DOS/tape/cartridge are gated in
   sim/system against XRoar; the firmware's CoCo branches (ROM pair load, .DSK New disk,
   Artefacts row) are exercised only by `make coco` (firmware ROM known, card missing).
15. **rom64 gate data**: rom64.script expected the old IC17 dump's CRCs (60A4634C, IC17+IC18
   018AE3D1); since roms/d64_1.rom became 84F68BF9 (31 Oct) they are 84F68BF9 / E6F290DA.
   Harness only; the D64 machine select is bus-identical to XRoar.

## 2026-10-31 — M9.1 OS-9 validation (branch os9, from master 07615d7)

Progress note: docs/progress/os9.md (disks, scenarios, results).

1. **The user's disks.** OS9-1.DSK (= OS9-2) is OS-9 Level One V1.2 (Dragon Data);
   NITR09 (= NITROS64) and NITR0951 (= NITR5164) are NitrOS-9/6809 Level 1 V03.02.05
   (32-column CO32 / 51-column CO51, 40T DS 360K headerless); BASIC09, DYNACALC,
   OS9-RMS, OS9-C-1/-2 are application disks without a boot track.  OS9-3, OS9-131,
   OS9-132, OS9-200 are **not OS-9**: they are Compusense FLEX disks (as FLEXV132).
   There is no OS-9 V2.0 disk (Dragon Data shipped V1.2).  All boot with DragonDOS
   `BOOT` (T0 S3-18 to $2600, "OS", entry $2602); DragonDOS has no `DOS` command.
2. **Bug (fixed): an FDC event's zero-time chain was visible to a CPU read at the
   event's tick.**  XRoar runs an event and its "continue" states at one instant
   (T11 -> V1 -> done; T11 -> T12 -> T13); wd2797.v ran one state per clk, so a
   status or track read with its cycle end at the event tick saw BUSY / TR / TR00
   of before the chain's later states (reported in simulation as "access/event
   ordering not modelled").  DragonDOS never reads then (INTRQ -> NMI); OS-9's
   driver polls status during seeks (V1.2: every 320 ticks), and the first OS-9
   runs diverged there (v12: status 04 vs 05 at cycle 51 142 716; nitro: 05 vs 01).
   Fix: state T11 runs V1, or T12 + T13, in its own clk (tasks `t13`, `v1`; S_T12,
   S_T13, S_V1 still exist for the command chains and the step-delay event).
   Regression: sim/system `make os9 OS9S=seek` (tools/dos/mkdisk.py --seekpoll
   BOOT disk: 34 seeks polled every 17 cycles over all phases; status and TR
   reads land on stepping and final events).  The old RTL fails it (TR 09 vs 08 at
   cycle 4 182 018), the fixed one is identical to XRoar.  Other chains (command
   writes, type II/III ends) are not reachable this way: a command's chain starts
   at the CPU's own write (next access >= 8 ticks later) and the other event
   states schedule rather than continue.
3. **Test plumbing.** OS-9 runs are ~1.2 MB/frame of raw traces: run.sh
   `--gzip-live` writes them gzip'd through FIFOs (the os9 target does the same
   for the tb), and tracediff compares frame dumps one frame at a time (same
   output as before).  Keys typed while OS-9 does disk I/O are lost (IRQ masked
   during transfers) on XRoar and the RTL alike, so the key scripts were planned
   on XRoar with the screen idle.
4. **XRoar doubt (masked, not followed): late fetches with a new GM0.**  NitrOS-9's
   CO51 switches PIA1 to graphics ($F0) mid-line (frame 396, vdgline 206, beam 448).
   XRoar's PIA hook calls `mc6847_set_mode`, which first renders the line so far,
   and its lazy fetch of those 17 bytes happens only then, so `vdg_fetch_handler`
   tags them with the *new* PB4 (¬INT/EXT = GM0): they show as external
   (semigraphics-like) characters.  On hardware the VDG had already fetched and
   displayed them with the old value; the RTL fetches at the true tick (as decided
   in ARCHITECTURE §7) and shows the text.  52 bytes of one frame differ; bus and
   everything else are identical.  xroar-ref patch 0007 marks fetches made inside
   `dragon_update_vdg_mode` with GM0 changed as `HAZARD gm0` (events only), so
   tracediff masks them.  The shared `$D32_REF/xroar-build` was not rebuilt
   (another agent uses it); tools/gates_os9.sh used `$D32_REF/xroar-build-os9`
   (rebuilt at the merge: tools/gates.sh uses `$D32_REF/xroar-build`).
   **To do at merge:** rebuild `xroar-build` with build.sh (0007 changes no
   emulation, only adds HAZARD tags, which can only mask more).
5. **sim/board rom64**: d64_1.rom on master is now 84F68BF9, so rom64.script
   expects that CRC (and the ROM CRC e6f290da).

## 2026-11-17 — Stewart Orchard's tmgtest v1.3 vs XRoar (branch tmgtest, from master 9edd1a3)

Spec: ROADMAP "Validation extras".  Progress note: docs/progress/tmgtest.md.

1. **Setup.** The program (PAL Dragon video timing tests, S. Orchard 2014;
   $D32_REF/tmgtest/tmgtest_v1_3, never committed) is Orchard's own .bin
   (asm6809 2.3.1 build; asm6809 itself is not reachable from here, so the
   .asm is not rebuilt or committed).  `tools/cart/mkcart.py bin` wraps it in
   a plain cartridge that copies it to $4000 (EXEC 49152), the cheapest
   restart-safe load (no tape, no DOS).  sim/system `make tmgtest`: Dragon 32
   and Dragon 64, a key script walks every menu (digit, then a space per
   page, 10 frames each): 61 pages, 910 frames per machine, bus + frames vs
   XRoar (~17 min).  `tmgtest-short`: D32, menus 1, 2, 4 (17 pages).  Skips
   with a message if the .bin is missing; gates.sh hashes the .bin (or its
   absence) into the fingerprint.
2. **Result: identical to XRoar** on both machines (16 199 799 bus cycles and
   910 frames each; only HAZARD-masked bytes of the page redraws differ, as
   everywhere).  No RTL change.  Pages viewed (cropped around the pattern):
   every highlighted area covers the test pattern exactly, except where the
   test itself says otherwise: 8.6 and 9.1-9.6 print "IRQ SUPPRESSED - NO
   ALIGNMENT" and show no highlight; menu 4 (D32 HSYNC count) does not align
   on the 64 and menu 5 (D64 HSYNC count, its 2 x 25 padding lines without
   HS) not on the 32 except 11.6 (both gaps).  So XRoar's PAL padding, D64
   HS inhibit, PIA IRQ and SAM/VDG timing all hold in the core.
3. **Testbench fix (sim/system/tb.cpp).** The first run diverged at frame 403:
   a scripted key release at an FS rise fell on the very tick of an $FF00 read
   (the tests sync to FS).  XRoar runs that tick's events before the read; the
   core sees key changes 5 clks late (dragon_core.v keyboard comment: "only a
   scripted key change at the very tick of a read could show").  On hardware
   keys are asynchronous, so this is stimulus only: tb.cpp now applies a
   frame's scripted keys 6 ticks before its FS rise (VDG pos 906 of scanline
   261, not paused; otherwise at the rise as before) and still logs KEYS at
   the rise.  A read ending 1-5 ticks before a rise would now see the new
   keys early; at R=0 cycle ends fall on the rise or 16 ticks before it, and
   the sim/system gates that script keys were re-run (below).
4. **KS3 board model** (sim/board, one-off, not a gate): page 8.1 (19-phase
   IRQ, phase 1, (A)) typed over PS/2 (`--dos tmg.rom --type 66 'EXEC
   49152|~3'`, 200 frames).  The DOS_LOAD build (HDMI 576p; the plain build
   loads no cartridge): RESULT PASS, the output frames equal the core's, and
   the core's last 25 frames equal XRoar's frame of that page; the pattern
   aligns on the HDMI image.  The FB build (`--fb --halfs 17582 18519`): every
   output frame one whole machine frame in order, the core's frames equal
   XRoar's; its repeat/drop count (13/14 while BASIC's screen is static
   during the typing) fails the nominal-ratio check, which identifies frames
   by content and so needs distinct frames (`make fb` uses --nmi, fbrate
   --want any): not a frame-buffer fault.
5. **Gates** (18 Nov, on master 9edd1a3): sim/system tmgtest-short, tmgtest,
   ghost, cart, warm, d64-short, rate PASS; smoke PASS.

## 2026-11-20 — KS3 first hardware (branch hwfix, from master 210c45a)

Progress note: docs/progress/hwfix.md.  The user's first tests on his KS3
with the 1.0-RC1 package.

1. **Bitstream header.** The RC1 cores did not survive flashing.  Vivado
   2026.1 writes .bit field a as "ks3_top;UserID=0XFFFFFFFF;Version=2026.1;
   SW_CRC=...;SW_HDR_SHA256=<64 hex>" (field a 136 bytes, header 198 bytes;
   the sync word AA995566 at byte 502, 304 bytes into the configuration
   data).  The Next firmware needs a short header and files a flashed core
   under the design name in field a (tbblue firmware cores.c,
   findBitstreamSlot, MAX_BIT_NAME 80), so all four variants collided as
   "ks3_top".  A Discord user's hand-fixed copies confirmed it.  Fix
   (tools/next/package.sh `cores`, our own code): core.bit and core3.bit get
   the Xilinx preamble, a = "d32_<dir>;UserID=0XFFFFFFFF", Vivado's b
   (7a35tcsg324), c (date), d (time), e + length + the configuration data
   unchanged; sync word at ~395.  The package fails if any core in it has
   the sync word past byte 512, a missing or duplicate name, or data
   differing from Vivado's.  On the RC1 bitstreams all 8 files are
   byte-identical to the hand-fixed ones (date/time kept from Vivado).
   Names are permanent: d32_dragon, d32_dragonfb, d32_coco, d32_cocofb.
   Users of RC1 reflash each core into its slot (GUIDE section 3).
2. **ROMs not found.** With the fixed header the core started but found no
   ROMs: the helper read ROMs and settings from volume 0 = SD CS0 only.
   Which physical card is CS0 depends on the board and on NR 0x0A bit 5
   (zxnext.vhd: port_e7 swaps the two CS lines), and the firmware's boot
   card (NextZXOS C:) may be either.  Fix (fw/main.c): mount both, home =
   the first card (0, then 1) with machines/<dragon|coco>/; ROMs,
   d32next.cfg, d32mon.bin from there (`rom_dir`); labels "C: boot card" /
   "D: other card" (browser header "C:/..."); the browser start and New
   disk / New tape use the other card, or home if there is only one.  No
   card with the folder: "No machines/dragon/ on SD: CS0 CS1" on the menu
   (the cards found and searched; "no card").  Console: "vol N (CSn):
   mounted", "home: 1:/machines/dragon/".  Sim: sim/board `romhome` (core
   folder only on CS1, no firmware ROMs: ROMs load from CS1, bus = XRoar;
   then no folder anywhere: the message).  Open: if both cards have the
   folder, CS0 wins (we do not read the boot card or NR 0x0A from the
   firmware).
3. **Power report.** A reviewer's Vivado run showed "Total On-Chip Power
   105.165 W, junction 125 C" (105-130 W in his runs).  It came from his
   own Vivado project (MMCM 27.7 W, I/O 42.6 W: a clock mis-specified
   there), not from our flow.  The user's report_power on the RC1 Dragon
   build's post_route.dcp (build.tcl): 0.769 W total (dynamic 0.694,
   static 0.075), junction 28.7 C at Vivado's default environment (25 C,
   theta-JA 4.8 C/W = medium heat sink + 250 LFM; the KS3 has none: expect
   ~10-15 C more), confidence Low; MMCM 0.483, I/O 0.149, BRAM 0.031,
   clocks 0.012, signals 0.010, logic 0.009 W.  build.tcl now writes
   check_timing.rpt and power.rpt (hierarchical, per clock) after routing
   with `set_operating_conditions -heatsink none -airflow 0`;
   tools/vivado/power.tcl does the same from an existing post_route.dcp.
   On hardware: the menu's XADC line (item 6).
   What to read: docs/BOARD.md "Power estimate".
4. **Evidence for 2 (user, 20 Nov).** With the RC1a package the core opened
   the menu with "d32.rom: missing".  His internal slot holds the bootable
   card (cores, machines/dragon/ with the ROMs), the external slot a card
   with Dragon programs: on the KS3 the internal card is not CS0 (internal
   = CS1, or the swap is active), so our old "Internal" = CS0 label was
   wrong.  The home detection covers it; labels come from the detected home
   card (C:/D:), nothing assumes which CS is internal.
5. **ROM chooser on either card** (in case the detection picks the wrong
   card).  The ROM page's browser lists folders too; Backspace from its
   start folder goes to the card list, then the page.  A ROM outside
   ROM_DIR is saved as "<vol>:/SFN/SFN" (rom=, dos=, ext=, d64rom1/2=;
   ROMN 40 bytes incl. NUL); media_roms opens a value with ':' as a path,
   else ROM_DIR + name; the page and the ROM messages show base names; the
   D64 IC18 name is derived in the file name only.  Sim: romhome run 2
   picks 1:/ROMS/D32.ROM through the card list (loaded, cold reset).
6. **XADC (die temperature, VCCINT, VCCAUX).**  ks3_top instantiates XADC
   with no attributes (default mode: on-chip sensors, calibration,
   averaging; ADCCLK = clk_sys / 2); helper.v reads DRP status registers 0,
   1, 2 in a loop and exposes them as XADC0 (0x48: [15:0] temperature,
   [31:16] VCCINT) and XADC1 (0x4C: [15:0] VCCAUX, [31] valid).  Firmware
   (fw/hw.h xadc_text): T = code * 503.975 / 4096 - 273.15 (0.1 C,
   rounded, 0 below 0 C), V = code * 3 / 4096 (10 mV) on the 12-bit code;
   the menu's main screen row 1 "FPGA 43.2 C, VCCINT 1.00 V, AUX 1.80 V",
   the monitor's io page row 17.  Sim: the testbenches tie xadc_do/xadc_rdy
   to 0, so XADC1 [31] stays 0 and nothing is shown: the gates check only
   that nothing else changed.  Helper RAM: B + D left 3079 bytes for the
   stack (assert 3072; high-water ~880): ROM settings 40 bytes, a shared
   basename_(), the formatter's single digit loop.  yosys (synth_xilinx, Dragon
   build) vs master de16022: LUT 17424 -> 17446 (+22), FF +53 (FDRE +52,
   FDSE +1), INV +17, XADC +1, BRAM and DSP unchanged.


## 2026-11-21 — XADC readings never shown on the KS3 (branch xadcfix, from master 6fcbb43)

1. **Symptom (user, bitstream from 1906e0a).** Menu row 1 empty, so XADC1
   [31] never became 1; Vivado placed the XADC.  Cause: the helper issued
   its first DRP read (DEN) at the first clk_sys edge after configuration,
   with no reset, timeout or retry; a DEN with no DRDY left it waiting for
   ever.  UG480 (v1.9) gives that first DEN no chance: the DRP is locked
   (JTAGLOCKED, "no read or write access ... when JTAGLOCKED is High") for
   up to 10 DCLKs after DCLK becomes active (p. 52), DCLK needs 20 DCLKs to
   resynchronise after configuration (p. 72), and the XADC runs on its own
   oscillator while DCLK is missing (p. 52); clk_sys comes from MMCMs that
   had not locked yet.  The sim tied DRDY low, so it never ran that path.
2. **Fix.** helper.v: the first read 4096 clks after por (locked + 255),
   one read every 4096 clks, a read with no DRDY in 4096 clks is re-issued;
   XADC1 [31] = the last pass read all three non-zero (the status
   registers are 0 until the first averaged conversions).  ks3_top: XADC
   RESET = por (ks3_board xadc_rst; "asynchronous reset of the control
   logic", UG480 table 1-2), so it restarts on a running clk_sys.
   Attributes stay default: default mode monitors the on-chip sensors with
   calibration and 16-sample averaging whatever the other registers say,
   also during configuration (UG480 "Sequencer Modes"); INIT_42's default
   0800h gives ADCCLK = 28.4 / 8 = 3.55 MHz (DS181 table 65: 1-26 MHz;
   the old comment's "/ 2" was wrong).  A JTAG lock (write 0001h to DRP
   address 00h over JTAG) blocks the fabric DRP until unlocked; nothing in
   the Next's IPROG path does that.  The Next's own core (zxnext_top_issue5)
   sets INIT_41 = 00F0h (default mode, all calibration bits) and drives
   RESET/CONVST from its zxnext entity, whose source is not in our copy.
3. **Sim.** tb --xadc N models the DRP (one-clk DEN, DRDY 4 clks later,
   fixed codes A0B0h/5550h/99A0h = 43.2 C/1.00 V/1.80 V; the first N DENs
   dropped; DEN in the 20 clks after por, while pending or longer than one
   clk fails).  New sim/board xadc (xadc.script, --xadc 3): menu row 1 and
   the monitor's io page row 17.  The old reader fails it the way the
   hardware did (one DEN at clk 2, dropped, row 1 empty).

## 2026-11-21 — romsimp: fixed home card, preloaded settings, no ROM defaults (branch romsimp, from master 6fcbb43)

User decisions (21 Nov): the core takes its files from the boot card
without searching and uses the other card only when the user chooses it;
no "split configuration" that needs two particular cards.

1. **Which card the Next boots from (research).**  The boot ROM in the
   zxnext core selects only logical SD0: port 0xE7 = 0xFE / 0xFF, one
   attempt ("Error initializing SD card!"), no fallback to SD1 - in the
   boot ROM images of the MiSTer port (rtl/rom/bootrom.vhd) and of ZEsarUX
   (tbblue_loader.rom), and in the C source of fbelavenuto/TBBlue 1.08
   (ROMs/bootrom ... diskio.c select(): SD_CONTROL = 0xFE; loader mmc.h).
   TBBLUE.FW does the same (src/firmware of the 2.06H distro image in
   ZEsarUX: app/src/ff/diskio.c), and reads core.cfg, resources and the
   core from "/machines/<dir>/" with FatFs, _FS_RPATH 0 (no ".."); a
   missing resource file stops it ("ERROR", for(;;): cores.c
   loadResource); the config block's +32 is "/MACHINES/<dir>/".  In
   zxnext.vhd (pre-3.02.03, MiSTer port) port 0xE7's 0xFE drives
   o_SPI_SS_SD0_n -> issue 5 top sd_cs0_n_o (pin N1, as our ks3.xdc);
   core 3.02.03 (local changelog.md): "Add NR 0x0A bit 5 to swap sd0 and
   sd1" for the issue 5 PCB.  Its source (GitLab) could not be fetched
   (proxy 403 / robots), and the public NextReg docs still call bit 5
   reserved, so its reset value is not confirmed in source.  The KS3
   evidence (item 4 of 2026-11-20: the bootable internal card is CS1)
   fits the swap being active when the boot ROM runs.  The boot ROM runs
   at power-on before TBBLUE.FW or config.ini are read, so no user
   setting can move where TBBLUE.FW comes from; TBBLUE.FW writes NR 0x0A
   from config.ini (mouse bits only in the 2020 source) and could in
   principle change bit 5 before it loads a core - not checkable without
   the current firmware source.  Decision: home = CS1, one constant
   (fw/board_cfg.h BOARD_VOL_TABLE).
2. **Firmware.**  FatFs volume 0 = CS1 = C:, volume 1 = CS0 = D:; the
   search for machines/<family>/ is gone; D: is registered lazily
   (f_mount opt 0) and mounted when the menu first opens (menu_show), or
   by opening a saved "1:/" medium.  Settings: core.cfg
   resource=d32next.cfg,15; main() copies page 15 (up to 4 KiB, to the
   first non-text byte) to the menu-entry area, clearing page 15 as it
   goes (the firmware leaves stale bytes after a resource), when the
   config path equals the family folder; else (fb builds: no resource
   line, no d32next.cfg in their folder) it reads the family folder's
   file.  media_init parses that text (both passes: page 15 may get the
   D64 IC18 ROM in between).  No default ROM names: blank = not chosen
   ("BASIC: not chosen" etc.; a known ROM already in the page is kept, as
   for the testbenches without cards); no usable BASIC ROM: the menu opens
   on the ROM page with "Choose your ROM files".  ROM paths: a bare name =
   the family folder, "/SFN/SFN" elsewhere on C:, "1:/SFN/SFN" on D:
   (shown "D:<name>"); the ROM page's "default (...)" entries are gone.
   Helper stack 3200 -> 3524 bytes (assert 3072 unchanged).
3. **Package / installer.**  core.cfg / core_coco.cfg: no ROM resource=
   lines, resource=d32next.cfg,15; package.sh writes d32next.cfg in the
   family folder (none chosen, or the ROM names in a private package),
   none in the fb folders (and no resource line there); release.sh
   refuses ROMs, ROM resource lines or ROM names.  INSTALL.BAS: asks
   before replacing an existing d32next.cfg, no longer copies one from the
   ROM folder, and after copying ROMs appends the standard names found on
   C: to d32next.cfg (the last line wins; it asks first).
4. **Sims.**  tb.cpp --fwcfg (the firmware's resource: the boot card's
   d32next.cfg into page 15 at power-on and at each restart, via mtools) and
   --cfgpath;
   every SD run has the boot card (internal.img) on CS1 and D: on CS0 with
   d32next.cfg preloaded in page 15 (mkcards.py writes it with the ROM
   names when given ROMs).  romsd: D: never read (sd0: 0 block reads);
   romnone: blank names -> ROM page; romhome: rom=1:/ROMS/D32.ROM loads
   (bus = XRoar) and shows "D:D32.ROM", run 2 = fb config path (settings
   read from C:), ROM chosen on D: through the card list and saved.
5. All four Vivado bitstreams must be rebuilt (helper_fw.hex changed).
6. **Only core3.bit (user decision, 21 Nov 16:24).**  package.sh writes the
   bitstream only as core3.bit (no core.bit copy for older firmware) and
   fails if a core folder holds core.bit or core2.bit, so an issue 2/3/4
   board is never offered a KS3 bitstream (as with core2.bit before).
   Consequence: System/Next 26.11 or later is required on the KS3 (older
   firmware looks for core.bit).  test_install.sh checks it; GUIDE, BOARD,
   README, RELEASE-NOTES updated.
7. **ROM page header (hardware report, RC2a).**  The page's first line showed
   the raw volume path ("1:/machines/dragon/"); it now shows the card letter
   as the browser does ("C:/machines/dragon/").  The same report confirmed
   the boot card on CS1 (volume 1 in the hwfix numbering) and D64 ROMs,
   DragonDOS and TEST.DSK booting.


## 2026-12-01 — VIDEO_FB builds fail on first hardware test (open, parked)

First hardware run of the frame buffer cores (user, 1 Dec; both
d32_dragonfb on a Dragon 32 and d32_cocofb on a CoCo 1; same HDMI monitor
the genlock cores work on).  Photo: 576p50 geometry right (border, text
window in place), core running.  The text window is mostly still green;
the border area is random colours (power-up SRAM content) that shimmer.
NMI+M (menu, core stopped: the OSD stream goes to the third buffer P and
the output shows P) turns the noisy part the right blue, and exiting
brings the green back with the noise.
So the 16-bit SRAM writes and reads work (buffer P is right), and the
fault is in the running path: the border dots of the machine frame are
not reaching the buffers the output shows, or the output alternates with
a buffer that was never written (W/L/R rotation with clk_sys and clk_pix
truly asynchronous, which no sim run has: the tb steps both clocks at a
fixed ratio).  Every sim fb gate passes.
Second report (Simon Goodwin, 1 Dec, his own display, a program with an
orange/green checkerboard and text): the same picture, so not
display-specific.  The 256x192 area is mostly right with noisy lines
through it; the whole border looks random.  User (1 Dec): the border
is drawn correctly underneath and the garbage is on top of everything
(it only stands out more on black than on green).  Lead: the output
shows lines or frames from a never-written buffer some of the time (W/L/R
rotation or the line reader's buffer choice with the clocks truly
asynchronous); check too whether the sim's zero-initialised SRAM (colour
0, green) can hide that in the fb gates.
Second FB bug (from the same report): the output stays blank (lockd =
fb_valid) until the first machine frame rotates, and a core that starts
paused for the ROM menu (no ROM chosen: the menu opens by itself) never
rotates one, so the menu is invisible on HDMI and VGA.  Simon saw a
blank screen, pressed BREAK (closing the unseen menu), and the machine
ran with no ROM: power-up RAM on screen (0xFF = orange SG4 blocks, 0x00 =
@), no keys.  His setup was by hand (files copied to machines/dragonfb,
the ROM as a core.cfg resource for page 0, which the core never reads),
so no ROM was chosen in machines/dragon/d32next.cfg.
User (1 Dec) is considering dropping the FB cores (several testers have
had no trouble with genlock) and revisiting them only if someone's display
can't take the genlock output.  Start then
with a sim that runs clk_pix from its own free-running period (not a
ratio of clk_sys) and checks border dots in every buffer shown.

## 2026-12-01 — Boot card not found on a tester's KS3 (closed: branch bootcard)

Tester Steve (via the user, 1 Dec), Next core 3.02.04 (not 3.03.03): ROMs
copied to C:/machines/dragon/ (Browser shows d32.rom), but the core says
d32.rom is missing; the ROM page shows only "<D: other card>" at a card's
root, i.e. the helper's C: (CS1, fw/board_cfg.h) is not his boot card.
Confirmed (user and Steve, 1 Dec 22:15): Enter on "<D: other card>"
showed his boot card with machines/dragon/ and d32.rom; chosen from there,
everything worked.  Hazards for the fix: the choice was saved as a "1:/"
(D:) path, and the helper writes d32next.cfg to its C: (his other card),
so the save may have failed or gone to that card; after the fix "1:/"
means the real D:, so such a saved path must not survive silently (the
ROM page's missing-file warning is enough).
Cause: NR 0x0A bit 5 (SD swap, Next core 3.02.03+) left in a
different state by 3.02.04 than by 3.03.03 (the user's board, 20 Nov
evidence for "boot card = CS1").  Fix: find the boot card at start-up (the
card with the core's folder, config block +32, e.g. /MACHINES/DRAGON/;
both: CS1 as now).  Same branch: guided installer (ROM folder question
worded as "where are your ROM files now", any file names chosen from a
list and written to d32next.cfg, a summary and next step, LFN folder
names with spaces tested), installer prints the Next core version (REG 1,
REG 14) and recommends 3.03.03, menu footers name the Next keys (Tab =
EXTEND, Esc = BREAK), the helper's slow reboot answer with no ROM chosen
(the board's 9.4 s fallback was hit), GUIDE: tested Next core/NextZXOS,
and a failed settings save shown on the menu (media.c says it only on the
helper console; user confirmed Steve's settings were not saved).

Done (branch bootcard, 2 Dec; firmware, installer and docs only, no rtl/):
* fw/main.c finds the boot card at start-up: each card scores 4 if its
  <core folder>/d32next.cfg (config block +32) is what the firmware
  preloaded in page 15, 2 if core3.bit is there, 1 if it mounts; the
  higher is C: (volume 0), a tie CS1; CS1 is tried first and CS0 is not
  read when CS1 scores 7.  board_vols[].cs is set from it, so C:/D:
  labels, Tab and "1:/" paths follow.  Console: "boot card: CS<n> (CS1 a,
  CS0 b)".  No line on the diagnostics screen (it is RTL).
* A failed d32next.cfg write stays on the menu's status row ("Settings NOT
  saved (C: d32next.cfg)") until a save works.
* Footers name the Next keys (Bksp/DELETE, Esc/BREAK, Tab/EXTEND); EXTEND
  (membrane 40) is Tab in the menu.
* Slow reboot with no ROM chosen: not reproduced in sim (sim/board
  bootcard run 4: long RESET with no ROM chosen, menu closed; the helper
  answers at once: media_poll runs on every main-loop pass, menu open or
  not).  If seen again, note whether the menu or the monitor was open.
* sim/board bootcard: cards swapped (boot card on CS0, tb --fwcfg0), CS0
  only, both cards with the folder (C: = the preload's card), save failure
  and long RESET with no ROM.  mkcards.py's boot card has core3.bit.
* INSTALL.BAS: guided flow, ROM files picked from a list (any names), Next
  core version check; the FB cores are no longer packaged.


## 2026-12-15 — The installer is now INSTALL.NEX (release 1.2)

The entries above that name `INSTALL.BAS` describe the NextBASIC installer
of the 1.0 and 1.1 work. It is gone: release 1.2 ships `INSTALL.NEX`, an
installer written in C (tools/installer/, design in
docs/investigations/installer-c.md), beside the two zips and never inside
them. How to use it: GUIDE.md section 3 (copy the two zips and
`INSTALL.NEX` to one folder on the card, start it from the Browser).
Known limits of the new installer:
* It writes only to C: (the card the Next started from) and needs a
  `machines` folder there. The old installer's "install on the other card"
  and "Tidy" are gone.
* It does not install `FIXCAS.DOT` as a dot command; copy it to `C:/dot`
  (as `FIXCAS`) by hand if wanted (GUIDE.md section 8).
* It writes no `install.log`.
