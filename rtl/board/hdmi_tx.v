// hdmi_tx.v - HDMI 1.3 transmitter, TMDS symbol side (D32Next, GPLv3).
// Written from the DVI 1.0 / HDMI 1.3 / CEA-861 / IEC 60958-3 descriptions;
// the 10:1 serialisers are in ks3_top.v.
//
// In (clk = pixel clock): RGB, de, active-low syncs, 16-bit PCM L/R.
// Out: one 10-bit TMDS symbol per channel per clk, bit 0 sent first
// (tmds0 = blue + HSYNC/VSYNC/packet header, tmds1 = green, tmds2 = red).
// Video, syncs and audio go through a 10-clk delay (the look-ahead that
// places the video preamble and guard band before de).
//
// Periods, by position hp = clks since the output HSYNC fall (hsync must
// precede de by >= 130 clks and lines must be >= 852 + 32 clks; the board's
// 864 x 624 timing has hsync at hc 12, de from hc 144):
//   hp 20..27 data island preamble (CTL0..3 = 1,0,1,0)
//   hp 28,29  leading guard band
//   hp 30..93 two 32-clk packets: 0 = audio samples (or null), 1 = ACR /
//             AVI InfoFrame / Audio InfoFrame / null
//   hp 94,95  trailing guard band
//   video: preamble (CTL0..3 = 1,0,0,0) in the 8 clks before the guard
//          band, guard band in the 2 clks before de.
// Every other blanking clk is a control period (control codes carry
// {VSYNC, HSYNC} on channel 0 and the CTL bits on 1/2).
//
// Packets (HDMI 1.3 5.3): 24-bit header + BCH(32,24) parity on channel 0
// bit 2, one bit per clk; four 56-bit subpackets + BCH(64,56) parity, two
// bits per clk each (even bit on channel 1, odd bit on channel 2, subpacket
// k on bit k).  Channel 0 bit 3 is 0 on the first clk of each packet.  BCH
// generator x^8 + x^7 + x^6 + 1 (spec: 1 + x^6 + x^7 + x^8), bits fed in
// transmission order, the parity sent after the data, low bit first.
//
// Audio: 2-channel L-PCM, 16-bit samples as 24-bit words, sample rate set by
// the ACR values: a sample every 128 * CTS / N pixel clks (accumulator),
// i.e. 128 * fs * CTS = f_pix * N exactly.  N = 6144 (48 kHz), CTS = 26941
// gives fs = 47 999.6 Hz at f_pix = 26.940789 MHz.  Up to 4 samples per
// audio packet (one packet per line, ~1.54 samples per line at 31.2 kHz).
// IEC 60958 channel status: consumer, PCM, 48 kHz (bit 25), the rest 0.
// AVI InfoFrame v2: RGB, 4:3, full range, VIC; Audio InfoFrame: 2 channels,
// rest "refer to stream header".  Both once per frame (from the VSYNC
// fall); ACR every ACR_LINES lines.
`default_nettype none

module hdmi_tx #(
    parameter [19:0] N         = 20'd6144,
    parameter [19:0] CTS       = 20'd26941,
    parameter [6:0]  VIC       = 7'd17,          // 720x576p50 4:3
    parameter [5:0]  ACR_LINES = 6'd31           // ~1006 ACR packets/s at 31.2 kHz
) (
    input  wire        clk,
    input  wire [7:0]  r, g, b,
    input  wire        de,
    input  wire        hs_n,
    input  wire        vs_n,
    input  wire        audio_en,
    input  wire [15:0] audio_l,          // signed PCM
    input  wire [15:0] audio_r,
    output reg  [9:0]  tmds0,
    output reg  [9:0]  tmds1,
    output reg  [9:0]  tmds2
);

// ---------------------------------------------------------------------------
// Coding tables

function [9:0] ctl_code(input [1:0] c);      // DVI control period, {C1, C0}
    case (c)
    2'b00:   ctl_code = 10'b1101010100;
    2'b01:   ctl_code = 10'b0010101011;
    2'b10:   ctl_code = 10'b0101010100;
    default: ctl_code = 10'b1010101011;
    endcase
endfunction

function [9:0] terc4(input [3:0] d);
    case (d)
    4'h0: terc4 = 10'b1010011100;  4'h1: terc4 = 10'b1001100011;
    4'h2: terc4 = 10'b1011100100;  4'h3: terc4 = 10'b1011100010;
    4'h4: terc4 = 10'b0101110001;  4'h5: terc4 = 10'b0100011110;
    4'h6: terc4 = 10'b0110001110;  4'h7: terc4 = 10'b0100111100;
    4'h8: terc4 = 10'b1011001100;  4'h9: terc4 = 10'b0100111001;
    4'ha: terc4 = 10'b0110011100;  4'hb: terc4 = 10'b1011000110;
    4'hc: terc4 = 10'b1010001110;  4'hd: terc4 = 10'b1001110001;
    4'he: terc4 = 10'b0101100011;  default: terc4 = 10'b1011000011;
    endcase
endfunction

localparam [9:0] GB_VID_02 = 10'b1011001100,   // video guard band, channels 0 and 2
                 GB_VID_1  = 10'b0100110011,   // video guard band, channel 1
                 GB_DI_12  = 10'b0100110011;   // data island guard band, channels 1 and 2

// 8b/10b TMDS (DVI 1.0 3.2.2): {q_out[9:0]} and the new running disparity
function [14:0] tmds_enc(input [7:0] d, input signed [4:0] cnt);
    reg [8:0] q;
    reg [3:0] n1, nq1;
    reg signed [4:0] diff, c;
    integer i;
    begin
        n1 = 4'd0;
        for (i = 0; i < 8; i = i + 1) n1 = n1 + {3'd0, d[i]};
        q[0] = d[0];
        q[8] = !(n1 > 4'd4 || (n1 == 4'd4 && !d[0]));
        for (i = 1; i < 8; i = i + 1) q[i] = q[8] ? q[i-1] ^ d[i] : !(q[i-1] ^ d[i]);
        nq1 = 4'd0;
        for (i = 0; i < 8; i = i + 1) nq1 = nq1 + {3'd0, q[i]};
        diff = $signed({1'b0, nq1}) - $signed(5'd8 - {1'b0, nq1});   // n1 - n0
        if (cnt == 5'sd0 || nq1 == 4'd4) begin
            tmds_enc[9:0] = {!q[8], q[8], q[8] ? q[7:0] : ~q[7:0]};
            c = q[8] ? cnt + diff : cnt - diff;
        end else if ((cnt > 5'sd0 && nq1 > 4'd4) || (cnt < 5'sd0 && nq1 < 4'd4)) begin
            tmds_enc[9:0] = {1'b1, q[8], ~q[7:0]};
            c = cnt + (q[8] ? 5'sd2 : 5'sd0) - diff;
        end else begin
            tmds_enc[9:0] = {1'b0, q[8], q[7:0]};
            c = cnt - (q[8] ? 5'sd0 : 5'sd2) + diff;
        end
        tmds_enc[14:10] = c;
    end
endfunction

// BCH parity: one bit into the right-shifting LFSR
function [7:0] bch(input [7:0] e, input bit_in);
    bch = {1'b0, e[7:1]} ^ ({8{e[0] ^ bit_in}} & 8'h83);
endfunction

// ---------------------------------------------------------------------------
// Input register and 10-clk delay line (look-ahead for the video preamble)

integer i;
localparam DL = 10;
reg [26:0] dl [0:DL-1];                  // {de, hs_n, vs_n, r, g, b}
integer k;
always @(posedge clk) begin
    dl[0] <= {de, hs_n, vs_n, r, g, b};
    for (k = 1; k < DL; k = k + 1) dl[k] <= dl[k-1];
end
wire       de_o  = dl[DL-1][26];
wire       hs_o  = dl[DL-1][25];
wire       vs_o  = dl[DL-1][24];
wire [7:0] r_o   = dl[DL-1][23:16], g_o = dl[DL-1][15:8], b_o = dl[DL-1][7:0];
wire       de_p2 = dl[DL-3][26];         // de two clks ahead of the output
wire       de_p10 = de;                  // ... ten clks ahead (the input)
wire       vid_gb  = !de_o && de_p2;
wire       vid_pre = !de_o && de_p10 && !de_p2;

// position in the output line
reg  [9:0] hp = 10'd0;
reg        hs_q = 1'b1, vs_q = 1'b1;
always @(posedge clk) begin
    hs_q <= hs_o;
    vs_q <= vs_o;
    hp <= (hs_q && !hs_o) ? 10'd1 : (&hp) ? hp : hp + 10'd1;
end
wire hs_fall = hs_q && !hs_o;
wire vs_fall = vs_q && !vs_o;
wire [9:0] hp_n = hs_fall ? 10'd0 : hp;  // hp for this clk (0 at the HSYNC fall)
wire di_pre  = hp_n >= 10'd20 && hp_n < 10'd28;
wire di_gb   = hp_n == 10'd28 || hp_n == 10'd29 || hp_n == 10'd94 || hp_n == 10'd95;
wire di_dat  = hp_n >= 10'd30 && hp_n < 10'd94;

// ---------------------------------------------------------------------------
// Audio sample clock (128 * CTS / N pixel clks per sample) and queue

localparam [26:0] ACC_MOD = {CTS, 7'd0};
reg  [26:0] acc = 27'd0;
wire [27:0] acc_n = {1'b0, acc} + {8'd0, N};
wire        a_tick = acc_n >= {1'b0, ACC_MOD};
always @(posedge clk) acc <= a_tick ? acc_n[26:0] - ACC_MOD : acc_n[26:0];

reg  [31:0] aq [0:3];                    // {L, R}
reg  [2:0]  aq_n = 3'd0;
reg  [7:0]  a_frame = 8'd0;              // IEC 60958 frame (0..191) of the next sample
wire        take = hp_n == 10'd24;       // packets are built from the queue here

// packet 0 / 1 contents: header and four subpackets
reg  [23:0] h0 = 24'd0, h1 = 24'd0;
reg  [55:0] s0 [0:3];
reg  [55:0] s1 [0:3];

// one audio subpacket: L, R as 24-bit words, then {Pr Cr Ur Vr Pl Cl Ul Vl}
function [55:0] asub(input [31:0] lr, input [7:0] fr);
    reg c;
    begin
        c = fr == 8'd25;                 // channel status bit 25: 48 kHz
        asub = {^{lr[15:0], c}, c, 1'b0, 1'b0, ^{lr[31:16], c}, c, 1'b0, 1'b0,
                lr[15:0], 8'h00, lr[31:16], 8'h00};
    end
endfunction

// IEC 60958 frame number of queue entry k, sample_present and B flags
reg [7:0] a_fr [0:3];
reg [3:0] a_pres, a_blk;
always @* begin
    for (i = 0; i < 4; i = i + 1) begin
        a_fr[i]  = a_frame + i[7:0] >= 8'd192 ? a_frame + i[7:0] - 8'd192 : a_frame + i[7:0];
        a_pres[i] = i < aq_n;
        a_blk[i]  = a_pres[i] && a_fr[i] == 8'd0;
    end
end

localparam [7:0] AVI_CS = 8'h00 - (8'h82 + 8'h02 + 8'h0D + 8'h10 + 8'h18 + 8'h08 + {1'b0, VIC});
localparam [7:0] AIF_CS = 8'h00 - (8'h84 + 8'h01 + 8'h0A + 8'h01);
localparam [55:0] ACR_SP = {N[7:0], N[15:8], 4'd0, N[19:16], CTS[7:0], CTS[15:8], 4'd0, CTS[19:16], 8'h00};

reg [5:0] acr_cnt = 6'd0;
reg       avi_due = 1'b1, aif_due = 1'b1;
always @(posedge clk) begin
    if (vs_fall) begin avi_due <= 1'b1; aif_due <= 1'b1; end
    if (a_tick && !take && aq_n != 3'd4 && audio_en) begin
        aq[aq_n[1:0]] <= {audio_l, audio_r};
        aq_n <= aq_n + 3'd1;
    end
    if (take) begin
        // packet 0: audio sample packet with the queued samples
        // HB0 = 2, HB1 = {layout 0, sample_present}, HB2 = {B (block start), sample_flat 0}
        h0 <= aq_n == 3'd0 ? 24'd0 : {a_blk, 4'd0, 4'd0, a_pres, 8'h02};
        for (i = 0; i < 4; i = i + 1)
            s0[i] <= a_pres[i] ? asub(aq[i], a_fr[i]) : 56'd0;
        a_frame <= a_frame + {5'd0, aq_n} >= 8'd192 ? a_frame + {5'd0, aq_n} - 8'd192 : a_frame + {5'd0, aq_n};
        aq_n <= (a_tick && audio_en) ? 3'd1 : 3'd0;
        if (a_tick && audio_en) aq[0] <= {audio_l, audio_r};
        // packet 1
        acr_cnt <= acr_cnt == ACR_LINES - 6'd1 ? 6'd0 : acr_cnt + 6'd1;
        for (i = 0; i < 4; i = i + 1) s1[i] <= 56'd0;
        if (acr_cnt == 6'd0) begin
            h1 <= 24'h000001;
            for (i = 0; i < 4; i = i + 1) s1[i] <= ACR_SP;
        end else if (avi_due) begin
            avi_due <= 1'b0;
            h1 <= 24'h0D0282;
            // PB0 checksum, PB1 RGB + A0, PB2 4:3 same as picture, PB3 full range, PB4 VIC
            s1[0] <= {8'd0, 8'd0, 1'b0, VIC, 8'h08, 8'h18, 8'h10, AVI_CS};
        end else if (aif_due) begin
            aif_due <= 1'b0;
            h1 <= 24'h0A0184;
            s1[0] <= {40'd0, 8'h01, AIF_CS};          // PB1: 2 channels
        end else
            h1 <= 24'd0;
    end
end

// ---------------------------------------------------------------------------
// Packet serialisation (hp 30..61 packet 0, 62..93 packet 1)

reg  [23:0] sh_h;
reg  [55:0] sh_s [0:3];
reg  [7:0]  e_h, e_s [0:3];
reg  [4:0]  pc;                          // clk within the packet
wire        p_start = hp_n == 10'd30 || hp_n == 10'd62;
wire [4:0]  pc_n = p_start ? 5'd0 : pc;
wire [23:0] cur_h = !p_start ? sh_h : hp_n == 10'd30 ? h0 : h1;
wire        hdr_bit = pc_n < 5'd24 ? cur_h[0] : e_h[0];
reg  [3:0]  d1, d2;                      // channel 1 / 2 data nibbles
reg  [55:0] cur_s [0:3];
reg  [7:0]  e_cur [0:3];
always @* begin
    for (i = 0; i < 4; i = i + 1) begin
        cur_s[i] = !p_start ? sh_s[i] : hp_n == 10'd30 ? s0[i] : s1[i];
        e_cur[i] = p_start ? 8'd0 : e_s[i];
        d1[i] = pc_n < 5'd28 ? cur_s[i][0] : e_cur[i][0];
        d2[i] = pc_n < 5'd28 ? cur_s[i][1] : e_cur[i][1];
    end
end
always @(posedge clk) begin
    pc <= pc_n + 5'd1;
    sh_h <= cur_h >> 1;
    e_h <= pc_n < 5'd24 ? bch(p_start ? 8'd0 : e_h, cur_h[0]) : (p_start ? 8'd0 : e_h) >> 1;
    for (i = 0; i < 4; i = i + 1) begin
        sh_s[i] <= cur_s[i] >> 2;
        e_s[i] <= pc_n < 5'd28 ? bch(bch(e_cur[i], cur_s[i][0]), cur_s[i][1]) : e_cur[i] >> 2;
    end
end

// ---------------------------------------------------------------------------
// Channel encoders

reg signed [4:0] c0 = 5'sd0, c1 = 5'sd0, c2 = 5'sd0;
wire [14:0] v0 = tmds_enc(b_o, c0), v1 = tmds_enc(g_o, c1), v2 = tmds_enc(r_o, c2);
always @(posedge clk) begin
    c0 <= de_o ? v0[14:10] : 5'sd0;
    c1 <= de_o ? v1[14:10] : 5'sd0;
    c2 <= de_o ? v2[14:10] : 5'sd0;
    if (de_o) begin
        tmds0 <= v0[9:0]; tmds1 <= v1[9:0]; tmds2 <= v2[9:0];
    end else if (vid_gb) begin
        tmds0 <= GB_VID_02; tmds1 <= GB_VID_1; tmds2 <= GB_VID_02;
    end else if (di_dat) begin
        tmds0 <= terc4({pc_n != 5'd0, hdr_bit, vs_o, hs_o});
        tmds1 <= terc4(d1);
        tmds2 <= terc4(d2);
    end else if (di_gb) begin
        tmds0 <= terc4({2'b11, vs_o, hs_o}); tmds1 <= GB_DI_12; tmds2 <= GB_DI_12;
    end else begin
        tmds0 <= ctl_code({vs_o, hs_o});
        tmds1 <= ctl_code({1'b0, vid_pre | di_pre});   // {CTL1, CTL0}
        tmds2 <= ctl_code({1'b0, di_pre});              // {CTL3, CTL2}
    end
end

endmodule

`default_nettype wire
