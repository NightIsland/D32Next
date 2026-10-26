# ks3_timing.xdc - D32Next timing constraints for ks3_top (Vivado).
#
# 50 MHz in; Vivado derives every MMCM output (rtl/board/ks3_top.v):
#   mmcm1/CLKOUT0 clk_sys    28.4375 MHz   core, loader, keyboard, audio
#   mmcm1/CLKOUT1 clk_x     284.375  MHz   MMCM2 input only
#   mmcm1/CLKOUT2 clk_icap   14.21875 MHz  ICAPE2 (flashboot)
#   mmcm2/CLKOUT0 clk_pix5  134.704  MHz   TMDS serialiser
#   mmcm2/CLKOUT1 clk_pix    26.9408 MHz   video timing, HDMI encoder, VGA
#   mmcm2/CLKOUT2 clk_pix_ph 26.9408 MHz   +3.05 ns, VGA RGB ODDRs
create_clock -period 20.000 -name clk50 [get_ports clock_50_i]

set clk_sys  [get_clocks -of_objects [get_pins mmcm1/CLKOUT0]]
set clk_icap [get_clocks -of_objects [get_pins mmcm1/CLKOUT2]]
set clk_vid  [get_clocks -of_objects [get_pins {mmcm2/CLKOUT0 mmcm2/CLKOUT1 mmcm2/CLKOUT2}]]

# clk_pix is exactly 18/19 of clk_sys, but the domains only meet through
# the dual-clock line buffers, a frame-start toggle (2-FF sync), an audio
# snapshot handshake and quasi-static settings (ks3_board.v), so they are
# treated as asynchronous.  The video clocks stay timed among themselves
# (pix -> pix5 serialiser load, pix falling edge -> pix_ph ODDRs).
set_clock_groups -asynchronous -group $clk_sys -group $clk_icap -group $clk_vid

# Asynchronous inputs: synchronised / debounced in the fabric
set_false_path -from [get_ports {btn_reset_n_i btn_multiface_n_i btn_divmmc_n_i}]
set_false_path -from [get_ports {ps2_clk_io ps2_data_io ps2_pin2_io ps2_pin6_io}]
set_false_path -from [get_ports {joyp1_i joyp2_i joyp3_i joyp4_i joyp6_i joyp9_i}]
set_false_path -from [get_ports {keyb_col_i[*] ear_port_i}]
# Slow or static outputs
set_false_path -to [get_ports {keyb_row_o[*] joyp7_o joysel_o audioext_l_o audioext_r_o audioint_o}]

# SRAM, VGA and HDMI pins have no input/output delays, as in the official
# issue 5 project: the SRAM is accessed from IOB registers with a full
# 35 ns clk_sys period per phase (sram_ctl.v), the video pins come from
# IOB ODDRs.
