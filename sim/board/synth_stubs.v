// yosys-only stubs for the two official VHDL files that need the Xilinx
// unisim library (GHDL has none).  Both are tiny: 4 ODDR + 4 OBUFDS + ~45 FF
// (hdmi_out_xilinx_a7), ICAPE2 + ~10 FF (flashboot_256).
(* blackbox *) module hdmi_out_xilinx_a7 (input clock_pixel_i, input clock_tdms_i, input clock_tdms_n_i,
    input [9:0] red_i, input [9:0] green_i, input [9:0] blue_i, output [3:0] tmds_out_p, output [3:0] tmds_out_n);
endmodule
(* blackbox *) module flashboot_256 (input i_CLK, input i_reset, input i_start, input [3:0] i_coreid);
endmodule
