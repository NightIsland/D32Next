// dragon_core.v - Dragon 32 machine glue (D32Next, GPLv3).
//
// Board-agnostic Dragon 32 (unexpanded, 32K) built from mc6809i, sam6883,
// vdg6847 and two pia6821, wired as XRoar 1.12.1 dragon/dragon.c +
// dragon32.c (c) Ciaran Anscomb.  Reference: docs/ARCHITECTURE.md sections 4-6.
//
// Clocking: everything on clk, qualified by ce = one crystal tick (sim: ce=1).
// Tick numbering (as tools/xroar-ref): the first ce clk after reset is tick 0
// (the VDG is at scanline 0, pos 0).  The SAM is held for that one tick, so
// its first cycle covers ticks 1..16 and ends (e_fall) at tick 16.
//
// CPU cycle (XRoar cpu_cycle): the SAM decodes A at cycle start; the e_fall
// clk is the cycle end T: all tick-T events have happened (combinationally,
// in the modules), the CPU's IRQ/FIRQ pipeline takes the PIA outputs of that
// clk (see the D32Next notes in mc6809i.v), then the transfer happens:
//   read : S0 RAM (bank 0 only; RAS1 = absent bank -> $FF), S1/S2 ROM,
//          S3 cartridge ROM (A13..0) if fitted, S4/S5 PIA0/PIA1 (A2
//          ignored: relaxed decode, unexpanded D32), S3 without a cartridge,
//          S6 (P2: a ROM cartridge doesn't drive it) and S7: data bus
//          unchanged (XRoar leaves CPU->D as it was).
//   write: S1/S2 (and S3 with a cartridge) put the ROM byte on the bus
//          (XRoar write_byte with unexpanded_dragon32), S4/S5 PIA write; RAM
//          written when the SAM drives nWE low with RAS0, with the bus value.
// cyc_* outputs report each cycle in the e_fall clk: the value actually
// transferred (XRoar CPU->D after the cycle).
//
// Memory: 64 KiB dual-port RAM array (32K used: index {Zcol[6:0], Zrow},
// as ram.c with RAM_ORG_32Kx1; A15 mirrors in M=2 maps).  Port A (CPU) reads
// every clk with the SAM's held Zrow/Zcol (data ready by e_fall, cycles are
// >= 8 ticks) and writes at e_fall; port B is addressed by Vrow/Vcol in the
// vdg_fetch clk, data in the next clk.  16 KiB BASIC ROM and 16 KiB
// cartridge ROM, each with a load port.
//
// Ports
//   rom_we/rom_addr/rom_din  ROM loader (any time; BASIC at $8000-$BFFF)
//   cart_we/cart_addr/cart_din  cartridge ROM loader (any time; $C000-$FEFF
//                 via S=3, A13..0; an 8 KiB image must be loaded twice, as
//                 XRoar mirrors it)
//   cart_present  a ROM cartridge is fitted (XRoar cart type "rom"; EXTMEM
//                 never asserted, P2/S=6 not decoded)
//   cart_autorun  its CART line drives PIA1 CB1 as XRoar's autorun model: set
//                 to 0, 1, 0, 1, ... at ticks k*1431818 (k >= 1, EVENT_MS(100))
//                 counted from the cold reset; else CART stays low
//   reset_warm    the Dragon reset button = XRoar machine reset(soft): at the
//                 end of the CPU cycle in which it is high (or the next cycle
//                 end, if it pulses between them) the CPU, both PIAs and the
//                 SAM are reset; RAM, ROMs, the VDG, the CART timer and the
//                 sound state are kept.  The next bus cycle is the reset dead
//                 cycle ($FFFF), then the vector fetch, as after a cold boot.
//                 Held high, it resets at every cycle end.  See "Warm reset".
//   keys[r*8+c]   1 = key at PIA0 PA row r, PB column c pressed (Dragon
//                 layout: XRoar scan code = r*8+c, e.g. SHIFT = 55)
//   joy_axis      4 x 16-bit XRoar axis values {port1 y, port1 x, port0 y,
//                 port0 x}; 16'd32767 = XRoar with no joystick
//   joy_fire      fire buttons (pull PA0/PA1 rows)
//   cas_in        cassette level >= 0.5 (XRoar with no tape: 0.5 -> 1)
//   pixel..hs_n   VDG outputs (see vdg6847.v)
//   dac, sbs_*, mux_*, cas_motor  audio/cassette state as XRoar's sound and
//                 tape hooks see it
`default_nettype none

module dragon_core #(
    parameter RAM_INIT = ""            // sim: $readmemh image of the 32K bank
) (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,
    input  wire        reset_warm,
    input  wire        rom_we,
    input  wire [13:0] rom_addr,
    input  wire [7:0]  rom_din,
    input  wire        cart_we,
    input  wire [13:0] cart_addr,
    input  wire [7:0]  cart_din,
    input  wire        cart_present,
    input  wire        cart_autorun,
    input  wire [55:0] keys,
    input  wire [63:0] joy_axis,
    input  wire [1:0]  joy_fire,
    input  wire        cas_in,
    output wire [3:0]  pixel,
    output wire        pix_valid,
    output wire        line_start,
    output wire        frame_start,
    output wire        burst,
    output wire        pix_blank,
    output wire        in_padding,
    output wire        hs_n,
    output wire        fs_n,
    output wire [5:0]  dac,
    output wire        sbs_enabled,
    output wire        sbs_level,
    output wire        mux_enabled,
    output wire [1:0]  mux_source,
    output wire        cas_motor,
    output wire        cyc_end,
    output wire [15:0] cyc_addr,
    output wire        cyc_rnw,
    output wire [7:0]  cyc_data,
    output wire        irq,
    output wire        firq,
    output wire [15:0] sam_cr,
    output wire [7:0]  vmode
);

// ---------------------------------------------------------------------------
// Reset phasing: the SAM (and so the CPU) starts one tick after the VDG.
// The CPU gets extra e_fall strobes during reset (nRESET=0) and at tick 0
// (nRESET=1), leaving it in its RESET state with /RESET latched high, so its
// first bus cycle is the $FFFF dead cycle ending at tick 16.

reg started = 1'b0;
always @(posedge clk)
    if (reset) started <= 1'b0;
    else if (ce) started <= 1'b1;


wire        e_fall, q_fall, cycle_start;
wire [2:0]  s;
wire        ram_we_n, ras0, ras1_unused;
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0]  zrow, zcol, vrow, vcol;    // Zcol/Vcol bit 7: beyond the 32K bank
/* verilator lint_on UNUSEDSIGNAL */
wire        vdg_fetch;
wire [15:0] a;
wire        rnw;
wire [7:0]  cpu_dout;
reg  [7:0]  rd;
reg  [7:0]  dbus = 8'hff;              // XRoar CPU->D

// Bus state of the current cycle, captured at cycle start (A, R/W and the
// write data are valid from then on).  The transfer logic uses these
// registers rather than the CPU outputs so that there is no combinational
// path CPU -> SAM/PIA -> CPU D input (Verilator UNOPTFLAT).
reg  [1:0]  a_cyc = 2'd0;
reg         rnw_cyc = 1'b1;
reg  [7:0]  dout_cyc = 8'd0;
reg  [2:0]  s_cyc = 3'd2;
reg         ras0_cyc = 1'b0;

// Warm reset (XRoar dragon_reset(soft) after a CPU step, i.e. after the cycle
// ending at tick R): mc6821_reset x2, mc6883_reset, mc6809_reset.  XRoar's
// soft reset also calls mc6847_reset() (scanline 0, HS fall re-phased); that
// is a model artefact (the MC6847 has no reset pin) and vdg6847.v has no such
// mode, so the VDG keeps running (docs/ISSUES.md M4a).
//   CPU: nRESET is low at the e_fall of R (the cycle completes and latches as
//        usual, rnRESET <= 0), then one extra e_fall in the next clk with
//        nRESET high puts it in its RESET state with /RESET latched high (as
//        the cold path does).  With ce = 1 that clk is also the SAM's next
//        cycle start, which still sees the old state's address, so the bus
//        is forced to the reset dead cycle ($FFFF read) there.
//   SAM: reset in the clk of R; its next cycle starts at R+1.
//   PIA: reset in the clk of R (after XRoar's events at R; the PIA output
//        registers then change for R+1, which the VDG treats as a change at R),
//        except when the cycle at R read that PIA: XRoar's read side effects
//        (flag clear) come before the reset, and pia6821.v gives reset
//        priority over the access, so that PIA is reset at the next tick.
reg        warm_req = 1'b0, warm_d = 1'b0;
reg  [1:0] pia_late = 2'b00;
wire       warm  = e_fall & (warm_req | reset_warm);
wire [1:0] pia_rd = {s_cyc == 3'd5, s_cyc == 3'd4} & {2{rnw_cyc}};
always @(posedge clk) begin
    warm_req <= !reset && (warm_req | reset_warm) && !e_fall;
    warm_d   <= warm;
    if (warm) pia_late <= pia_rd;
    else if (ce) pia_late <= 2'b00;
end
wire [15:0] a_bus   = warm_d ? 16'hffff : a;
wire        rnw_bus = rnw | warm_d;
always @(posedge clk)
    if (cycle_start) begin
        a_cyc <= a_bus[1:0]; rnw_cyc <= rnw_bus; dout_cyc <= cpu_dout;
        s_cyc <= s; ras0_cyc <= ras0;
    end

// D32Next TEST ONLY: scripted CPU lines {HALT, NMI, FIRQ, IRQ} (1 = asserted),
// written by sim/system/tb.cpp through Verilator's public access (cputest
// stimulus, matching tools/xroar-ref patch 0003).  Nothing in the RTL drives
// it, so it is constant 0 in synthesis and the core is unchanged.
reg [3:0] tst_lines /*verilator public_flat_rw*/ = 4'd0;

/* verilator lint_off PINCONNECTEMPTY */
mc6809i cpu (
    .D(rnw_cyc ? rd : dout_cyc), .DOut(cpu_dout), .ADDR(a), .RnW(rnw),
    .clk(clk), .e_fall(e_fall | reset | (ce & ~started) | warm_d), .q_fall(q_fall),
    .BS(), .BA(), .nIRQ(~(irq | tst_lines[0])), .nFIRQ(~(firq | tst_lines[1])), .nNMI(~tst_lines[2]),
    .AVMA(), .BUSY(), .LIC(), .nHALT(~tst_lines[3]), .nRESET(~(reset | warm)), .nDMABREQ(1'b1),
    .RegData());

sam6883 sam (
    .clk(clk), .ce(ce), .reset(reset | ~started | warm),
    .a(a_bus), .rnw(rnw_bus), .s(s),
    .cycle_start(cycle_start), .e_fall(e_fall), .q_fall(q_fall), .e(), .q(),
    .ram_we_n(ram_we_n), .ras0(ras0), .ras1(ras1_unused), .zrow(zrow), .zcol(zcol),
    .vdg_fetch(vdg_fetch), .vrow(vrow), .vcol(vcol),
    .hs_n(hs_n), .fs_n(fs_n), .cr(sam_cr));
/* verilator lint_on PINCONNECTEMPTY */

// ---------------------------------------------------------------------------
// Memories

reg [7:0] ram [0:65535];
reg [7:0] rom [0:16383];
reg [7:0] cart [0:16383];
reg [7:0] ram_q, vdata, rom_q, cart_q;
initial if (RAM_INIT != "") $readmemh(RAM_INIT, ram, 0, 32767);

wire       cart_s = s_cyc == 3'd3 && cart_present;
wire [7:0] xfer = (s_cyc == 3'd1 || s_cyc == 3'd2) ? rom_q : cart_s ? cart_q : dout_cyc;   // write cycle bus value

always @(posedge clk) begin
    ram_q <= ram[{1'b0, zcol[6:0], zrow}];
    vdata <= ram[{1'b0, vcol[6:0], vrow}];
    if (e_fall && !ram_we_n && ras0) ram[{1'b0, zcol[6:0], zrow}] <= xfer;
    rom_q <= rom[a[13:0]];
    if (rom_we) rom[rom_addr] <= rom_din;
    cart_q <= cart[a[13:0]];
    if (cart_we) cart[cart_addr] <= cart_din;
end

// CART line (XRoar cart_rom_attach/do_firq, autorun): a toggle every
// EVENT_MS(100) = 1431818 ticks from machine creation (= our cold reset),
// starting with level 0.  Register values hold the level for the current tick.
localparam [20:0] CART_T = 21'd1431818;
reg [20:0] cart_cnt = 21'd0;
reg        cart_tgl = 1'b0, cart_lvl = 1'b0;
always @(posedge clk)
    if (reset) begin
        cart_cnt <= 21'd0; cart_tgl <= 1'b0; cart_lvl <= 1'b0;
    end else if (ce) begin
        cart_cnt <= cart_cnt == CART_T - 21'd1 ? 21'd0 : cart_cnt + 21'd1;
        if (cart_cnt == CART_T - 21'd1) begin
            cart_tgl <= 1'b1;
            if (cart_tgl) cart_lvl <= ~cart_lvl;
        end
    end
wire cart_firq = cart_lvl & cart_autorun & cart_present;

// ---------------------------------------------------------------------------
// PIAs

wire [7:0] p0_dout, p0_pa_out_sink, p0_pb_out_source, p0_pb_out_sink;
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0] p1_dout, p1_pa_out_sink, p1_pb_out_source, p1_pb_out_sink;   // PA1-0, PB2/PB0 outputs unused
/* verilator lint_on UNUSEDSIGNAL */
wire       p0_ca2, p0_cb2_src, p0_cb2_snk, p1_ca2, p1_cb2_src, p1_cb2_snk;
wire       p0_irqa, p0_irqb, p1_irqa, p1_irqb;
wire [7:0] p0_pa_in_sink, p0_pb_in_source, p0_pb_in_sink;
wire [7:0] p1_pb_in_source, p1_pb_in_sink;

// CB1 = FS.  XRoar's PIA0 CB1 latch is 0 at power-on and its first FS event
// is the fall at 209760, which is therefore not an edge: present FS to the
// PIA only once it has been low.  CA1 = HS: XRoar's latch rises at tick 64
// (mc6847_unpause); here it rises at tick 1, which nothing can observe.
reg fs_seen_low = 1'b0;
always @(posedge clk)
    if (reset) fs_seen_low <= 1'b0;
    else if (ce && !fs_n) fs_seen_low <= 1'b1;

/* verilator lint_off PINCONNECTEMPTY */
pia6821 pia0 (
    .clk(clk), .ce(ce), .reset(reset | (warm & ~pia_rd[0]) | pia_late[0]),
    .access(e_fall && s_cyc == 3'd4), .rnw(rnw_cyc), .rs(a_cyc), .din(dout_cyc), .dout(p0_dout),
    .pa_in_sink(p0_pa_in_sink), .pa_out_sink(p0_pa_out_sink),
    .pb_in_source(p0_pb_in_source), .pb_in_sink(p0_pb_in_sink),
    .pb_out_source(p0_pb_out_source), .pb_out_sink(p0_pb_out_sink),
    .ca1(hs_n & started), .cb1(fs_n & fs_seen_low),
    .ca2_in_sink(1'b1), .cb2_in_source(1'b0), .cb2_in_sink(1'b1),
    .ca2_out_sink(p0_ca2), .cb2_out_source(p0_cb2_src), .cb2_out_sink(p0_cb2_snk),
    .irqa(p0_irqa), .irqb(p0_irqb),
    .pa_preread(), .pb_preread(), .pa_postwrite(), .pb_postwrite(),
    .ca_postwrite(), .cb_postwrite(),
    .ddra(), .ora(), .cra(), .ddrb(), .orb(), .crb());

pia6821 pia1 (
    .clk(clk), .ce(ce), .reset(reset | (warm & ~pia_rd[1]) | pia_late[1]),
    .access(e_fall && s_cyc == 3'd5), .rnw(rnw_cyc), .rs(a_cyc), .din(dout_cyc), .dout(p1_dout),
    .pa_in_sink({7'h7f, ~cas_in}), .pa_out_sink(p1_pa_out_sink),
    .pb_in_source(p1_pb_in_source), .pb_in_sink(p1_pb_in_sink),
    .pb_out_source(p1_pb_out_source), .pb_out_sink(p1_pb_out_sink),
    .ca1(1'b0), .cb1(cart_firq),            // printer ACK: none; CART
    .ca2_in_sink(1'b1), .cb2_in_source(1'b0), .cb2_in_sink(1'b1),
    .ca2_out_sink(p1_ca2), .cb2_out_source(p1_cb2_src), .cb2_out_sink(p1_cb2_snk),
    .irqa(p1_irqa), .irqb(p1_irqb),
    .pa_preread(), .pb_preread(), .pa_postwrite(), .pb_postwrite(),
    .ca_postwrite(), .cb_postwrite(),
    .ddra(), .ora(), .cra(), .ddrb(), .orb(), .crb());
/* verilator lint_on PINCONNECTEMPTY */

assign irq  = p0_irqa | p0_irqb;
assign firq = p1_irqa | p1_irqb;

// PIA_VALUE_CA2/CB2 with the Cx2 inputs above
wire p0_ca2_v = p0_ca2;
wire p0_cb2_v = p0_cb2_src & p0_cb2_snk;
wire p1_cb2_v = p1_cb2_src & p1_cb2_snk;

// ---------------------------------------------------------------------------
// Keyboard (XRoar dragon_keyboard_update + keyboard_read_matrix, ghosting
// included) and joystick comparator (joystick_update).  XRoar recomputes the
// port inputs before every PIA0 port read; computing them combinationally is
// equivalent.

reg [7:0] kcol [0:7];   // keyboard_column[c]: bit r clear = (r,c) pressed
reg [7:0] krow [0:6];   // keyboard_row[r]:    bit c clear = (r,c) pressed
reg [7:0] row_source, row_sink, col_source, col_sink;
integer   ki, kj, kp;
always @* begin
    for (ki = 0; ki < 8; ki = ki + 1) begin
        kcol[ki] = 8'hff;
        for (kj = 0; kj < 7; kj = kj + 1) kcol[ki][kj] = ~keys[kj*8 + ki];
    end
    for (kj = 0; kj < 7; kj = kj + 1) krow[kj] = ~keys[kj*8 +: 8];
    row_source = p0_pa_out_sink;
    row_sink   = p0_pa_out_sink & ~{6'd0, joy_fire};
    col_source = p0_pb_out_source;
    col_sink   = p0_pb_out_sink;
    // "repeat until no change": 9 passes always suffice and extra passes
    // are no-ops
    for (kp = 0; kp < 9; kp = kp + 1)
        for (ki = 0; ki < 8; ki = ki + 1)
            if ((~row_sink & ~kcol[ki]) != 8'd0) begin
                col_sink[ki] = 1'b0;
                row_sink = row_sink & kcol[ki];
            end
    for (kp = 0; kp < 9; kp = kp + 1)
        for (kj = 0; kj < 7; kj = kj + 1)
            if ((~col_sink & ~krow[kj]) != 8'd0) begin
                row_sink[kj] = 1'b0;
                col_sink = col_sink & krow[kj];
            end
    for (ki = 0; ki < 8; ki = ki + 1) begin
        if (!col_sink[ki]) row_sink = row_sink & kcol[ki];
        if (col_source[ki]) row_source = row_source | ~kcol[ki];
    end
    for (kj = 0; kj < 7; kj = kj + 1) begin
        if (!row_sink[kj]) col_sink = col_sink & krow[kj];
        if (row_source[kj]) col_source = col_source | ~krow[kj];
    end
end

wire [15:0] js_value  = joy_axis[{p0_cb2_v, p0_ca2_v}*16 +: 16];
wire [15:0] dac_value = {p1_pa_out_sink[7:2], 2'b10, 8'h00};
assign p0_pa_in_sink   = {js_value >= dac_value, row_sink[6:0]};
assign p0_pb_in_source = col_source;
assign p0_pb_in_sink   = col_sink;

// ---------------------------------------------------------------------------
// PIA1 port B inputs: PB0 printer BUSY (pull-up source; no printer = not
// busy = sink), PB1 single-bit sound feedback, PB2 RAM size (32K: sink).
//
// Feedback (sound.c sound_update -> single_bit_feedback): pin pulled low
// when sbs_enabled || bus_level >= 0.3, else pulled high.  bus_level is a
// pure function of the sound state except with mux and SBS both disabled,
// where it holds.  XRoar recomputes it on every change of that state, so
// evaluating it every tick is equivalent.  Before the first sound_update
// with the feedback delegate attached (first FS rise, or first change) the
// pin has XRoar's default connection (no source, no sink).  Thresholds
// computed with XRoar's float arithmetic.
assign dac         = p1_pa_out_sink[7:2];
assign sbs_enabled = !(p1_pb_out_source[1] ^ p1_pb_out_sink[1]);
assign sbs_level   = p1_pb_out_source[1] & p1_pb_out_sink[1];
assign mux_enabled = p1_cb2_v;
assign mux_source  = {p0_cb2_v, p0_ca2_v};
assign cas_motor   = p1_ca2;

wire [10:0] snd_state = {sbs_enabled, sbs_level, mux_enabled,
                         mux_enabled ? mux_source : 2'd0,
                         (mux_enabled && mux_source == 2'd0) ? dac : 6'd0};
reg  [10:0] snd_prev = 11'd0;
reg         snd_valid = 1'b0, bus_hi = 1'b0, fs_prev = 1'b1;
reg         bus_hi_new;
always @* begin
    bus_hi_new = bus_hi;
    if (mux_enabled)
        case (mux_source)
        2'd0:    bus_hi_new = !sbs_enabled ? dac >= 6'd17 : sbs_level ? dac >= 6'd3 : dac >= 6'd28;
        2'd1:    bus_hi_new = 1'b1;           // tape (any level)
        default: bus_hi_new = 1'b0;           // cartridge / AY: silent
        endcase
    else if (sbs_enabled)
        bus_hi_new = sbs_level;
end
wire fb_low = sbs_enabled | bus_hi;

always @(posedge clk) begin
    if (reset) begin
        snd_prev <= 11'd0; snd_valid <= 1'b0; bus_hi <= 1'b0; fs_prev <= 1'b1;
    end else if (ce) begin
        snd_prev <= snd_state;
        fs_prev <= fs_n;
        bus_hi <= bus_hi_new;
        if (snd_state != snd_prev || (fs_n && !fs_prev)) snd_valid <= 1'b1;
    end
end

assign p1_pb_in_source = {5'd0, 1'b0, snd_valid & ~fb_low, 1'b1};
assign p1_pb_in_sink   = {5'h1f, 1'b0, ~(snd_valid & fb_low), 1'b0};

// ---------------------------------------------------------------------------
// VDG: mode from PIA1 PB7..3 (dragon_update_vdg_mode), ¬INT/EXT = GM0 inside

assign vmode = {p1_pb_out_source[7:3] & p1_pb_out_sink[7:3], 3'd0};

vdg6847 vdg (
    .clk(clk), .ce(ce), .reset(reset),
    .gm(vmode[6:4]), .ag(vmode[7]), .css(vmode[3]),
    .vdg_fetch(vdg_fetch), .vdata(vdata),
    .hs_n(hs_n), .fs_n(fs_n),
    .pixel(pixel), .pix_valid(pix_valid), .line_start(line_start),
    .frame_start(frame_start), .burst(burst), .pix_blank(pix_blank),
    .in_padding(in_padding), .pal(1'b1), .pal_hs_inhibit(1'b0));

// ---------------------------------------------------------------------------
// Data transfer at cycle end

always @* begin
    case (s_cyc)
    3'd0:    rd = ras0_cyc ? ram_q : 8'hff;   // RAS1: bank absent on a 32K machine
    3'd1,
    3'd2:    rd = rom_q;
    3'd3:    rd = cart_present ? cart_q : dbus;
    3'd4:    rd = p0_dout;
    3'd5:    rd = p1_dout;
    default: rd = dbus;                   // P2 (S6) / no device
    endcase
end

always @(posedge clk)
    if (e_fall) dbus <= rnw_cyc ? rd : xfer;

assign cyc_end  = e_fall;
assign cyc_addr = a;
assign cyc_rnw  = rnw_cyc;
assign cyc_data = rnw_cyc ? rd : xfer;

endmodule

`default_nettype wire
