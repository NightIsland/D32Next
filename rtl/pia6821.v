// pia6821.v - Motorola MC6821 PIA, port of XRoar 1.12.1 mc6821.c (GPLv3).
//
// Time base: everything happens on clk when ce=1 (one crystal tick, see
// ARCHITECTURE.md section 1).  In each ce tick the PIA performs, in order:
//   1. pin events: a change of ca1/cb1 since the previous ce tick is an
//      mc6821_set_cx1() call; a change of a Cx2 external input
//      (ca2_in_sink, cb2_in_source, cb2_in_sink) is an
//      mc6821_update_cx2_state() call
//   2. internal XRoar events due this tick (IRQ delay, Cx2 strobe, Cx2
//      restore), counted in ce ticks from the tick that queued them
//   3. the register access (access=1) or mc6821_reset (reset=1)
// This is XRoar's order for a CPU cycle ending at tick T: events with
// at_tick <= T run before the access.  Pin events come before internal
// events due on the same tick because XRoar's VDG queues its HS/FS events
// 256 or more ticks ahead, so they are earlier in the queue than PIA events,
// which are queued at most 48 ticks ahead.
//
// Pin model (XRoar's sink/source representation, 1 = not pulling):
//   side A: value = out_sink & in_sink                (PIA_VALUE_A)
//   side B: value = (out_source | in_source) & out_sink & in_sink  (PIA_VALUE_B)
//   CA2:    value = ca2_out_sink & ca2_in_sink         (PIA_VALUE_CA2)
//   CB2:    value = (cb2_out_source | cb2_in_source) & cb2_out_sink & cb2_in_sink
// out_sink = OR | ~DDR on both sides; out_source = OR & DDR (B only).
// Reads: PRA = pa_out_sink & pa_in_sink;
//        PRB = (ORB & DDRB) | (PIA_VALUE_B & ~DDRB).
//
// Timing of outputs:
//   dout, irqa/irqb, pa/pb_preread: combinational, valid in the ce clk.
//     dout includes pin and internal events of this tick (e.g. a CA1 edge
//     on the access tick already shows in CRA bit 7).  irqx is XRoar's
//     side.irq after steps 1-2 and before step 3 of this tick, i.e. exactly
//     the value MC6809_IRQ_SET/FIRQ_SET sees if this tick ends a CPU cycle.
//   all other outputs: registered, showing the state after this tick (after
//     the access).  The *_postwrite strobes are high for one clk after the
//     ce tick in which XRoar would call the hook, aligned with the new
//     output values.
// IRQ delay: an active Cx1/Cx2 edge with the IRQ enabled, processed at tick
//   t, queues XRoar's irq_event at t+14 (EVENT_US(1) = 14 ticks), unless one
//   is already queued.  irqx is then high from tick t+14 (combinational, so
//   a CPU cycle ending at t+14 sees it).  The flag bit (CRx bit 7/6) is set
//   at tick t itself.  piafix (28 Nov, hardware over XRoar): at t+14 irqx
//   rises only if the interrupt is still enabled; XRoar 1.12.1 raises it
//   unconditionally, so a disable between t and t+14 left irqx stuck high
//   (DragonDOS disables PIA0's FS IRQ in the cycle of the FS edge: SYNC then
//   never waits for a whole sector, Julian Brown's overrun report).  A flag
//   cleared by a port read in that window still gives the IRQ, as on the
//   hardware (Stewart Orchard's tmgtest 8.7 / 9.7, FS IRQ phase 7/19).
//   XRoar reference patch 0010 does the same.
`default_nettype none

module pia6821 (
    input  wire       clk,
    input  wire       ce,
    input  wire       reset,         // mc6821_reset (synchronous, needs ce)
    // CPU interface: access = e_fall & chip select, in a ce clk
    input  wire       access,
    input  wire       rnw,
    input  wire [1:0] rs,            // A1..A0
    input  wire [7:0] din,
    output wire [7:0] dout,          // read value (comb, valid with access)
    // port A (pull-up side): only sinks
    input  wire [7:0] pa_in_sink,    // a.in_sink: 0 = external pulls low
    output wire [7:0] pa_out_sink,   // a.out_sink
    // port B (push-pull side)
    input  wire [7:0] pb_in_source,  // b.in_source: 1 = external drives high
    input  wire [7:0] pb_in_sink,    // b.in_sink:   0 = external pulls low
    output wire [7:0] pb_out_source, // b.out_source
    output wire [7:0] pb_out_sink,   // b.out_sink
    // control lines
    input  wire       ca1,           // level; changes processed per ce tick
    input  wire       cb1,
    input  wire       ca2_in_sink,   // a.cx2_in_sink (XRoar default 1)
    input  wire       cb2_in_source, // b.cx2_in_source (XRoar default 0)
    input  wire       cb2_in_sink,   // b.cx2_in_sink (XRoar default 1)
    output wire       ca2_out_sink,
    output wire       cb2_out_source,
    output wire       cb2_out_sink,
    output wire       irqa,          // comb, see above
    output wire       irqb,
    // hook strobes
    output wire       pa_preread,    // comb: this access reads PRA
    output wire       pb_preread,    // comb: this access reads PRB
    output wire       pa_postwrite,  // reg: DDRA/PRA written or reset
    output wire       pb_postwrite,  // reg: DDRB/PRB written or reset
    output wire       ca_postwrite,  // reg: CRA written or CA2 output changed
    output wire       cb_postwrite,  // reg: CRB written or CB2 output changed
    // register state (debug / snapshot); crx includes flag bits 7,6
    output wire [7:0] ddra, ora, cra,
    output wire [7:0] ddrb, orb, crb,
    // snapshot state chain (docs/investigations/snapshots.md): shift while sn_sh
    input  wire       sn_sh,
    input  wire       sn_i,
    output wire       sn_o
);
    wire [7:0] dout_a, dout_b;
    wire       sn_a;
    assign dout = rs[1] ? dout_b : dout_a;

    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0] a_osrc_unused;        // side A out_source is ignored by XRoar
    wire       a_cx2_osrc_unused;
    /* verilator lint_on UNUSEDSIGNAL */

    pia6821_side #(.IS_B(0)) side_a (
        .clk(clk), .ce(ce), .reset(reset),
        .acc(access & ~rs[1]), .rs0(rs[0]), .rnw(rnw), .din(din), .dout(dout_a),
        .in_source(8'hff), .in_sink(pa_in_sink),
        .out_source(a_osrc_unused), .out_sink(pa_out_sink),
        .cx1_pin(ca1), .cx2_in_source(1'b1), .cx2_in_sink(ca2_in_sink),
        .cx2_out_source(a_cx2_osrc_unused), .cx2_out_sink(ca2_out_sink),
        .irq(irqa), .data_preread(pa_preread),
        .data_postwrite(pa_postwrite), .control_postwrite(ca_postwrite),
        .ddr_o(ddra), .or_o(ora), .cr_o(cra),
        .sn_sh(sn_sh), .sn_i(sn_i), .sn_o(sn_a));

    pia6821_side #(.IS_B(1)) side_b (
        .clk(clk), .ce(ce), .reset(reset),
        .acc(access & rs[1]), .rs0(rs[0]), .rnw(rnw), .din(din), .dout(dout_b),
        .in_source(pb_in_source), .in_sink(pb_in_sink),
        .out_source(pb_out_source), .out_sink(pb_out_sink),
        .cx1_pin(cb1), .cx2_in_source(cb2_in_source), .cx2_in_sink(cb2_in_sink),
        .cx2_out_source(cb2_out_source), .cx2_out_sink(cb2_out_sink),
        .irq(irqb), .data_preread(pb_preread),
        .data_postwrite(pb_postwrite), .control_postwrite(cb_postwrite),
        .ddr_o(ddrb), .or_o(orb), .cr_o(crb),
        .sn_sh(sn_sh), .sn_i(sn_a), .sn_o(sn_o));
endmodule

// One side of the PIA (struct MC6821_side).  IS_B selects the B-side
// differences: read value formula, and write strobe (+16/+48) instead of
// read strobe (+8/+24).
/* verilator lint_off DECLFILENAME */
module pia6821_side #(parameter IS_B = 0) (
    input  wire       clk, ce, reset,
    input  wire       acc, rs0, rnw,
    input  wire [7:0] din,
    output reg  [7:0] dout,
    input  wire [7:0] in_source, in_sink,
    output wire [7:0] out_source, out_sink,
    input  wire       cx1_pin, cx2_in_source, cx2_in_sink,
    output wire       cx2_out_source, cx2_out_sink,
    output reg        irq,
    output wire       data_preread,
    output reg        data_postwrite = 1'b0,
    output reg        control_postwrite = 1'b0,
    output wire [7:0] ddr_o, or_o, cr_o,
    input  wire       sn_sh, sn_i,
    output wire       sn_o
);
    // XRoar state; power-on values = mc6821_allocate followed by the
    // mc6821_reset that XRoar's machine start performs
    reg [5:0] cr = 6'd0;
    reg [7:0] ddr = 8'd0, orr = 8'd0;
    reg       cx1 = 1'b0, cx2 = 1'b0;
    reg       irq1 = 1'b0, irq2 = 1'b0;   // irq1_received (0x80), irq2_received (0x40)
    reg       irq_r = 1'b0;               // side->irq
    reg       osrc = 1'b0, osnk = 1'b1;   // cx2_out_source, cx2_out_sink
    // queued XRoar events: flag + ticks remaining - 1
    reg       irq_q = 1'b0, stb_q = 1'b0, rst_q = 1'b0;
    reg [3:0] irq_cnt = 4'd0;
    reg [4:0] stb_cnt = 5'd0;
    reg [5:0] rst_cnt = 6'd0;
    // previous pin levels, for detecting XRoar's set_cx1 / update calls
    reg       cx1_prev = 1'b0, cx2_isrc_prev = IS_B ? 1'b0 : 1'b1, cx2_isnk_prev = 1'b1;
    reg       sn_q = 1'b0;                // snapshot chain: this side's output bit

    assign out_source     = orr & ddr;
    assign out_sink       = orr | ~ddr;
    assign cx2_out_source = osrc;
    assign cx2_out_sink   = osnk;
    assign ddr_o = ddr;
    assign or_o  = orr;
    assign cr_o  = {irq1, irq2, cr};
    assign data_preread = acc & ~rs0 & rnw & cr[2];

    reg [5:0] n_cr;
    reg [7:0] n_ddr, n_or;
    reg       n_cx1, n_cx2, n_irq1, n_irq2, n_irq, n_osrc, n_osnk;
    reg       n_irq_q, n_stb_q, n_rst_q;
    reg [3:0] n_irq_cnt;
    reg [4:0] n_stb_cnt;
    reg [5:0] n_rst_cnt;
    reg       n_dpost, n_cpost;
    reg [7:0] pval;

    // mc6821_update_cx2_state(side, level), on the n_* state
    task update_cx2(input lvl);
        begin
            if (n_cr[5])
                n_irq2 = 1'b0;
            else if (lvl != n_cx2) begin
                n_cx2 = lvl;
                if (n_cr[4] == lvl) begin
                    n_irq2 = 1'b1;
                    if (n_cr[3]) begin
                        if (!n_irq_q) begin n_irq_q = 1'b1; n_irq_cnt = 4'd13; end
                    end else
                        n_irq = 1'b0;   // irq = cr & 0x80, always 0
                end
            end
        end
    endtask

    always @* begin
        n_cr = cr; n_ddr = ddr; n_or = orr;
        n_cx1 = cx1; n_cx2 = cx2; n_irq1 = irq1; n_irq2 = irq2; n_irq = irq_r;
        n_osrc = osrc; n_osnk = osnk;
        n_irq_q = irq_q; n_stb_q = stb_q; n_rst_q = rst_q;
        n_irq_cnt = irq_cnt; n_stb_cnt = stb_cnt; n_rst_cnt = rst_cnt;
        n_dpost = 1'b0; n_cpost = 1'b0;

        // 1a. mc6821_set_cx1()
        if (cx1_pin != cx1_prev && cx1_pin != cx1) begin
            n_cx1 = cx1_pin;
            if (cr[1] == cx1_pin) begin
                if (cr[5:3] == 3'b101) begin   // strobe with "Cx1 restore" (XRoar: 0x28)
                    n_osrc = 1'b1; n_osnk = 1'b1; n_cpost = 1'b1;
                end
                n_irq1 = 1'b1;
                if (cr[0]) begin
                    if (!irq_q) begin n_irq_q = 1'b1; n_irq_cnt = 4'd13; end
                end else
                    n_irq = 1'b0;               // irq = cr & 0x40, always 0
            end
        end
        // 1b. mc6821_update_cx2_state() after the glue changed Cx2 inputs
        if (cx2_in_source != cx2_isrc_prev || cx2_in_sink != cx2_isnk_prev)
            update_cx2((n_osrc | cx2_in_source) & n_osnk & cx2_in_sink);

        // 2. internal events due now (queued on an earlier tick)
        if (irq_q) begin
            if (irq_cnt == 4'd0) begin   // piafix: only if still enabled (XRoar IRQ1/IRQ2_ENABLED)
                n_irq = cr[0] | (cr[3] & ~cr[5]); n_irq_q = 1'b0;
            end
            else n_irq_cnt = irq_cnt - 4'd1;
        end
        if (stb_q) begin
            if (stb_cnt == 5'd0) begin n_osrc = 1'b0; n_osnk = 1'b0; n_cpost = 1'b1; n_stb_q = 1'b0; end
            else n_stb_cnt = stb_cnt - 5'd1;
        end
        if (rst_q) begin
            if (rst_cnt == 6'd0) begin n_osrc = 1'b1; n_osnk = 1'b1; n_cpost = 1'b1; n_rst_q = 1'b0; end
            else n_rst_cnt = rst_cnt - 6'd1;
        end

        // values seen by the CPU at this tick
        irq = n_irq;
        pval = (out_source | in_source) & out_sink & in_sink;
        if (rs0)
            dout = {n_irq1, n_irq2, cr};
        else if (!cr[2])
            dout = ddr;
        else if (IS_B)
            dout = (orr & ddr) | (pval & ~ddr);
        else
            dout = out_sink & in_sink;

        // 3. reset or register access
        if (reset) begin
            n_cr = 6'd0; n_ddr = 8'd0; n_or = 8'd0;
            n_cx1 = 1'b0; n_osnk = 1'b1; n_cx2 = 1'b0; n_irq = 1'b0;
            n_osrc = 1'b0;   // B only in XRoar; side A's osrc is unobservable
            n_dpost = 1'b1;
        end else if (acc) begin
            if (!rs0) begin
                if (rnw) begin
                    if (cr[2]) begin
                        n_irq1 = 1'b0; n_irq2 = 1'b0; n_irq = 1'b0;
                        if (!IS_B && cr[5:4] == 2'b10) begin   // read strobe
                            n_stb_q = 1'b1; n_stb_cnt = 5'd7;
                            if (!cr[3]) n_rst_q = 1'b0;
                            else begin n_rst_q = 1'b1; n_rst_cnt = 6'd23; end
                        end
                    end
                end else begin
                    if (!cr[2])
                        n_ddr = din;
                    else begin
                        n_or = din;
                        if (IS_B && cr[5:4] == 2'b10) begin    // write strobe
                            n_stb_q = 1'b1; n_stb_cnt = 5'd15;
                            if (!cr[3]) n_rst_q = 1'b0;
                            else begin n_rst_q = 1'b1; n_rst_cnt = 6'd47; end
                        end
                    end
                    n_dpost = 1'b1;
                end
            end else if (!rnw) begin
                // write_cr()
                n_cr = din[5:0];
                if (din[5]) n_irq2 = 1'b0;
                if (din[0])
                    n_irq = n_irq | n_irq1;
                else if (din[5:3] == 3'b001 || din[5:3] == 3'b011)
                    n_irq = n_irq | n_irq2;
                else
                    n_irq = 1'b0;
                // Cx2 direction / level
                if (din[5]) begin
                    n_osrc = din[4] ? din[3] : 1'b1;
                    n_osnk = n_osrc;
                end else begin
                    n_osrc = 1'b0; n_osnk = 1'b1;
                    update_cx2(cx2_in_source & cx2_in_sink);
                end
                n_cpost = 1'b1;
            end
        end
    end

    always @(posedge clk) begin
        data_postwrite    <= ce & n_dpost;
        control_postwrite <= ce & n_cpost;
        if (ce) begin
            cr <= n_cr; ddr <= n_ddr; orr <= n_or;
            cx1 <= n_cx1; cx2 <= n_cx2; irq1 <= n_irq1; irq2 <= n_irq2; irq_r <= n_irq;
            osrc <= n_osrc; osnk <= n_osnk;
            irq_q <= n_irq_q; stb_q <= n_stb_q; rst_q <= n_rst_q;
            irq_cnt <= n_irq_cnt; stb_cnt <= n_stb_cnt; rst_cnt <= n_rst_cnt;
            cx1_prev <= cx1_pin; cx2_isrc_prev <= cx2_in_source; cx2_isnk_prev <= cx2_in_sink;
        end
        // snapshot chain (the machine is stopped: ce = 0)
        // SNAP-SKIP: data_postwrite control_postwrite (one-clk strobes: 0 while stopped)
        if (sn_sh) {cr, ddr, orr, cx1, cx2, irq1, irq2, irq_r, osrc, osnk, irq_q, stb_q, rst_q,
                    irq_cnt, stb_cnt, rst_cnt, cx1_prev, cx2_isrc_prev, cx2_isnk_prev, sn_q}
                <= {sn_i, cr, ddr, orr, cx1, cx2, irq1, irq2, irq_r, osrc, osnk, irq_q, stb_q, rst_q,
                    irq_cnt, stb_cnt, rst_cnt, cx1_prev, cx2_isrc_prev, cx2_isnk_prev};
    end
    assign sn_o = sn_q;
endmodule
/* verilator lint_on DECLFILENAME */

`default_nettype wire
