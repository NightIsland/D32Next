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
