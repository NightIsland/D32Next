// cas_fast.v - fast tape loading (D32Next tapefast, GPLv3): XRoar 1.12.1's
// tape "fast" ROM intercepts (tape.c fast_motor_on, fast_sync_leader,
// fast_tape_p0_wait_p1, fast_bitin, fast_cbin and the routines they replay:
// motor_on_delay, sample_cas, tape_wait_p0/p1, tape_cmp_p0/p1_1200, L_BDC3,
// sync_leader, tape_wait_2p, bitin, cbin) (c) Ciaran Anscomb, GPL.
// Design: docs/investigations/tape-fast.md.
//
// Trap: at the CPU's BOUNDARY (XRoar's instruction_hook point; bw && bnd, as
// the debug unit) with PC = one of the five configured ROM addresses while
// `allow` (enabled, a tape present, the motor on, 1x, ROM 0 mapped: the
// core).  From that tick until the boundary after the trap's RTS the CAS
// player is held (`hold`; XRoar: machine time stands still in the
// handler); the boundary that ends the trap is the first tick it runs again.
// Meanwhile CPU reads at PC .. PC+48 are answered with `sub_d` (sub = 1):
//   +0  LDA >var x 8          pwcount, bcount, bphase, mincw1200, minpw1200,
//                             maxpw1200, motor_delay (2 bytes): latched as
//                             the CPU reads them (`rdat` at its strobe)
//   +24 BRA *                 until the engine is done; the switch to the
//                             rest happens only at that BRA's boundary
//   +24 LDA #pw  STA >pw  LDA #bc  STA >bc  LDA #bp  STA >bp
//       LDA #a   LDX #x   ANDCC #cc  ORCC #cc  RTS     (XRoar's op_rts)
// A, X and CC end as XRoar leaves them (entry values from the CPU at the
// trap: A changes only for CBIN, X only for the motor delay); B, Y, U, DP
// are untouched.  The engine replays XRoar's routine with its cycle counts
// (`sk`, CPU cycles) and advances the tape at each simulated PIA read by sk
// x 16 ticks through the player's fast-forward port (XRoar
// do_skip_read_time), then by the rest at the end; `lvl`/`eot` are XRoar's
// in_pulse (eot: < 0, the player has stopped at the end of the tape).  A
// read whose skip ends inside the running pulse (sk x 16 < its remaining
// width) leaves the level as it is: the skip is kept and applied with the
// next one (advancing is additive), so such a sample takes 2 clks.
// Every flop changes only in ce clks (ce = the core's cep).
//
// Opcode check (chk: Dragon 64 in 64K mode, whose BASIC runs from RAM and
// may have been replaced): the trap's first read, the opcode fetch at PC, is
// answered with the real byte unless it is BASIC's (`ops`, by kind), and
// then the trap ends at once (`bad`): the CPU runs on unchanged.  The player
// was held from the boundary to that fetch (kk ticks); it is brought level
// with the fast-forward port (ff_n: the held ticks up to the forward's own
// clk, +1 if the forward crosses a pulse end and so takes a clk more), so
// the tape is where it would have been without the trap.  Its level changes
// in those ticks show late, but the CPU reads no PIA before it is level.
`default_nettype none

module cas_fast (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,         // cold or warm reset: no trap
    input  wire        allow,         // traps enabled now (see above)
    input  wire        short_ldr,     // XRoar short_leader: skip motor delay and leader sync
    input  wire        dragon,        // XRoar initial_motor_delay 5 (Dragon), else 0 (CoCo)
    input  wire        chk,           // check the first opcode byte (see above)
    input  wire [39:0] ops,           // ... BASIC's, {CBIN, BITIN, p0_wait_p1, sync_leader, motor_on_delay}
    input  wire [79:0] pcs,           // {CBIN, BITIN, p0_wait_p1, sync_leader, motor_on_delay}
    input  wire [55:0] vas,           // {motor_delay, maxpw1200, minpw1200, mincw1200, bphase, bcount, pwcount} ($00xx)
    input  wire        bw,            // boundary window (dragon_core dbg_bwin)
    input  wire        bnd,           // CPU BOUNDARY
    input  wire [15:0] pc,
    input  wire [7:0]  a_in, cc_in,   // CPU registers (at the boundary)
    input  wire [15:0] x_in,
    input  wire        cs,            // CPU strobe (cycle end)
    input  wire        rnw,           // of the cycle ending
    input  wire [15:0] addr,          // CPU address (current cycle)
    input  wire [7:0]  rdat,          // read data of the cycle ending (before the substitution)
    output wire        sub,           // read at addr is answered with sub_d
    output reg  [7:0]  sub_d,
    output wire        hold,          // CAS player held
    output reg         ff_go = 1'b0,  // CAS player fast-forward by ff_n ticks
    output reg  [23:0] ff_n = 24'd0,
    input  wire        ff_busy,
    input  wire        p_active,      // CAS player: a pulse is running (else end of tape)
    input  wire        p_level,
    input  wire [22:0] p_cnt          // its remaining ticks - 1 (XRoar in_pulse_width - 1)
);

localparam [4:0] IDLE = 5'd0, ADV = 5'd1, ADW = 5'd2, W_S = 5'd3, W_C = 5'd4, P0 = 5'd5, P1 = 5'd6,
                 C0 = 5'd7, C1 = 5'd8, B0 = 5'd9, B1 = 5'd10, K0 = 5'd11, K1 = 5'd12, K2 = 5'd13,
                 Y_DED = 5'd14, Y_DEF = 5'd15, Y_DEFp = 5'd16, Y_DF3 = 5'd17, Y_DF3p = 5'd18,
                 Y_DFF = 5'd19, Y_DFFp = 5'd20, Y_E03 = 5'd21, Y_E03p = 5'd22, Y_E0D = 5'd23,
                 M0 = 5'd24, FIN = 5'd25, DONE = 5'd26;

reg         on /*verilator public_flat_rd*/ = 1'b0, run = 1'b0, go = 1'b0, fin /*verilator public_flat_rd*/ = 1'b0;
reg  [2:0]  kind /*verilator public_flat_rd*/ = 3'd0;              // 0 motor delay, 1 sync leader, 2 p0_wait_p1, 3 BITIN, 4 CBIN
reg  [15:0] pc0 = 16'd0;
reg  [7:0]  pw /*verilator public_flat_rd*/ = 8'd0, bc /*verilator public_flat_rd*/ = 8'd0, bp /*verilator public_flat_rd*/ = 8'd0, mincw = 8'd0, minpw = 8'd0, maxpw = 8'd0, ra = 8'd0, cc = 8'd0, ph = 8'd0;
reg  [6:0]  byt = 7'd0;                // CBIN: the bits so far (the newest in [6])
reg  [15:0] md = 16'd0, rx = 16'd0;
reg  [19:0] sk = 20'd0;               // XRoar skip_ncycles
reg  [4:0]  st = IDLE, adr = IDLE, wr = IDLE, pr = IDLE, cr = IDLE, br = IDLE;
reg         wt = 1'b0, pt = 1'b0, ct = 1'b0;   // W: level that ends the wait; PAIR: first; CMP: p1 (1) / p0 (0)
reg  [3:0]  nbit = 4'd0;
reg         lvl = 1'b0, eot = 1'b0;
reg         ok = 1'b0, cu = 1'b0;      // opcode checked (or no check); catching the player up
reg  [7:0]  kk = 8'd0;                 // ticks held before the opcode fetch

// trap entry and exit at the boundary window
reg  [2:0]  hk;
always @* begin
    hk = 3'd7;
    if (pc == pcs[79:64]) hk = 3'd4;
    if (pc == pcs[63:48]) hk = 3'd3;
    if (pc == pcs[47:32]) hk = 3'd2;
    if (pc == pcs[31:16]) hk = 3'd1;
    if (pc == pcs[15:0])  hk = 3'd0;
end
wire at   = bw && bnd;
wire ends = on && fin && at;
wire hit  = allow && at && (!on || ends) && hk != 3'd7;   // (a trap PC right after a trap: XRoar traps it too)
wire [7:0] op  = ops[kind * 8 +: 8];
wire       vf  = on && !ok && cs && rnw && addr == pc0;             // the opcode fetch at PC
wire       bad = vf && rdat != op;
wire [8:0] kn  = {1'b0, kk} + 9'd2;                                    // held ticks up to the forward's clk
assign hold = (on && !ends) || hit || (cu && (ff_go || ff_busy));

// substituted code
wire [15:0] off = addr - pc0;
assign sub = on && off < 16'd49;
always @* case (off[5:0])
    6'd0:  sub_d = ok || rdat == op ? 8'hb6 : rdat;                  // LDA > (or the real byte)
    6'd3, 6'd6, 6'd9, 6'd12, 6'd15, 6'd18, 6'd21: sub_d = 8'hb6;
    6'd2:  sub_d = vas[7:0];
    6'd5:  sub_d = vas[15:8];
    6'd8:  sub_d = vas[23:16];
    6'd11: sub_d = vas[31:24];
    6'd14: sub_d = vas[39:32];
    6'd17: sub_d = vas[47:40];
    6'd20: sub_d = vas[55:48];
    6'd23: sub_d = vas[55:48] + 8'd1;
    6'd24: sub_d = go ? 8'h86 : 8'h20;                              // LDA # / BRA
    6'd25: sub_d = go ? pw : 8'hfe;
    6'd26, 6'd31, 6'd36: sub_d = 8'hb7;                             // STA >
    6'd28: sub_d = vas[7:0];
    6'd29, 6'd34, 6'd39: sub_d = 8'h86;                             // LDA #
    6'd30: sub_d = bc;
    6'd33: sub_d = vas[15:8];
    6'd35: sub_d = bp;
    6'd38: sub_d = vas[23:16];
    6'd40: sub_d = ra;
    6'd41: sub_d = 8'h8e;                                           // LDX #
    6'd42: sub_d = rx[15:8];
    6'd43: sub_d = rx[7:0];
    6'd44: sub_d = 8'h1c;                                           // ANDCC #
    6'd45, 6'd47: sub_d = cc;
    6'd46: sub_d = 8'h1a;                                           // ORCC #
    6'd48: sub_d = 8'h39;                                           // RTS
    default: sub_d = 8'h00;                                         // (the extended addresses' high bytes)
endcase

// XRoar op_sub / op_add / op_clr (N Z V C, H for add) and its branch tests
/* verilator lint_off BLKSEQ */
function [7:0] f_sub(input [3:0] c, input [7:0] v1, input [7:0] v2);   // c: CC [7:4]
    reg [8:0] r;
    begin r = {1'b0, v1} - {1'b0, v2}; f_sub = {c, r[7], r[7:0] == 8'd0, v1[7] ^ v2[7] ^ r[7] ^ r[8], r[8]}; end
endfunction
/* verilator lint_on BLKSEQ */
wire [7:0] dec_bc = bc - 8'd1;
wire [8:0] adr60  = {1'b0, dec_bc} + 9'h060;                         // L_BE03: DEC bcount; LDA; ADDA #$60
wire [7:0] cc_ad  = {cc[7:6], dec_bc[4] ^ adr60[4], cc[4], adr60[7], adr60[7:0] == 8'd0,
                     dec_bc[7] ^ adr60[7] ^ adr60[8], adr60[8]};           // T_H, T_NZVC8 (v2 = $60: bit 7 0, bit 4 0)
wire [8:0] mx     = {1'b0, pw} - {1'b0, maxpw};                         // L_BDC3: CMPB <maxpw; BHI
wire [7:0] cc_bit = f_sub(cc[7:4], pw - 8'd1, mincw);                        // bitin: DECB; CMPB <mincw
wire [7:0] inc_bc = bc + 8'd1;
wire [7:0] cc_mn  = f_sub(cc[7:4], pw, minpw);                         // L_BDC3: CMPB <minpw
wire [7:0] cc_60  = f_sub(cc[7:4], inc_bc, 8'h60);                     // L_BDF3: INC bcount; LDA; CMPA #$60
wire       bhi    = !(cc[2] | cc[0]);


// SNAP-SKIP: * (fast tape: not exact by design; idle between traps: snap_ok needs !hold, also with the motor on)
always @(posedge clk)
    if (reset) begin
        on <= 1'b0; run <= 1'b0; go <= 1'b0; fin <= 1'b0; st <= IDLE; ff_go <= 1'b0; cu <= 1'b0;
    end else if (ce) begin
        ff_go <= 1'b0;
        if (ends) on <= 1'b0;
        kk <= kk + 8'd1;
        if (vf) ok <= 1'b1;
        if (bad) begin                                                  // not BASIC: no trap
            on <= 1'b0; cu <= 1'b1; ff_go <= 1'b1;
            ff_n <= {15'd0, kn} + ({15'd0, kn} > {1'b0, p_cnt} + 24'd1 ? 24'd1 : 24'd0);
        end
        if (cu && !ff_go && !ff_busy) cu <= 1'b0;
        if (hit) begin
            on <= 1'b1; run <= 1'b0; go <= 1'b0; fin <= 1'b0; kind <= hk; pc0 <= pc; st <= IDLE;
            ok <= !chk; kk <= 8'd1;
            ra <= a_in; rx <= x_in; cc <= cc_in; sk <= 20'd0; lvl <= p_level; eot <= !p_active;
        end
        if (on && cs && rnw) begin                                       // the CPU's reads of the variables
            if (addr == {8'h00, vas[7:0]})   pw <= rdat;
            if (addr == {8'h00, vas[15:8]})  bc <= rdat;
            if (addr == {8'h00, vas[23:16]}) bp <= rdat;
            if (addr == {8'h00, vas[31:24]}) mincw <= rdat;
            if (addr == {8'h00, vas[39:32]}) minpw <= rdat;
            if (addr == {8'h00, vas[47:40]}) maxpw <= rdat;
            if (addr == {8'h00, vas[55:48]}) md[15:8] <= rdat;
            if (addr == {8'h00, vas[55:48]} + 16'd1) md[7:0] <= rdat;
        end
        if (on && at && pc == pc0 + 16'd48) fin <= 1'b1;               // at the RTS (the boundary after it ends the trap)
        if (on && at && pc == pc0 + 16'd24) begin
            if (!run) begin
                run <= 1'b1;
                st <= kind == 3'd0 ? M0 : kind == 3'd1 ? (short_ldr ? FIN : Y_DED) :
                      kind == 3'd2 ? W_S : kind == 3'd3 ? B0 : K0;
                wt <= 1'b0; wr <= FIN; br <= FIN;                        // (p0_wait_p1: tape_wait_p1)
                ph <= 8'd0;
            end
            if (run && st == DONE) go <= 1'b1;
        end
        if (on && run) case (st)
        ADV: begin ff_go <= 1'b1; ff_n <= {sk, 4'd0}; sk <= 20'd0; st <= ADW; end   // do_skip_read_time (16 ticks a cycle)
        ADW: if (!ff_go && !ff_busy) begin lvl <= p_level; eot <= !p_active; st <= adr; end
        // tape_wait_p0 (wt = 1: until in_pulse) / tape_wait_p1 (wt = 0)
        W_S: begin                                                      // BSR, INC, LDB; then the PIA read
                sk <= sk + 20'd18; pw <= pw + 8'd1;
                if (eot || {sk + 20'd18, 4'd0} > {1'b0, p_cnt}) begin adr <= W_C; st <= ADV; end
                else st <= W_C;                                         // within the pulse: level as it is, the skip kept for later
             end
        W_C: if (eot) st <= wr;
             else if (lvl == wt) begin sk <= sk + 20'd15; st <= wr; end  // RORB RTS, Bcc, RTS
             else begin sk <= sk + 20'd10; st <= W_S; end
        // tape_wait_p0_p1 (pt = 1) / tape_wait_p1_p0 (pt = 0): BSR first; returns to pr
        P0:  begin sk <= sk + 20'd7; wt <= pt; wr <= P1; st <= W_S; end
        P1:  if (eot) st <= pr; else begin wt <= !pt; wr <= pr; st <= W_S; end
        // tape_cmp_p1_1200 (ct = 1) / tape_cmp_p0_1200 (ct = 0): CLR, BSR; then L_BDC3
        C0:  begin pw <= 8'd0; sk <= sk + 20'd13; wt <= ct; wr <= C1; st <= W_S; end
        C1:  if (eot) st <= cr;
             else begin                                                 // [BRA] LDB CMPB BHI
                st <= cr;
                if (!(mx[7:0] == 8'd0 || mx[8])) begin bc <= 8'd0; cc <= {cc[7:4], 4'b0100}; sk <= sk + (ct ? 20'd25 : 20'd22); end
                else begin cc <= cc_mn; sk <= sk + (ct ? 20'd23 : 20'd20); end
             end
        // bitin (tape_wait_2p: CLR, TST, BNE)
        B0:  begin pw <= 8'd0; sk <= sk + 20'd22; pt <= bp == 8'd0; pr <= B1; st <= P0; end
        B1:  begin cc <= cc_bit; sk <= sk + 20'd15; st <= br; end        // LDB DECB CMPB RTS
        // cbin
        K0:  begin sk <= sk + 20'd6; nbit <= 4'd8; br <= K2; st <= K1; end
        K1:  begin sk <= sk + 20'd7; st <= B0; end
        K2:  begin
                byt <= {cc[0], byt[6:1]}; sk <= sk + 20'd11; nbit <= nbit - 4'd1;
                if (nbit == 4'd1) begin ra <= {cc[0], byt}; bc <= 8'd0; sk <= sk + 20'd16; st <= FIN; end
                else st <= K1;
             end
        // sync_leader (loop top: in_pulse < 0 ends it)
        Y_DED: if (eot) st <= FIN; else begin sk <= sk + 20'd7; pt <= 1'b1; pr <= Y_DEF; st <= P0; end
        Y_DEF: if (eot) st <= FIN; else begin sk <= sk + 20'd7; ct <= 1'b1; cr <= Y_DEFp; st <= C0; end
        Y_DEFp: begin sk <= sk + 20'd3; st <= bhi ? Y_DFF : Y_DF3; end
        Y_DF3: if (eot) st <= FIN; else begin sk <= sk + 20'd7; ct <= 1'b0; cr <= Y_DF3p; st <= C0; end
        Y_DF3p: if (cc[0]) begin sk <= sk + 20'd3; st <= Y_E03; end
             else begin bc <= inc_bc; ph <= inc_bc; cc <= cc_60; sk <= sk + 20'd18; st <= Y_E0D; end
        Y_DFF: if (eot) st <= FIN; else begin sk <= sk + 20'd7; ct <= 1'b0; cr <= Y_DFFp; st <= C0; end
        Y_DFFp: begin sk <= sk + 20'd3; st <= bhi ? Y_DEF : Y_E03; end
        Y_E03: if (eot) st <= FIN; else begin sk <= sk + 20'd7; ct <= 1'b1; cr <= Y_E03p; st <= C0; end
        Y_E03p: if (cc[0]) begin sk <= sk + 20'd3; st <= Y_DF3; end
             else begin bc <= dec_bc; ph <= adr60[7:0]; cc <= cc_ad; sk <= sk + 20'd15; st <= Y_E0D; end
        Y_E0D: if (eot) st <= FIN;
             else if (!cc[2]) begin sk <= sk + 20'd3; st <= Y_DED; end
             else begin bp <= ph; sk <= sk + 20'd12; st <= FIN; end
        // motor_on_delay (short leader: X = 0, Z = 1 at once)
        M0:  begin
                rx <= 16'd0; cc <= cc | 8'h04; st <= FIN;
                if (!short_ldr) sk <= 20'd10 + (dragon ? 20'd5 : 20'd0) + {1'b0, md, 3'd0};
             end
        FIN: begin adr <= DONE; st <= ADV; end
        default: ;
        endcase
    end

endmodule

`default_nettype wire
