// sd_dac.v - first-order sigma-delta audio DAC, one output pin (D32Next, GPLv3).
//
// W-bit unsigned input, one bit out per clk, pulse density din / 2^W (din is
// sampled every clk).  The accumulator has two guard bits; when its top bit
// (the 1-bit quantiser) is set, the feedback adds 3 * 2^W, i.e. subtracts 2^W
// modulo 2^(W+2).  The output is that bit, registered.  Reset: accumulator
// 2^W (mid-scale), output 0.  Same bit stream as the XAPP154-style DAC the
// board used before (checked bit for bit: sim/board make dac).  The pin needs
// an RC low-pass, which the Next has on its audio outputs.
`default_nettype none

module sd_dac #(
    parameter W = 12
) (
    input  wire         clk,
    input  wire         reset,
    input  wire [W-1:0] din,
    output reg          dout = 1'b0
);

reg [W+1:0] acc = {2'b01, {W{1'b0}}};

always @(posedge clk)
    if (reset) begin
        acc  <= {2'b01, {W{1'b0}}};
        dout <= 1'b0;
    end else begin
        acc  <= acc + {{2{acc[W+1]}}, {W{1'b0}}} + {2'b00, din};
        dout <= acc[W+1];
    end

endmodule
