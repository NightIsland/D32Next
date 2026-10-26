// sram_ctl.v - byte port onto the KS3 (Next issue 5) 2M x 16 SRAM (D32Next, GPLv3).
//
// Byte address convention = the Next's (zxnext_top_issue5.vhd SRAM interface):
// byte address S (22 bits) -> ram_addr = S[21:1], lane = S[0]: even bytes on
// D7:0 (LB), odd bytes on D15:8 (UB).  In config mode the Next maps nextreg
// 0x04 page P at Z80 0x0000-0x3FFF, i.e. S = {P, A13..A0} = P*16384 + offset,
// so a file the firmware loads at page P byte N is at S = P*16384 + N here.
// The PCB-level A10/A18 swap is invisible: both cores drive the same pins.
//
// wide = 1: 16-bit word access at the word addr[21:1] (both lanes; wdata and
// rdata are the whole word, LB = [7:0]).  wide = 0: byte access, wdata[7:0]
// written, the byte in rdata[7:0].
// One request at a time.  Hold req (with we/addr/wdata stable) until ack; ack
// is a one-clk pulse, rdata is valid with it.  A request is accepted only
// when ack is low, so a client may change addr in the ack clk and keep req up.
// Timing at 28.4375 MHz (35.2 ns/clk; IS61WV204816 is 10 ns):
//   read : clk0 drive addr/CE/OE, clk1 sample data -> ack     (2 clks)
//   write: clk0 addr/CE, clk1 data + WE low, clk2 WE high, clk3 release (4 clks)
`default_nettype none

module sram_ctl (
    input  wire        clk,
    input  wire        reset,
    input  wire        req,
    input  wire        we,
    input  wire        wide,
    input  wire [21:0] addr,
    input  wire [15:0] wdata,
    output reg         ack,
    output reg  [15:0] rdata,
    // pins (tristate handled by the top: ram_data_io = dq_oe ? dq_o : 'Z')
    (* IOB = "TRUE" *) output reg [20:0] ram_a,
    (* IOB = "TRUE" *) output reg        ram_cs_n,
    (* IOB = "TRUE" *) output reg        ram_oe_n,
    (* IOB = "TRUE" *) output reg        ram_we_n,
    (* IOB = "TRUE" *) output reg        ram_lb_n,
    (* IOB = "TRUE" *) output reg        ram_ub_n,
    (* IOB = "TRUE" *) output reg [15:0] dq_o,
    output reg         dq_oe,
    input  wire [15:0] dq_i
);

localparam S_IDLE = 3'd0, S_RD = 3'd1, S_W1 = 3'd2, S_W2 = 3'd3, S_W3 = 3'd4;
reg [2:0] state = S_IDLE;
reg       hi = 1'b0;                 // odd byte (byte access only)

initial begin
    ack = 1'b0; rdata = 16'd0; ram_a = 21'd0; ram_cs_n = 1'b1; ram_oe_n = 1'b1;
    ram_we_n = 1'b1; ram_lb_n = 1'b1; ram_ub_n = 1'b1; dq_o = 16'd0; dq_oe = 1'b0;
end

always @(posedge clk) begin
    ack <= 1'b0;
    if (reset) begin
        state <= S_IDLE; ram_cs_n <= 1'b1; ram_oe_n <= 1'b1; ram_we_n <= 1'b1;
        ram_lb_n <= 1'b1; ram_ub_n <= 1'b1; dq_oe <= 1'b0;
    end else case (state)
    S_IDLE:
        if (req && !ack) begin
            ram_a <= addr[21:1]; hi <= addr[0] & !wide;
            ram_cs_n <= 1'b0;
            ram_lb_n <= addr[0] & !wide; ram_ub_n <= ~addr[0] & !wide;
            ram_oe_n <= we;
            dq_o <= wide ? wdata : {wdata[7:0], wdata[7:0]};
            state <= we ? S_W1 : S_RD;
        end
    S_RD: begin
        rdata <= hi ? {dq_i[7:0], dq_i[15:8]} : dq_i;
        ack <= 1'b1;
        ram_cs_n <= 1'b1; ram_oe_n <= 1'b1; ram_lb_n <= 1'b1; ram_ub_n <= 1'b1;
        state <= S_IDLE;
    end
    S_W1: begin dq_oe <= 1'b1; ram_we_n <= 1'b0; state <= S_W2; end
    S_W2: begin ram_we_n <= 1'b1; state <= S_W3; end
    default: begin                       // S_W3
        dq_oe <= 1'b0; ack <= 1'b1;
        ram_cs_n <= 1'b1; ram_lb_n <= 1'b1; ram_ub_n <= 1'b1;
        state <= S_IDLE;
    end
    endcase
end

endmodule

`default_nettype wire
