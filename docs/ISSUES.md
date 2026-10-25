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
