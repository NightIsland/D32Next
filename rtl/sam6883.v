// sam6883.v - SN74LS783 / MC6883 Synchronous Address Multiplexer.
//
// Port of XRoar 1.12.1 src/mc6883.c (c) Ciaran Anscomb, GPLv3.
// VDG mode-transition "glitch" behaviour per Stewart Orchard's research, as
// modelled by XRoar.  Part of D32Next, GPLv3.
//
// All logic runs on clk, qualified by ce (one crystal tick).  "Tick" below
// means a clk with ce=1.  Positions are 0-based within the CPU cycle of
// length n (16/15/8/17/25 ticks).
//
// Ports
//   clk, ce, reset   reset is synchronous; equivalent to mc6883_reset()
//                    (CR=0, FS-rise counter preset, running_fast =
//                    extend_slow_cycle = 0).  The first tick after reset is
//                    a cycle start.  S/Z/V latches are not reset (XRoar
//                    doesn't either).
//   a, rnw           CPU bus.  Sampled only on the cycle_start tick.
//   s                device select.  On the cycle_start tick: decode of a
//                    (combinational); for the rest of the cycle: held.
//   ram_we_n, ras0, ras1, zrow, zcol
//                    = XRoar nWE, RAS0, RAS1, Zrow, Zcol.  Same timing as s.
//                    zrow/zcol are only updated by RAM cycles (as XRoar).
//   cycle_start      strobe, position 0 (first tick after previous e_fall).
//   e_fall           strobe, position n-1 (last tick of the cycle).
//   q_fall           strobe, position n-5 for slow-timed cycles (n=15/16/17/
//                    25), position n-3 for fast cycles (n=8): Q falls a
//                    quarter of a nominal cycle (4 or 2 ticks) before E.
//                    Stretch/shrink of transition cycles is absorbed in the
//                    E-low half.  Not verified against XRoar (XRoar has no Q);
//                    see docs/ISSUES.md.
//   e, q             waveforms, combinational from cycle position:
//                    E high for the last 8 (fast: 4) ticks of the cycle,
//                    Q high for the 8 (fast: 4) ticks ending at q_fall.
//   vdg_fetch        one tick: equivalent to vdg_bytes(1).
//   vrow, vcol       on a vdg_fetch tick: translated address of the current
//                    VDG counter (or zrow/zcol when R1=1), combinational;
//                    otherwise held from the last fetch.  RAM data for the
//                    byte must be read with this address in that tick.
//   hs_n, fs_n       VDG syncs.  An edge is acted on in the tick during which
//                    the new level is first present on the input.
//   ta, trnw         D32Next M10.2 turbo: a second CPU address, decoded
//                    combinationally (any tick) with the latched register
//                    for the glue's turbo memory cycles: ts (S, as s),
//                    tras0 (RAM, bank 0) and tz ({Zcol, Zrow}).
//                    The SAM itself never uses them.
//   wa, wrnw         D32Next M9.2: the address and R/W of the register-write
//                    decode ($FFC0-$FFDF), sampled with a.  = a, rnw on a
//                    plain machine; behind an MMU the CPU's own (unmapped)
//                    access, which is a SAM register write exactly when the
//                    mapped one is (dragon_core "MMU"), so the long register-
//                    write cone (cr_new -> VDG address, b15) does not start
//                    behind the map.
//   cr               control register in XRoar get_register() layout
//                    (V=[2:0], F15..9=[9:3], P=[10], R=[12:11], M=[14:13],
//                    TY=[15]).  On the cycle_start tick of a register write
//                    it already shows the new value.
//
// Ordering within one tick (all evaluated combinationally in that tick):
//   1. cycle start: S/Z/nWE/RAS decode and the cycle-length decision use the
//      control register as it was BEFORE this cycle; then a control-register
//      write is applied, including update_from_register()'s glitch sequence.
//      XRoar does all this in mc6883_mem_cycle() before advancing the clock,
//      i.e. before any event at or after this tick.
//   2. vdg_fetch (vdg_bytes(1)).  XRoar's VDG renders (fetches) up to the
//      current time in do_hs_fall() before it signals HS, so a fetch at the
//      HS tick sees the counter before the clear.
//   3. HS falling edge clear (CLR4/CLR3/CLRN of the new V).
//   4. FS rising edge preset (B15_5 = F>>5 using the new F).  XRoar calls
//      signal_hs before signal_fs in do_hs_fall().
//
// Parameter IS_785: SN74LS785 variant (S table, 16Kx4 RAM).  Implemented as in
// XRoar but only the '783 is used by the Dragon.

`default_nettype none

module sam6883 #(
    parameter IS_785 = 0
) (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,
    input  wire [15:0] a,
    input  wire        rnw,
    output wire [2:0]  s,
    output wire        cycle_start,
    output wire        e_fall,
    output wire        q_fall,
    output wire        e,
    output wire        q,
    output wire        ram_we_n,
    output wire        ras0,
    output wire        ras1,
    output wire [7:0]  zrow,
    output wire [7:0]  zcol,
    input  wire        vdg_fetch,
    output wire [7:0]  vrow,
    output wire [7:0]  vcol,
    input  wire        hs_n,
    input  wire        fs_n,
    output wire [15:0] cr,
    input  wire [15:0] ta,
    input  wire        trnw,
    output wire [2:0]  ts,
    output wire        tras0,
    output wire [15:0] tz,
    input  wire [15:0] wa,
    input  wire        wrnw,
    // snapshot state chain (docs/investigations/snapshots.md): shift while sn_sh
    input  wire        sn_sh,
    input  wire        sn_i,
    output wire        sn_o
);

// Divider configurations (vdg_ydivs/vdg_xdivs/vdg_hclrs)
localparam DIV1 = 2'd0, DIV2 = 2'd1, DIV3 = 2'd2, DIV12 = 2'd3;
// B4 input selection (vcounter[VC_B4].input_from)
localparam B4_FROM_B3 = 2'd0, B4_FROM_XDIV3 = 2'd1, B4_FROM_XDIV2 = 2'd2, B4_FROM_GND = 2'd3;
// B15_5 input selection (vcounter[VC_B15_5].input_from)
localparam B15_FROM_B4 = 3'd0, B15_FROM_YDIV2 = 3'd1, B15_FROM_YDIV3 = 3'd2,
           B15_FROM_YDIV4 = 3'd3, B15_FROM_GND = 3'd4;

function [1:0] ydiv(input [2:0] v);
    case (v)
    3'd0: ydiv = DIV12;
    3'd2: ydiv = DIV3;
    3'd4: ydiv = DIV2;
    default: ydiv = DIV1;
    endcase
endfunction

function [1:0] xdiv(input [2:0] v);
    case (v)
    3'd1: xdiv = DIV3;
    3'd3: xdiv = DIV2;
    default: xdiv = DIV1;
    endcase
endfunction

function [2:0] b15_sel(input [1:0] yd);
    case (yd)
    DIV12: b15_sel = B15_FROM_YDIV4;
    DIV3:  b15_sel = B15_FROM_YDIV3;
    DIV2:  b15_sel = B15_FROM_YDIV2;
    default: b15_sel = B15_FROM_B4;
    endcase
endfunction

function [1:0] b4_sel(input [1:0] xd);
    case (xd)
    DIV3: b4_sel = B4_FROM_XDIV3;
    DIV2: b4_sel = B4_FROM_XDIV2;
    default: b4_sel = B4_FROM_B3;
    endcase
endfunction

// RAM_TRANSLATE_ROW/COL (VRAM_ when cpu=0).  Returns {col, row}.
// msize 0..3 = M; 4 = '785 16Kx4 (M=1 & P).
function [15:0] xlate(input [15:0] ad, input [1:0] m, input p, input cpu);
    reg [2:0] msize;
    reg       ras1_bit;     // A & ram_ras1_bit
    reg [7:0] r1, row, col;
    begin
        msize = (IS_785 != 0 && m == 2'd1 && p) ? 3'd4 : {1'b0, m};
        case (msize)
        3'd0:    begin ras1_bit = ad[12]; row = {1'b0, ad[6:0]}; col = {2'b0, ad[11:6]}; end
        3'd1:    begin ras1_bit = ad[14]; row = {1'b0, ad[6:0]}; col = {1'b0, ad[13:7]}; end
        3'd4:    begin ras1_bit = ad[14]; row = ad[7:0];         col = {1'b0, ad[13:7]}; end
        default: begin ras1_bit = 1'b0;   row = ad[7:0];         col = ad[15:8];         end
        endcase
        r1 = (msize <= 3'd1 && !ras1_bit) ? 8'h80 : 8'h00;    // ram_ras1
        xlate = {col | r1 | ((cpu && msize >= 3'd2 && p) ? 8'h80 : 8'h00), row | r1};
    end
endfunction

// ---------------------------------------------------------------------------
// State

reg  [4:0]  pos = 5'd0;         // tick position within cycle
reg  [4:0]  n_q = 5'd16;        // length of current cycle (latched at start)
reg         running_fast = 1'b0;
reg         extend_slow = 1'b0;
reg  [15:0] cr_q = 16'd0;

reg  [2:0]  s_q = 3'd0;
reg         nwe_q = 1'b1, ras0_q = 1'b0, ras1_q = 1'b0;
reg  [7:0]  zrow_q = 8'd0, zcol_q = 8'd0;
reg  [7:0]  vrow_q = 8'd0, vcol_q = 8'd0;
reg         hs_prev = 1'b1, fs_prev = 1'b1;
reg         sn_q = 1'b0;        // snapshot chain output bit

// vcounter network: values and latched inputs.  Outputs are derived:
// B3_0=b3[3], XDIV2=xdiv2, XDIV3=xdiv3[1], B4=b4, YDIV2=ydiv2, YDIV3=ydiv3[1],
// YDIV4=ydiv4[1], B15_5 and GROUND = 0 (out_mask 0).
reg  [3:0]  b3    /*verilator public_flat_rd*/ = 4'd0;
reg         xdiv2 /*verilator public_flat_rd*/ = 1'b0;
reg  [1:0]  xdiv3 /*verilator public_flat_rd*/ = 2'd0;
reg         b4    /*verilator public_flat_rd*/ = 1'b0;
reg         ydiv2 /*verilator public_flat_rd*/ = 1'b0;
reg  [1:0]  ydiv3 /*verilator public_flat_rd*/ = 2'd0;
reg  [1:0]  ydiv4 /*verilator public_flat_rd*/ = 2'd0;
reg  [10:0] b15   /*verilator public_flat_rd*/ = 11'd0;
reg  [6:0]  vin   /*verilator public_flat_rd*/ = 7'd0;  // inputs: {b15,ydiv4,ydiv3,ydiv2,b4,xdiv3,xdiv2}

// ---------------------------------------------------------------------------
// CPU cycle decode (mc6883_mem_cycle), using the register before this cycle

wire        at_start   = (pos == 5'd0);
wire        old_ty     = cr_q[15];
wire [1:0]  old_r      = cr_q[12:11];
wire        is_ffxx    = (a[15:8] == 8'hff);
wire        is_io0     = is_ffxx && a[7:5] == 3'd0;
wire        is_ram     = !a[15] || (old_ty && !is_ffxx);

// S (also for the turbo address ta, D32Next M10.2)
/* verilator lint_off UNUSEDSIGNAL */
function [2:0] sdec(input [15:0] ad, input rw, input ty);
    reg ff, up;
    begin
        ff = ad[15:8] == 8'hff;
        up = ad[15] && !ff;
        if      (ff && ad[7:5] == 3'd0) sdec = 3'd4;
        else if (ff && ad[7:5] == 3'd1) sdec = 3'd5;
        else if (ff && ad[7:5] == 3'd2) sdec = 3'd6;
        else if (IS_785 != 0 && ff && ad[7:5] == 3'd7 && !rw) sdec = 3'd7;
        else if (ff && ad[7:5] == 3'd7) sdec = 3'd2;
        else if (ff) sdec = 3'd7;
        else if (up && ty && rw) sdec = 3'd0;
        else if (IS_785 != 0 && up && ty) sdec = 3'd7;
        else if (ad[15:13] == 3'd4) sdec = 3'd1;
        else if (ad[15:13] == 3'd5) sdec = 3'd2;
        else if (up) sdec = 3'd3;
        else if (rw) sdec = 3'd0;
        else sdec = 3'd7;
    end
endfunction
/* verilator lint_on UNUSEDSIGNAL */
wire [2:0]  s_new = sdec(a, rnw, old_ty);

// Address translation and RAS with the old M/P.  ras1_bit for RAS selection.
wire [15:0] z_new     = xlate(a, cr_q[14:13], cr_q[10], 1'b1);
wire        small_ram = (cr_q[14:13] == 2'd0) || (cr_q[14:13] == 2'd1 && !(IS_785 != 0 && cr_q[10]));
wire        a_ras1    = (cr_q[14:13] == 2'd0) ? a[12] : (cr_q[14:13] == 2'd1) ? a[14] : 1'b0;

// Turbo decode of ta (M10.2)
assign ts    = sdec(ta, trnw, old_ty);
assign tras0 = (!ta[15] || (old_ty && ta[15:8] != 8'hff)) && !((cr_q[14:13] == 2'd0) ? ta[12] : (cr_q[14:13] == 2'd1) ? ta[14] : 1'b0);
assign tz    = xlate(ta, cr_q[14:13], cr_q[10], 1'b1);

// Cycle length and rate state
wire        fast_cycle = old_r[1] || (old_r == 2'd1 && !(is_ram || is_io0));
reg  [4:0]  n_new;
reg         rf_new, ex_new;
always @* begin
    rf_new = running_fast;
    ex_new = extend_slow;
    if (!running_fast) begin
        if (!fast_cycle) n_new = 5'd16;
        else begin n_new = 5'd15; rf_new = 1'b1; end
    end else if (!fast_cycle) begin
        n_new = extend_slow ? 5'd25 : 5'd17;
        ex_new = 1'b0;
        rf_new = 1'b0;
    end else begin
        n_new = 5'd8;
        ex_new = !extend_slow;
    end
end

wire        reg_write = at_start && wa[15:5] == 11'h7fe && !wrnw;
reg  [15:0] cr_new;
always @* begin
    cr_new = cr_q;
    if (reg_write) cr_new[wa[4:1]] = wa[0];
end

// The strobes and waveforms use n_q, the length latched at the previous
// cycle start, also in the cycle_start tick: there (pos = 0) none of them
// can be true for any length >= 8 (n_q and n_new always are), so this
// equals using this cycle's n_new there, and keeps the CPU address out of
// e_fall's logic cone (D32Next M5h: the e_fall-gated single-cycle paths,
// e.g. the tape recorder, no longer start at the CPU state).
wire        fast8  = (n_q == 5'd8);
wire [4:0]  qf_pos = n_q - (fast8 ? 5'd3 : 5'd5);

assign cycle_start = ce && at_start;
assign e_fall      = ce && pos == n_q - 5'd1;
assign q_fall      = ce && pos == qf_pos;
assign e           = pos >= n_q - (fast8 ? 5'd4 : 5'd8);
assign q           = pos <= qf_pos && pos >= qf_pos - (fast8 ? 5'd3 : 5'd7);

assign s        = at_start ? s_new : s_q;
assign ram_we_n = at_start ? (is_ram ? rnw : 1'b1) : nwe_q;
assign ras0     = at_start ? (is_ram && !a_ras1) : ras0_q;
assign ras1     = at_start ? (is_ram && small_ram && a_ras1) : ras1_q;
assign zrow     = (at_start && is_ram) ? z_new[7:0]  : zrow_q;
assign zcol     = (at_start && is_ram) ? z_new[15:8] : zcol_q;
assign cr       = cr_new;

// ---------------------------------------------------------------------------
// VDG address counter network.  The n_* variables are worked on in order by
// the tasks below (= vcounter_update/vcounter_set with their propagation),
// all within one tick.

reg  [3:0]  n_b3;
reg         n_xdiv2, n_b4, n_ydiv2;
reg  [1:0]  n_xdiv3, n_ydiv3, n_ydiv4;
reg  [10:0] n_b15;
reg  [6:0]  n_vin;
reg  [1:0]  sel_b4;
reg  [2:0]  sel_b15;
reg  [15:0] vaddr;
reg  [15:0] vx;

// Each upd_* is vcounter_update(i): latch new input, count on its falling
// edge, and on a count propagate to the counters fed by this one.
task upd_b15;
    reg ni;
    begin
        case (sel_b15)
        B15_FROM_B4:    ni = n_b4;
        B15_FROM_YDIV2: ni = n_ydiv2;
        B15_FROM_YDIV3: ni = n_ydiv3[1];
        B15_FROM_YDIV4: ni = n_ydiv4[1];
        default:        ni = 1'b0;
        endcase
        if (ni != n_vin[6]) begin
            n_vin[6] = ni;
            if (!ni) n_b15 = n_b15 + 11'd1;
        end
    end
endtask

task upd_ydiv4;
    begin
        if (n_ydiv3[1] != n_vin[5]) begin
            n_vin[5] = n_ydiv3[1];
            if (!n_vin[5]) begin
                n_ydiv4 = n_ydiv4 + 2'd1;
                if (sel_b15 == B15_FROM_YDIV4) upd_b15;
            end
        end
    end
endtask

task upd_ydiv3;
    begin
        if (n_b4 != n_vin[4]) begin
            n_vin[4] = n_b4;
            if (!n_vin[4]) begin
                n_ydiv3 = (n_ydiv3 == 2'd2) ? 2'd0 : n_ydiv3 + 2'd1;
                upd_ydiv4;
                if (sel_b15 == B15_FROM_YDIV3) upd_b15;
            end
        end
    end
endtask

task upd_ydiv2;
    begin
        if (n_b4 != n_vin[3]) begin
            n_vin[3] = n_b4;
            if (!n_vin[3]) begin
                n_ydiv2 = !n_ydiv2;
                if (sel_b15 == B15_FROM_YDIV2) upd_b15;
            end
        end
    end
endtask

task upd_b4;
    reg ni;
    begin
        case (sel_b4)
        B4_FROM_B3:    ni = n_b3[3];
        B4_FROM_XDIV3: ni = n_xdiv3[1];
        B4_FROM_XDIV2: ni = n_xdiv2;
        default:       ni = 1'b0;
        endcase
        if (ni != n_vin[2]) begin
            n_vin[2] = ni;
            if (!ni) begin
                n_b4 = !n_b4;
                if (sel_b15 == B15_FROM_B4) upd_b15;
                upd_ydiv3;
                upd_ydiv2;
            end
        end
    end
endtask

task upd_xdiv3;
    begin
        if (n_b3[3] != n_vin[1]) begin
            n_vin[1] = n_b3[3];
            if (!n_vin[1]) begin
                n_xdiv3 = (n_xdiv3 == 2'd2) ? 2'd0 : n_xdiv3 + 2'd1;
                if (sel_b4 == B4_FROM_XDIV3) upd_b4;
            end
        end
    end
endtask

task upd_xdiv2;
    begin
        if (n_b3[3] != n_vin[0]) begin
            n_vin[0] = n_b3[3];
            if (!n_vin[0]) begin
                n_xdiv2 = !n_xdiv2;
                if (sel_b4 == B4_FROM_XDIV2) upd_b4;
            end
        end
    end
endtask

// vcounter_set(VC_B3_0, v)
task set_b3(input [3:0] v);
    begin
        n_b3 = v;
        if (sel_b4 == B4_FROM_B3) upd_b4;
        upd_xdiv3;
        upd_xdiv2;
    end
endtask

wire [2:0] old_v  = cr_q[2:0];
wire [2:0] new_v  = cr_new[2:0];
wire       fetch  = ce && vdg_fetch;
wire       hs_fall = ce && hs_prev && !hs_n;
wire       fs_rise = ce && !fs_prev && fs_n;

always @* begin
    n_b3 = b3; n_xdiv2 = xdiv2; n_xdiv3 = xdiv3; n_b4 = b4;
    n_ydiv2 = ydiv2; n_ydiv3 = ydiv3; n_ydiv4 = ydiv4; n_b15 = b15; n_vin = vin;
    sel_b4  = b4_sel(xdiv(old_v));
    sel_b15 = b15_sel(ydiv(old_v));

    // 1. update_from_register() (only V affects the counters).  Not gated
    // by ce: the n_* values are only used in ce clks (the flops load on ce,
    // vx on fetch), and ce stays out of this long cone (M10 timing).
    if (reg_write) begin
        if (ydiv(new_v) != ydiv(old_v)) begin
            if (ydiv(new_v) == DIV12 && ydiv(old_v) == DIV3) begin
                sel_b15 = B15_FROM_GND; upd_b15;           // 'glitch'
            end else if (ydiv(new_v) == DIV12 && ydiv(old_v) == DIV2) begin
                sel_b15 = B15_FROM_B4; upd_b15;            // 'glitch'
            end else if (ydiv(new_v) == DIV3 && ydiv(old_v) == DIV12) begin
                sel_b15 = B15_FROM_GND; upd_b15;           // 'glitch'
            end else if (ydiv(new_v) == DIV2 && ydiv(old_v) == DIV12) begin
                sel_b15 = B15_FROM_B4; upd_b15;            // 'glitch'
            end
            sel_b15 = b15_sel(ydiv(new_v));
            upd_ydiv2;
            upd_ydiv3;
            upd_ydiv4;
            upd_b15;
        end
        if (xdiv(new_v) != xdiv(old_v)) begin
            if ((xdiv(new_v) == DIV3 && xdiv(old_v) == DIV2) ||
                (xdiv(new_v) == DIV2 && xdiv(old_v) == DIV3)) begin
                sel_b4 = B4_FROM_GND; upd_b4;              // 'glitch'
            end
            sel_b4 = b4_sel(xdiv(new_v));
            upd_xdiv2;
            upd_xdiv3;
            upd_b4;
        end
    end

    // 2. vdg_bytes(1): address of the current counter, then advance
    vaddr = {n_b15, n_b4, n_b3};
    vx = cr_new[12] ? {zcol, zrow} : xlate(vaddr, cr_new[14:13], cr_new[10], 1'b0);
    if (fetch) begin
        if (n_b3 != 4'd15) set_b3(n_b3 + 4'd1);
        else begin set_b3(4'd15); set_b3(4'd0); end
    end

    // 3. HS falling edge: clear mode from the (new) V
    if (hs_fall) begin
        if (new_v == 3'd7) begin
            // CLRN
        end else if (!new_v[0]) begin
            // CLR4: clear bits 4..1
            n_b3 = 4'd0;
            n_vin[1] = 1'b0;
            n_vin[0] = 1'b0;
            n_vin[2] = 1'b0;
            n_b4 = 1'b0;
            upd_ydiv2;
            upd_ydiv3;
            upd_ydiv4;
            upd_b15;
        end else begin
            // CLR3: clear bits 3..1
            n_b3 = 4'd0;
            upd_xdiv2;
            upd_xdiv3;
            upd_b4;
        end
    end

    // 4. FS rising edge: reset counters, preset B15_5 = F >> 5
    if (fs_rise) begin
        n_b3 = 4'd0; n_xdiv2 = 1'b0; n_xdiv3 = 2'd0; n_b4 = 1'b0;
        n_ydiv2 = 1'b0; n_ydiv3 = 2'd0; n_ydiv4 = 2'd0; n_vin = 7'd0;
        n_b15 = {cr_new[9:3], 4'd0};
    end
end

assign vrow = fetch ? vx[7:0]  : vrow_q;
assign vcol = fetch ? vx[15:8] : vcol_q;

// ---------------------------------------------------------------------------

always @(posedge clk) begin
    if (reset) begin
        pos <= 5'd0;
        running_fast <= 1'b0;
        extend_slow <= 1'b0;
        cr_q <= 16'd0;
        b3 <= 4'd0; xdiv2 <= 1'b0; xdiv3 <= 2'd0; b4 <= 1'b0;
        ydiv2 <= 1'b0; ydiv3 <= 2'd0; ydiv4 <= 2'd0; b15 <= 11'd0; vin <= 7'd0;
        hs_prev <= hs_n;
        fs_prev <= fs_n;
    end else if (ce) begin
        pos <= (pos == n_q - 5'd1) ? 5'd0 : pos + 5'd1;
        if (at_start) begin
            n_q <= n_new;
            running_fast <= rf_new;
            extend_slow <= ex_new;
            cr_q <= cr_new;
            s_q <= s;
            nwe_q <= ram_we_n;
            ras0_q <= ras0;
            ras1_q <= ras1;
            zrow_q <= zrow;
            zcol_q <= zcol;
        end
        if (vdg_fetch) begin
            vrow_q <= vrow;
            vcol_q <= vcol;
        end
        b3 <= n_b3; xdiv2 <= n_xdiv2; xdiv3 <= n_xdiv3; b4 <= n_b4;
        ydiv2 <= n_ydiv2; ydiv3 <= n_ydiv3; ydiv4 <= n_ydiv4; b15 <= n_b15; vin <= n_vin;
        hs_prev <= hs_n;
        fs_prev <= fs_n;
    end
    // snapshot chain (the machine is stopped: ce = 0).  At a boundary the
    // next tick starts a cycle (at_start), which reloads the cycle latches:
    // SNAP-SKIP: s_q nwe_q ras0_q ras1_q zrow_q zcol_q (reloaded at the cycle start after a boundary)
    // SNAP-SKIP: vrow_q vcol_q (VDG fetch address: no fetch in the snap-safe window, vertical blank)
    if (sn_sh) {pos, n_q, running_fast, extend_slow, cr_q, b3, xdiv2, xdiv3, b4, ydiv2, ydiv3, ydiv4,
                b15, vin, hs_prev, fs_prev, sn_q}
            <= {sn_i, pos, n_q, running_fast, extend_slow, cr_q, b3, xdiv2, xdiv3, b4, ydiv2, ydiv3, ydiv4,
                b15, vin, hs_prev, fs_prev};
end
assign sn_o = sn_q;

endmodule

`default_nettype wire
