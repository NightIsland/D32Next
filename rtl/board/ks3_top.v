// ks3_top.v - D32Next top level for the KS3 = ZX Spectrum Next issue 5 PCB
// (Artix-7 xc7a35tcsg324-2).  GPLv3.
//
// Port names and directions follow zxnext_top_issue5.vhd / zxnext_pins_issue5.xdc
// (official ZX Next FPGA source, GPLv3) so rtl/board/ks3.xdc applies as is.
// This file holds only clocking, I/O primitives (incl. the TMDS serialisers),
// the HDMI encoder (hdmi_tx.v), the official input/DAC/flashboot blocks
// (rtl/board/next/) and pin tie-offs; the logic is in ks3_board.v.
//
// Clocks (docs/BOARD.md "Clocking"): two chains, both always running; the
// machine (ks3_board clk_d64, changed only inside a cold reset) selects one
// with glitch-free BUFGMUX_CTRLs for clk_sys and, genlocked, the video clocks.
//   Chain A, Dragon 64 (2 x 14.218 MHz crystal):
//   MMCM1: 50 MHz x 22.75 = 1137.5 MHz VCO
//          /40 = 28.4375 MHz clk_sys (+52.8 ppm vs 2 x 14.218 MHz)
//          /4  = 284.375 MHz to MMCM2,  /80 = 14.21875 MHz ICAP clock (both machines)
//   MMCM2: 284.375 / 19 x 63 = 942.93 MHz VCO
//          /7  = 134.70 MHz clk_pix5 (OSERDESE2 CLK, DDR -> 269.4 Mb/s per lane)
//          /35 = 26.940789 MHz clk_pix, and clk_pix_ph (+29.6 deg = +3.05 ns,
//          ADV7125 hold time, as the official CLK_28_PH)
//   Chain B, Dragon 32 (2 x 14.31818 MHz crystal):
//   MMCM3: 50 MHz / 2 x 54.125 = 1353.125 MHz VCO
//          /47.25 = 28.637566 MHz clk_sys (+42.0 ppm vs 2 x 14.31818 MHz)
//          /19 = 71.217 MHz to MMCM4
//   MMCM4: 71.217 / 3 x 40 = 949.56 MHz VCO
//          /7 = 135.65 MHz clk_pix5, /35 = 27.130326 MHz clk_pix and clk_pix_ph
//          (+29.6 deg = +3.03 ns)
//   clk_pix / clk_sys = 18/19 exactly in both chains.
//   CoCo bitstream (MACHINE = coco, M7): chain B carries the CoCo, the board
//   never selects chain A (it still gives clk_icap):
//   NTSC CoCo (2 x 14.31818 MHz, 480p genlock, clk_pix = clk_sys x 143/152):
//   MMCM3: 50 MHz / 2 x 55.125 = 1378.125 MHz VCO, /48.125 = 28.636364 MHz
//          clk_sys (exact: 2 x 315/22), /19 = 72.533 MHz to MMCM4
//   MMCM4: 72.533 / 3 x 39 = 942.93 MHz VCO, /7 = 134.70 MHz clk_pix5,
//          /35 = 26.940789 MHz clk_pix (-0.22 % vs 27 MHz, -0.12 % vs CEA
//          480p's 27/1.001), clk_pix_ph +29.6 deg (+3.05 ns)
//   PAL CoCo (COCO_PAL; the user's crystal 2 x 14.237534 MHz, 576p, 18/19):
//   MMCM3: 50 x 25.625 = 1281.25 MHz VCO, /45 = 28.472222 MHz clk_sys
//          (-99.9 ppm, the best chain: tools/board/mmcm_chain.py), /19 =
//          67.434 MHz to MMCM4
//   MMCM4: 67.434 / 3 x 60 = 1348.68 MHz VCO, /10 = 134.87 MHz clk_pix5,
//          /50 = 26.973684 MHz clk_pix, clk_pix_ph +29.7 deg (+3.06 ns)
//   VIDEO_FB = 1 (HDMI fallback): MMCM2 runs from the 50 MHz input instead,
//          x 27 = 1350 MHz VCO, /10 = 135 MHz clk_pix5, /50 = 27.000 MHz
//          clk_pix and clk_pix_ph (+29.7 deg = +3.06 ns): standard 576p50,
//          not related to clk_sys, for both machines (no MMCM4).
//
// Build options (tools/vivado/build.tcl writes d32_build.vh and defines
// D32_BUILD_VH): D32_VIDEO_FB, D32_STANDALONE, D32_ROM_HEX, D32_DOS_HEX,
// D32_DOS_LOAD, D32_FW_HEX (helper firmware), D32_COCO (M7: 0 Dragon, 1 CoCo),
// D32_COCO_PAL, D32_COCO_T1, D32_DEAD1 (M10.2b turbo dead cycles in 1 clk);
// see docs/BOARD.md "Build variants".
`default_nettype none
`ifdef D32_BUILD_VH
`include "d32_build.vh"
`endif
`ifndef D32_VIDEO_FB
`define D32_VIDEO_FB 0
`endif
`ifndef D32_STANDALONE
`define D32_STANDALONE 0
`endif
`ifndef D32_ROM_HEX
`define D32_ROM_HEX ""
`endif
`ifndef D32_DOS_HEX
`define D32_DOS_HEX ""
`endif
`ifndef D32_DOS_LOAD
`define D32_DOS_LOAD 0
`endif
`ifndef D32_FW_HEX
`define D32_FW_HEX ""
`endif
`ifndef D32_COCO
`define D32_COCO 0
`endif
`ifndef D32_COCO_PAL
`define D32_COCO_PAL 0
`endif
`ifndef D32_COCO_T1
`define D32_COCO_T1 0
`endif
`ifndef D32_DEAD1
`define D32_DEAD1 0
`endif

module ks3_top #(
    parameter VIDEO_FB   = `D32_VIDEO_FB,
    parameter STANDALONE = `D32_STANDALONE,
    parameter ROM_HEX    = `D32_ROM_HEX,
    parameter DOS_HEX    = `D32_DOS_HEX,
    parameter DOS_LOAD   = `D32_DOS_LOAD,
    parameter FW_HEX     = `D32_FW_HEX,
    parameter COCO       = `D32_COCO,
    parameter COCO_PAL   = `D32_COCO_PAL,
    parameter COCO_T1    = `D32_COCO_T1,
    parameter DEAD1      = `D32_DEAD1
) (
    input  wire        clock_50_i,

    output wire [20:0] ram_addr_o,
    inout  wire [15:0] ram_data_io,
    output wire        ram_lb_n_o,
    output wire        ram_ub_n_o,
    output wire        ram_oe_n_o,
    output wire        ram_we_n_o,
    output wire        ram_cs_n_o,

    inout  wire        ps2_clk_io,
    inout  wire        ps2_data_io,
    inout  wire        ps2_pin6_io,
    inout  wire        ps2_pin2_io,

    output wire        sd_cs0_n_o,
    output wire        sd_cs1_n_o,
    output wire        sd_sclk_o,
    output wire        sd_mosi_o,
    input  wire        sd_miso_i,

    output wire        flash_cs_n_o,
    output wire        flash_sclk_o,
    output wire        flash_mosi_o,
    input  wire        flash_miso_i,
    output wire        flash_wp_o,
    output wire        flash_hold_o,

    input  wire        joyp1_i,
    input  wire        joyp2_i,
    input  wire        joyp3_i,
    input  wire        joyp4_i,
    input  wire        joyp6_i,
    output wire        joyp7_o,
    input  wire        joyp9_i,
    output wire        joysel_o,

    output reg         audioext_l_o,
    output reg         audioext_r_o,
    output reg         audioint_o,

    input  wire        ear_port_i,
    output wire        mic_port_o,

    input  wire        btn_divmmc_n_i,
    input  wire        btn_multiface_n_i,
    input  wire        btn_reset_n_i,

    output wire [7:0]  keyb_row_o,
    input  wire [6:0]  keyb_col_i,

    inout  wire        bus_rst_n_io,
    output wire        bus_clk35_o,
    output wire [15:0] bus_addr_o,
    inout  wire [7:0]  bus_data_io,
    output wire        bus_int_n_o,
    input  wire        bus_int_in_i,
    input  wire        bus_nmi_n_i,
    inout  wire        bus_ramcs_io,
    input  wire        bus_romcs_i,
    input  wire        bus_wait_n_i,
    output wire        bus_halt_n_o,
    output wire        bus_iorq_n_o,
    output wire        bus_m1_n_o,
    output wire        bus_mreq_n_o,
    inout  wire        bus_rd_n_io,
    output wire        bus_wr_n_o,
    output wire        bus_rfsh_n_o,
    input  wire        bus_busreq_n_i,
    output wire        bus_busack_n_o,
    input  wire        bus_iorqula_n_i,
    output wire        bus_y_o,
    output wire        bus_p3_mtr_n_o,
    output wire        bus_p3_drd_n_o,
    output wire        bus_p3_dwr_n_o,

    output wire [3:0]  rgb_r_o,         // DDR: bit N on the rising edge, N+4 on the falling
    output wire [3:0]  rgb_g_o,
    output wire [3:0]  rgb_b_o,
    output wire        hsync_o,
    output wire        vsync_o,
    output wire        vgaclk_o,        // ADV7125 clock (upper nibble)
    output wire        vgaclkn_o,       // 74ALVC574 clock (lower nibble)

    output wire [3:0]  hdmi_p_o,
    output wire [3:0]  hdmi_n_o,

    inout  wire        i2c_scl_io,
    inout  wire        i2c_sda_io,

    inout  wire        esp_gpio0_io,
    inout  wire        esp_gpio2_io,
    input  wire        esp_rx_i,
    output wire        esp_tx_o,
    output wire        esp_cts_n_o,
    input  wire        esp_rtr_n_i,

    inout  wire [27:0] accel_io,

    input  wire        XADC_VP,
    input  wire        XADC_VN,
    input  wire        XADC_15P,
    input  wire        XADC_15N,
    input  wire        XADC_7P,
    input  wire        XADC_7N,
    output wire        adc_control_o,

    output wire        extras_o,
    inout  wire        extras_2_io,
    inout  wire        extras_3_io
);

// ---------------------------------------------------------------------------
// Unused pins: the official top's reset/idle values (expansion bus disabled:
// controls inactive, address/data released, buffer direction = in)

assign flash_cs_n_o = 1'b1; assign flash_sclk_o = 1'b0; assign flash_mosi_o = 1'b0;
assign flash_wp_o = 1'b0;   assign flash_hold_o = 1'b1;
assign ps2_clk_io = 1'bz;   assign ps2_data_io = 1'bz;      // receive only
assign ps2_pin6_io = 1'bz;  assign ps2_pin2_io = 1'bz;
assign bus_rst_n_io = 1'bz; assign bus_clk35_o = 1'b1;
assign bus_addr_o = 16'hzzzz; assign bus_data_io = 8'hzz;
assign bus_int_n_o = 1'bz;  assign bus_ramcs_io = 1'bz;
assign bus_halt_n_o = 1'b1; assign bus_iorq_n_o = 1'b1; assign bus_m1_n_o = 1'b1;
assign bus_mreq_n_o = 1'b1; assign bus_rd_n_io = 1'b1;  assign bus_wr_n_o = 1'b1;
assign bus_rfsh_n_o = 1'b1; assign bus_busack_n_o = 1'b1; assign bus_y_o = 1'b0;
assign bus_p3_mtr_n_o = 1'b1; assign bus_p3_drd_n_o = 1'b1; assign bus_p3_dwr_n_o = 1'b1;
assign i2c_scl_io = 1'bz;   assign i2c_sda_io = 1'bz;
assign esp_gpio0_io = 1'bz; assign esp_gpio2_io = 1'bz;
assign esp_tx_o = 1'b1;     assign esp_cts_n_o = 1'b1;
// Pi header (P2): the Pi UART while the Becker port is on (ks3_board "Pi
// UART"): GPIO 14 TXD0 in, 15 RXD0 out, 16 CTS0 out (our RTS), 17 RTS0 in
// (our CTS); every other pin, and all of them while it is off, released.
wire pi_txd, pi_rts_n, pi_on;
assign accel_io = {10'hzzz, 1'bz, pi_on ? pi_rts_n : 1'bz, pi_on ? pi_txd : 1'bz, 1'bz, 14'hzzzz};   // [17] [16] [15] [14]
assign adc_control_o = 1'bz;
assign extras_o = 1'bz;     assign extras_2_io = 1'bz;  assign extras_3_io = 1'bz;

// ---------------------------------------------------------------------------
// Clocks

wire clk50, fb1, fb2, fb3, c1_sys, c1_x, c1_icap, c2_pix5, c2_pix, c2_ph, c3_sys, c3_x;
wire lock1, lock2, lock3, lock4;
wire clk_sys, clk_xa, clk_xb, clk_icap, clk_pix5, clk_pix, clk_pix_ph;
wire clk_d64;                           // ks3_board: 1 = Dragon 64 chain (clk_sys)
wire vid_hold;                          // ks3_board: serialisers held around a switch

BUFG bufg_50 (.I(clock_50_i), .O(clk50));

// Chain A, Dragon 64 (the M3..M6 chain): 2 x 14.21875 MHz
/* verilator lint_off PINCONNECTEMPTY */
MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(20.000), .DIVCLK_DIVIDE(1),
    .CLKFBOUT_MULT_F(22.750), .CLKFBOUT_PHASE(0.0),
    .CLKOUT0_DIVIDE_F(40.000), .CLKOUT1_DIVIDE(4), .CLKOUT2_DIVIDE(80),
    .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
) mmcm1 (
    .CLKIN1(clk50), .CLKFBIN(fb1), .CLKFBOUT(fb1), .CLKFBOUTB(),
    .CLKOUT0(c1_sys), .CLKOUT0B(), .CLKOUT1(c1_x), .CLKOUT1B(), .CLKOUT2(c1_icap), .CLKOUT2B(),
    .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
    .LOCKED(lock1), .PWRDWN(1'b0), .RST(1'b0));

BUFG bufg_xa   (.I(c1_x),    .O(clk_xa));
BUFG bufg_icap (.I(c1_icap), .O(clk_icap));

// genlock: chain A video; VIDEO_FB: the only video MMCM (27.000 MHz, both machines)
MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(VIDEO_FB ? 20.000 : 3.516), .DIVCLK_DIVIDE(VIDEO_FB ? 1 : 19),
    .CLKFBOUT_MULT_F(VIDEO_FB ? 27.000 : 63.000), .CLKFBOUT_PHASE(0.0),
    .CLKOUT0_DIVIDE_F(VIDEO_FB ? 10.000 : 7.000), .CLKOUT1_DIVIDE(VIDEO_FB ? 50 : 35),
    .CLKOUT2_DIVIDE(VIDEO_FB ? 50 : 35), .CLKOUT2_PHASE(VIDEO_FB ? 29.700 : 29.571),
    .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
) mmcm2 (
    .CLKIN1(VIDEO_FB ? clk50 : clk_xa), .CLKFBIN(fb2), .CLKFBOUT(fb2), .CLKFBOUTB(),
    .CLKOUT0(c2_pix5), .CLKOUT0B(), .CLKOUT1(c2_pix), .CLKOUT1B(), .CLKOUT2(c2_ph), .CLKOUT2B(),
    .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
    .LOCKED(lock2), .PWRDWN(1'b0), .RST(!lock1));

// Chain B, Dragon 32 (pkg2): 50 x 54.125 / 2 = 1353.125 MHz VCO, /47.25 =
// 28.637566 MHz clk_sys (+42.0 ppm vs 2 x 14.31818), /19 = 71.217 MHz to mmcm4
// (CoCo: see the header)
localparam NTSC = COCO != 0 && COCO_PAL == 0;
MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(20.000), .DIVCLK_DIVIDE(COCO != 0 && COCO_PAL != 0 ? 1 : 2),
    .CLKFBOUT_MULT_F(COCO == 0 ? 54.125 : COCO_PAL != 0 ? 25.625 : 55.125), .CLKFBOUT_PHASE(0.0),
    .CLKOUT0_DIVIDE_F(COCO == 0 ? 47.250 : COCO_PAL != 0 ? 45.000 : 48.125), .CLKOUT1_DIVIDE(19),
    .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
) mmcm3 (
    .CLKIN1(clk50), .CLKFBIN(fb3), .CLKFBOUT(fb3), .CLKFBOUTB(),
    .CLKOUT0(c3_sys), .CLKOUT0B(), .CLKOUT1(c3_x), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
    .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
    .LOCKED(lock3), .PWRDWN(1'b0), .RST(1'b0));
/* verilator lint_on PINCONNECTEMPTY */

// Machine select: glitch-free (BUFGMUX_CTRL switches on its S pins, which may
// change asynchronously; both inputs always run).  I0 = Dragon 32 = power-on.
BUFGMUX_CTRL bufg_sys (.I0(c3_sys), .I1(c1_sys), .S(clk_d64), .O(clk_sys));

generate if (VIDEO_FB) begin : g_vfb
    assign lock4 = 1'b1;
    assign clk_xb = 1'b0;
    BUFG bufg_pix5 (.I(c2_pix5), .O(clk_pix5));
    BUFG bufg_pix  (.I(c2_pix),  .O(clk_pix));
    BUFG bufg_ph   (.I(c2_ph),   .O(clk_pix_ph));
end else begin : g_vgl
    // chain B video: 71.217 / 3 x 40 = 949.56 MHz VCO, /7 = 135.652 MHz clk_pix5,
    // /35 = 27.130326 MHz clk_pix = clk_sys x 18/19 exactly, clk_pix_ph +29.571 deg
    wire fb4, c4_pix5, c4_pix, c4_ph;
    BUFG bufg_xb (.I(c3_x), .O(clk_xb));
    /* verilator lint_off PINCONNECTEMPTY */
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(COCO == 0 ? 14.042 : COCO_PAL != 0 ? 14.829 : 13.787), .DIVCLK_DIVIDE(3),
        .CLKFBOUT_MULT_F(COCO == 0 ? 40.000 : COCO_PAL != 0 ? 60.000 : 39.000), .CLKFBOUT_PHASE(0.0),
        .CLKOUT0_DIVIDE_F(COCO_PAL != 0 ? 10.000 : 7.000), .CLKOUT1_DIVIDE(COCO_PAL != 0 ? 50 : 35),
        .CLKOUT2_DIVIDE(COCO_PAL != 0 ? 50 : 35), .CLKOUT2_PHASE(COCO_PAL != 0 ? 29.700 : 29.571),
        .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
    ) mmcm4 (
        .CLKIN1(clk_xb), .CLKFBIN(fb4), .CLKFBOUT(fb4), .CLKFBOUTB(),
        .CLKOUT0(c4_pix5), .CLKOUT0B(), .CLKOUT1(c4_pix), .CLKOUT1B(), .CLKOUT2(c4_ph), .CLKOUT2B(),
        .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(lock4), .PWRDWN(1'b0), .RST(!lock3));
    /* verilator lint_on PINCONNECTEMPTY */
    BUFGMUX_CTRL bufg_pix5 (.I0(c4_pix5), .I1(c2_pix5), .S(clk_d64), .O(clk_pix5));
    BUFGMUX_CTRL bufg_pix  (.I0(c4_pix),  .I1(c2_pix),  .S(clk_d64), .O(clk_pix));
    BUFGMUX_CTRL bufg_ph   (.I0(c4_ph),   .I1(c2_ph),   .S(clk_d64), .O(clk_pix_ph));
end endgenerate

wire locked = lock1 & lock2 & lock3 & lock4;

// ---------------------------------------------------------------------------
// clk_sys enables for the official input blocks (as CLK_28_*_EN at ~28 MHz)

reg [8:0] div = 9'd0;
reg       joy_en = 1'b0, mem_en = 1'b0;
reg [1:0] rst_s = 2'b11;
always @(posedge clk_sys) begin
    div <= div + 9'd1;
    joy_en <= div[6:0] == 7'h7f;          // 4.5 us
    mem_en <= div == 9'h1ff;              // 18 us per membrane row
    rst_s <= {rst_s[0], !locked};
end
wire por_sys = rst_s[1];

// Next membrane: official scanner (8 rows x 7 cols).  Extended-key entries
// into the 8x5 matrix are cancelled so o_cols is the raw matrix; we read it
// one Spectrum half-row per clk.
wire [4:0]  m_cols;
wire [7:0]  m_rows;
wire [15:0] m_ext;
reg  [6:0]  kcol_q = 7'h7f;
reg  [2:0]  mrow = 3'd0;
reg  [39:0] mem_keys = 40'd0;
always @(posedge clk_sys) begin
    kcol_q <= keyb_col_i;
    mrow <= mrow + 3'd1;
    mem_keys[mrow*5 +: 5] <= ~m_cols;
end

membrane membrane_mod (
    .i_CLK(clk_sys), .i_CLK_EN(mem_en), .i_reset(por_sys),
    .i_rows(~(8'd1 << mrow)), .o_cols(m_cols),
    .o_membrane_rows(m_rows), .o_membrane_ridx(), .i_membrane_cols(kcol_q),
    .i_cancel_extended_entries(1'b1), .o_extended_keys(m_ext));

genvar gi;
generate for (gi = 0; gi < 8; gi = gi + 1) begin : g_row
    assign keyb_row_o[gi] = m_rows[gi] ? 1'bz : 1'b0;      // open drain, as the official top
end endgenerate

// Joysticks: official MD/Atari reader (inputs sampled on the falling edge as
// the official top does)
reg  [5:0]  joy_q = 6'h3f;
wire [11:0] joy_l, joy_r;
always @(negedge clk_sys) joy_q <= {joyp9_i, joyp6_i, joyp4_i, joyp3_i, joyp2_i, joyp1_i};

md6_joystick_connector_x2 joystick_mod (
    .i_reset(por_sys), .i_CLK_28(clk_sys), .i_CLK_EN(joy_en),
    .i_joy_1_n(joy_q[0]), .i_joy_2_n(joy_q[1]), .i_joy_3_n(joy_q[2]), .i_joy_4_n(joy_q[3]),
    .i_joy_6_n(joy_q[4]), .i_joy_9_n(joy_q[5]),
    .i_io_mode_en(1'b0), .i_io_mode_pin_7(1'b0),
    .o_joy_7(joyp7_o), .o_joy_select(joysel_o),
    .o_joy_left(joy_l), .o_joy_right(joy_r));

// ---------------------------------------------------------------------------
// Board logic + machine

wire [20:0] ram_a;
wire [15:0] ram_dq_o;
wire        ram_dq_oe;
wire [11:0] audio_l, audio_r;
wire        reboot;
wire [7:0]  hd_r, hd_g, hd_b, vga_r, vga_g, vga_b;
wire        hd_hs_n, hd_vs_n, hd_de, hd_audio_en, vga_hs_n, vga_vs_n;
wire [15:0] hd_audio_l, hd_audio_r;

/* verilator lint_off PINCONNECTEMPTY */
wire [15:0] xadc_do;                     // XADC DRP (below)
wire [6:0]  xadc_addr;
wire        xadc_rst, xadc_en, xadc_rdy;
ks3_board #(
    .VIDEO_FB(VIDEO_FB), .STANDALONE(STANDALONE), .ROM_HEX(ROM_HEX), .DOS_HEX(DOS_HEX), .DOS_LOAD(DOS_LOAD),
    .FW_HEX(FW_HEX), .COCO(COCO), .COCO_PAL(COCO_PAL), .VDG_T1(COCO_T1), .DEAD1(DEAD1)
) board (
    .clk_sys(clk_sys), .clk_pix(clk_pix), .locked(locked),
    .ram_a(ram_a), .ram_cs_n(ram_cs_n_o), .ram_oe_n(ram_oe_n_o), .ram_we_n(ram_we_n_o),
    .ram_lb_n(ram_lb_n_o), .ram_ub_n(ram_ub_n_o),
    .ram_dq_o(ram_dq_o), .ram_dq_oe(ram_dq_oe), .ram_dq_i(ram_data_io),
    .mem_keys(mem_keys), .mem_ext(m_ext),
    .ps2_clk(ps2_clk_io), .ps2_dat(ps2_data_io),
    .joy_l(joy_l), .joy_r(joy_r),
    .btn_reset_n(btn_reset_n_i), .btn_mf_n(btn_multiface_n_i), .btn_drive_n(btn_divmmc_n_i),
    .ear(ear_port_i), .mic(mic_port_o),
    .sd_sclk(sd_sclk_o), .sd_mosi(sd_mosi_o), .sd_miso(sd_miso_i),
    .sd_cs0_n(sd_cs0_n_o), .sd_cs1_n(sd_cs1_n_o),
    .audio_l(audio_l), .audio_r(audio_r), .reboot(reboot),
    .hd_r(hd_r), .hd_g(hd_g), .hd_b(hd_b), .hd_hs_n(hd_hs_n), .hd_vs_n(hd_vs_n), .hd_de(hd_de),
    .hd_audio_l(hd_audio_l), .hd_audio_r(hd_audio_r), .hd_audio_en(hd_audio_en),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs_n(vga_hs_n), .vga_vs_n(vga_vs_n),
    .vid_locked(), .clk_d64(clk_d64), .vid_hold(vid_hold),
    .xadc_rst(xadc_rst), .xadc_en(xadc_en), .xadc_addr(xadc_addr), .xadc_do(xadc_do), .xadc_rdy(xadc_rdy),
    .pi_rxd(accel_io[14]), .pi_cts_n(accel_io[17]), .pi_txd(pi_txd), .pi_rts_n(pi_rts_n), .pi_on(pi_on));

// XADC (hwfix, KS3 first hardware: temperature and supply check on the
// menu and the monitor's io page): no attributes = default mode (UG480 v1.9
// "Sequencer Modes": the on-chip sensors with calibration and averaging,
// whatever the other control registers say; also during configuration);
// INIT_42 default 0800h: ADCCLK = DCLK / 8 = 3.55 MHz (DS181 table 65: 1-26).
// The helper reads status registers 0-2 over the DRP at clk_sys.  RESET =
// the board's por (xadcfix): held until the MMCMs lock, released 255 clk_sys
// clks later, so the XADC restarts on a running DCLK.  VP/VN and VAUX are
// not used.
XADC xadc (.DCLK(clk_sys), .RESET(xadc_rst), .DEN(xadc_en), .DWE(1'b0), .DADDR(xadc_addr), .DI(16'd0),
           .DO(xadc_do), .DRDY(xadc_rdy), .CONVST(1'b0), .CONVSTCLK(1'b0), .VAUXP(16'd0), .VAUXN(16'd0),
           .ALM(), .OT(), .BUSY(), .CHANNEL(), .EOC(), .EOS(), .JTAGBUSY(), .JTAGLOCKED(), .JTAGMODIFIED(), .MUXADDR());
/* verilator lint_on PINCONNECTEMPTY */

assign ram_addr_o  = ram_a;
assign ram_data_io = ram_dq_oe ? ram_dq_o : 16'hzzzz;

// ---------------------------------------------------------------------------
// Audio: first-order sigma-delta (sd_dac.v) per jack channel; the internal
// speaker takes the left one.  Left = right except for the diagnostics test
// tone.

wire dac_l, dac_r;
sd_dac #(.W(12)) audio_dac_l (.clk(clk_sys), .reset(por_sys), .din(audio_l), .dout(dac_l));
sd_dac #(.W(12)) audio_dac_r (.clk(clk_sys), .reset(por_sys), .din(audio_r), .dout(dac_r));
always @(posedge clk_sys) begin
    audioext_l_o <= dac_l;
    audioext_r_o <= dac_r;
    audioint_o   <= dac_l;
end

// ---------------------------------------------------------------------------
// HDMI: our encoder (hdmi_tx.v: TMDS, data islands with audio, InfoFrames)
// and four 10:1 serialisers (UG471 OSERDESE2, DDR, DATA_WIDTH 10 = master +
// slave): CLKDIV = clk_pix, CLK = clk_pix5 (5x, same MMCM, so phase-aligned);
// master D1..D8 = symbol bits 0..7 (D1 is sent first), slave D3/D4 = bits 8/9
// via SHIFTOUT -> SHIFTIN.  Lane 3 is the TMDS clock (5 ones, 5 zeros).
// hdmi_p_o/hdmi_n_o: [0] blue, [1] green, [2] red, [3] clock (ks3.xdc).

wire [9:0] tmds [0:3];
hdmi_tx #(.CTS(VIDEO_FB ? 20'd27000 : 20'd26941), .VIC(NTSC ? 7'd2 : 7'd17)) hdmi_enc (   // VIC 2: 720x480p 4:3
    .clk(clk_pix), .r(hd_r), .g(hd_g), .b(hd_b), .de(hd_de), .hs_n(hd_hs_n), .vs_n(hd_vs_n),
    .audio_en(hd_audio_en), .audio_l(hd_audio_l), .audio_r(hd_audio_r),
    .tmds0(tmds[0]), .tmds1(tmds[1]), .tmds2(tmds[2]));
assign tmds[3] = 10'b0000011111;

// serialiser reset: held for 16 clk_pix after the MMCMs lock and after a
// machine clock switch (vid_hold), released synchronously to CLKDIV (UG471:
// RST asserted with CLKDIV running)
reg [1:0] lk_p = 2'b00;
reg [4:0] ser_rst_cnt = 5'd0;
always @(posedge clk_pix) begin
    lk_p <= {lk_p[0], locked && !vid_hold};
    if (!lk_p[1]) ser_rst_cnt <= 5'd0;
    else if (!ser_rst_cnt[4]) ser_rst_cnt <= ser_rst_cnt + 5'd1;
end
wire ser_rst = !ser_rst_cnt[4];

/* verilator lint_off PINCONNECTEMPTY */
generate for (gi = 0; gi < 4; gi = gi + 1) begin : g_tmds
    wire sh1, sh2, ser;
    OSERDESE2 #(
        .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .TRISTATE_WIDTH(1),
        .SERDES_MODE("MASTER"), .INIT_OQ(1'b0), .INIT_TQ(1'b0), .SRVAL_OQ(1'b0), .SRVAL_TQ(1'b0),
        .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
    ) ser_m (
        .OQ(ser), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(), .SHIFTOUT2(), .TBYTEOUT(),
        .CLK(clk_pix5), .CLKDIV(clk_pix), .RST(ser_rst), .OCE(1'b1),
        .D1(tmds[gi][0]), .D2(tmds[gi][1]), .D3(tmds[gi][2]), .D4(tmds[gi][3]),
        .D5(tmds[gi][4]), .D6(tmds[gi][5]), .D7(tmds[gi][6]), .D8(tmds[gi][7]),
        .SHIFTIN1(sh1), .SHIFTIN2(sh2),
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0));
    OSERDESE2 #(
        .DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .TRISTATE_WIDTH(1),
        .SERDES_MODE("SLAVE"), .INIT_OQ(1'b0), .INIT_TQ(1'b0), .SRVAL_OQ(1'b0), .SRVAL_TQ(1'b0),
        .TBYTE_CTL("FALSE"), .TBYTE_SRC("FALSE")
    ) ser_s (
        .OQ(), .OFB(), .TQ(), .TFB(), .SHIFTOUT1(sh1), .SHIFTOUT2(sh2), .TBYTEOUT(),
        .CLK(clk_pix5), .CLKDIV(clk_pix), .RST(ser_rst), .OCE(1'b1),
        .D1(1'b0), .D2(1'b0), .D3(tmds[gi][8]), .D4(tmds[gi][9]),
        .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
        .SHIFTIN1(1'b0), .SHIFTIN2(1'b0),
        .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0));
    OBUFDS obuf_tmds (.I(ser), .O(hdmi_p_o[gi]), .OB(hdmi_n_o[gi]));
end endgenerate
/* verilator lint_on PINCONNECTEMPTY */

// ---------------------------------------------------------------------------
// VGA / RGB, issue 5: ADV7125 (upper nibble, vgaclk_o rising) + 74ALVC574
// (lower nibble, vgaclkn_o).  As the official top: colour taken on the
// falling edge of the pixel clock into ODDRs clocked by the +3 ns clock;
// syncs two extra clks for the ADV7125 pipeline.

reg  [23:0] rgb_n = 24'd0;
reg  [1:0]  hs_d = 2'b11, vs_d = 2'b11;
always @(negedge clk_pix) rgb_n <= {vga_r, vga_g, vga_b};
always @(posedge clk_pix) begin
    hs_d <= {hs_d[0], vga_hs_n};
    vs_d <= {vs_d[0], vga_vs_n};
end

ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vgaclk (
    .Q(vgaclk_o), .C(clk_pix), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));
ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vgaclkn (
    .Q(vgaclkn_o), .C(clk_pix), .CE(1'b1), .D1(1'b0), .D2(1'b1), .R(1'b0), .S(1'b0));
ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_hs (
    .Q(hsync_o), .C(clk_pix), .CE(1'b1), .D1(hs_d[1]), .D2(hs_d[1]), .R(1'b0), .S(1'b0));
ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vs (
    .Q(vsync_o), .C(clk_pix), .CE(1'b1), .D1(vs_d[1]), .D2(vs_d[1]), .R(1'b0), .S(1'b0));

generate for (gi = 0; gi < 4; gi = gi + 1) begin : g_rgb
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) oddr_r (
        .Q(rgb_r_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(rgb_n[16+gi]), .D2(rgb_n[20+gi]), .R(1'b0), .S(1'b0));
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) oddr_g (
        .Q(rgb_g_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(rgb_n[8+gi]), .D2(rgb_n[12+gi]), .R(1'b0), .S(1'b0));
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) oddr_b (
        .Q(rgb_b_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(rgb_n[gi]), .D2(rgb_n[4+gi]), .R(1'b0), .S(1'b0));
end endgenerate

// ---------------------------------------------------------------------------
// Reboot into the Next core (flash slot 1) via ICAPE2 IPROG (official
// flashboot_256, clock < 20 MHz)

reg [1:0] rb_s = 2'b00, ir_s = 2'b11;
always @(posedge clk_icap) begin
    rb_s <= {rb_s[0], reboot};
    ir_s <= {ir_s[0], !locked};
end

flashboot_256 fpga_config (
    .i_CLK(clk_icap), .i_reset(ir_s[1]), .i_start(rb_s[1]), .i_coreid(4'd1));

endmodule

`default_nettype wire
