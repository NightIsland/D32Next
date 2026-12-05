# ks3_timing.xdc - D32Next timing constraints for ks3_top (Vivado).
#
# 50 MHz in; Vivado derives every MMCM output (rtl/board/ks3_top.v).  Two
# chains, both always running; BUFGMUX_CTRLs select one by machine (pkg2):
#   chain A, Dragon 64              chain B, Dragon 32
#   mmcm1/CLKOUT0 28.4375 MHz      mmcm3/CLKOUT0 28.637566 MHz  clk_sys: core, board, helper
#   mmcm1/CLKOUT1 284.375 MHz      mmcm3/CLKOUT1 71.217 MHz     clk_x: video MMCM input only
#   mmcm1/CLKOUT2 14.21875 MHz     -                            clk_icap: ICAPE2 (both)
#   mmcm2/CLKOUT0 134.704 MHz      mmcm4/CLKOUT0 135.652 MHz    clk_pix5: TMDS serialiser
#   mmcm2/CLKOUT1 26.9408 MHz      mmcm4/CLKOUT1 27.1303 MHz    clk_pix: video, HDMI, VGA
#   mmcm2/CLKOUT2 26.9408 +3.05 ns mmcm4/CLKOUT2 27.1303 +3.03  clk_pix_ph: VGA RGB ODDRs
#   (VIDEO_FB build: mmcm2 from the 50 MHz input, 135 / 27.000 / 27.000 MHz,
#   for both machines; no mmcm4.  mmcm4 is in a generate block, hence the
#   name filter.)  Both chains are timed; chain B (28.64 MHz) is the tighter.
create_clock -period 20.000 -name clk50 [get_ports clock_50_i]

set m4 {NAME =~ *mmcm4/CLKOUT0 || NAME =~ *mmcm4/CLKOUT1 || NAME =~ *mmcm4/CLKOUT2}
set clk_sys  [get_clocks -of_objects [get_pins {mmcm1/CLKOUT0 mmcm3/CLKOUT0}]]
set clk_icap [get_clocks -of_objects [get_pins mmcm1/CLKOUT2]]
set clk_vid  [get_clocks -of_objects [get_pins -hierarchical -filter "NAME =~ mmcm2/CLKOUT0 || NAME =~ mmcm2/CLKOUT1 || NAME =~ mmcm2/CLKOUT2 || $m4"]]

# clk_pix is exactly 18/19 of clk_sys, but the domains only meet through
# the dual-clock line buffers, a frame-start toggle (2-FF sync), an audio
# snapshot handshake and quasi-static settings (ks3_board.v), so they are
# treated as asynchronous.  The video clocks stay timed among themselves
# (pix -> pix5 serialiser load, pix falling edge -> pix_ph ODDRs).
set_clock_groups -asynchronous -group $clk_sys -group $clk_icap -group $clk_vid

# The chains meet only in the BUFGMUX_CTRLs (glitch-free: a switch stretches
# one low phase), so no path runs from one chain's clock to the other's.
# (VIDEO_FB: the shared video clocks sit in group A; they are asynchronous to
# both clk_sys clocks anyway.)
set_clock_groups -logically_exclusive \
    -group [get_clocks -of_objects [get_pins {mmcm1/CLKOUT0 mmcm2/CLKOUT0 mmcm2/CLKOUT1 mmcm2/CLKOUT2}]] \
    -group [get_clocks -of_objects [get_pins -hierarchical -filter "NAME =~ mmcm3/CLKOUT0 || $m4"]]
# The select (ks3_board clk_d64, a clk_sys flop) may change at any time: the
# BUFGMUX_CTRL S pins resynchronise it to each input clock.
set_false_path -to [get_pins -hierarchical -filter {NAME =~ *bufg_*/S0 || NAME =~ *bufg_*/S1 || NAME =~ *bufg_*/S}]

# Asynchronous inputs: synchronised / debounced in the fabric
set_false_path -from [get_ports {btn_reset_n_i btn_multiface_n_i btn_divmmc_n_i}]
set_false_path -from [get_ports {ps2_clk_io ps2_data_io ps2_pin2_io ps2_pin6_io}]
set_false_path -from [get_ports {joyp1_i joyp2_i joyp3_i joyp4_i joyp6_i joyp9_i}]
set_false_path -from [get_ports {keyb_col_i[*] ear_port_i}]
# Slow or static outputs
set_false_path -to [get_ports {keyb_row_o[*] joyp7_o joysel_o audioext_l_o audioext_r_o audioint_o mic_port_o}]
# SD SPI (helper): SCLK, MOSI and CS come from clk_sys flip-flops and MISO is
# sampled one or more clks after the SCLK edge that launched it (half period
# >= 1 clk, set by firmware), so the pins are not timed against clk_sys.
set_false_path -to [get_ports {sd_sclk_o sd_mosi_o sd_cs0_n_o sd_cs1_n_o}]
set_false_path -from [get_ports sd_miso_i]

# SRAM, VGA and HDMI pins have no input/output delays, as in the official
# issue 5 project: the SRAM is accessed from IOB registers with a full
# 35 ns clk_sys period per phase (sram_ctl.v), the video pins come from
# IOB ODDRs.

# ---------------------------------------------------------------------------
# dragon_core: 2-clk paths between ce-only flip-flops
#
# The core advances only on ce, which is high in every other clk_sys clk
# (ks3_board.v: ce <= ~ce).  A flip-flop that loads only in ce clks changes
# only on the edge that ends a ce clk, and the next edge on which another such
# flip-flop loads is two clks later.  So every path between two of them has 2
# clks: setup multicycle 2, hold back to the launch edge (hold 1).  The core's
# critical path (CPU instruction/address -> SAM register-write "glitch" cone
# -> sam/b15, ~34 ns, 55 levels) is one of them.
#
# The set: every FD* cell under board/core (the CPU, SAM, PIAs, VDG and the
# glue flops), except those listed in ce_excl.  For each of them the RTL makes
# the next state equal to the current one in a clk without ce (an "if (ce)"
# enable, or an enable that includes ce: cycle_start, e_fall, q_fall,
# vdg_fetch, the warm-reset strobes), apart from cold reset, during which
# nothing they feed is used.  Memories (BRAM, LUTRAM, SRL) are not FD* cells
# and keep single-cycle timing.  sim/board checks every clk that no flop of
# the set changes on an edge that ends a clk without ce (tools/board/ce_flops.py
# reads ce_excl below to build that list; docs/BOARD.md).
#
# Excluded (they load in clks without ce):
#   kin, r_low, c_low, row_lo, col_lo, col_src
#                 keyboard ghosting matrix: one iteration step per clk
#   warm_req      reset_warm request latch: follows the board's reset_warm in
#                 any clk
#   ram_q, vdata, rom_q, cart_q
#                 RAM/ROM read registers: read every clk (BRAM output
#                 registers on the board; vdata is captured in the clk after
#                 the SAM's VDG fetch, which has no ce on the board)
#   vdg/fv, vdg/vram
#                 VDG fetch capture: written in the clk after vdg_fetch, with
#                 vdata
#   pia*/side_*/data_postwrite, control_postwrite
#                 one-clk hook strobes (unused by dragon_core, normally
#                 removed by synthesis)
#   tape/rbyte, rvalid, rbusy, rdrop, c_*
#                 CAS player media-port prefetch and CUE table engine (M5g):
#                 load on dsk_ack / dsk_req, which may come in any clk
#                 (rtl/cas_player.v)
#   fdc/dsk_*, q_st, h, h_i, h_pres, h_rem, f_q, f_done, g_*
#                 wd2797 disk-port sequencer (DragonDOS): runs every clk
#                 against ks3_board's media port (wd2797.v "Disk port")
#   mp_*, med_*, mr_*, fdc/dsk_drv, fdc/h_*
#                 D32Next M5b media: register port, descriptors, SRAM port
#                 arbiter, dirty bitmap (dragon_core.v "Media"), header
#                 decode per drive (wd2797.v): every clk
#   tf_cfg        tapefast config (media register 0x020), written by the
#                 register port in any clk, as mp_*
#   fdc/gr_done, lay_done, z_done, sw_*, z_act, z_s, z_j, zq_*, lay
#                 D32Next M5e write track: growth, layout table sweeps, zero
#                 fill (wd2797.v "Disk port"): every clk (lay is LUTRAM, not
#                 an FD cell; listed for the sim/board check)
#   rclr_a        D32Next M5d RAM clear address (dragon_core.v RAM_CLEAR):
#                 counts every clk during a cold reset
#   xm_*          D32Next M5h ROM port (dragon_core.v XROM = 1): the request
#                 goes out in the clk after cycle_start and the answer
#                 (rom_q/cart_q) comes on xm_ack, in any clk
#   dbgx_*        D32Next M11 CPU debug unit (dragon_core.v): a register
#                 write from a clk without ce, held for the next ce clk, and
#                 the RAM window index.  The unit's dbg_* flops (stop state,
#                 breakpoints, ...) stay in the set: they change only in ce
#                 clks, so hit -> cep is multicycle.  So do the CPU
#                 registers: the debug write port changes them only while
#                 the machine is stopped, thousands of clks before the next ce
#                 (sim/board's check allows exactly that, in clks with dbg_we)
#   fp_cfg, fp_tc, fp_clr
#                 D32Next M10.4 fast FP (dragon_core.v "Fast FP multiply"):
#                 FASTFP, written by the register port in any clk (as
#                 tf_cfg); the copy the ROM cache holds and its sweep, every
#                 clk (with rclr_a).  fp_on stays in the set (it loads at the
#                 CPU strobe, a ce clk at DEAD1 = 0; ks3_dead1.xdc)
#   bk_*          D32Next P1 Becker port queues (dragon_core.v "Becker port"):
#                 the outside side (bk_rx_*, bk_tx_*) and the head registers
#                 run every clk
set ce_excl {
    board/core/kin_reg*
    board/core/r_low_reg*
    board/core/c_low_reg*
    board/core/row_lo_reg*
    board/core/col_lo_reg*
    board/core/col_src_reg*
    board/core/warm_req_reg*
    board/core/ram_q_reg*
    board/core/rclr_a_reg*
    board/core/xm_*_reg*
    board/core/dbgx_*_reg*
    board/core/vdata_reg*
    board/core/rom_q_reg*
    board/core/cart_q_reg*
    board/core/vdg/fv_reg*
    board/core/vdg/vram_reg*
    board/core/pia*/side_*/data_postwrite_reg*
    board/core/pia*/side_*/control_postwrite_reg*
    board/core/tape/rbyte_reg*
    board/core/tape/rvalid_reg*
    board/core/tape/rbusy_reg*
    board/core/tape/rdrop_reg*
    board/core/tape/c_*_reg*
    board/core/fdc/dsk_req_reg*
    board/core/fdc/dsk_we_reg*
    board/core/fdc/dsk_addr_reg*
    board/core/fdc/dsk_wdata_reg*
    board/core/fdc/q_st_reg*
    board/core/fdc/h_reg*
    board/core/fdc/h_i_reg*
    board/core/fdc/h_pres_reg*
    board/core/fdc/h_rem_reg*
    board/core/fdc/f_q_reg*
    board/core/fdc/f_done_reg*
    board/core/fdc/g_*_reg*
    board/core/fdc/dsk_drv_reg*
    board/core/fdc/h_*_reg*
    board/core/fdc/gr_done_reg*
    board/core/fdc/lay_done_reg*
    board/core/fdc/z_done_reg*
    board/core/fdc/sw_*_reg*
    board/core/fdc/z_act_reg*
    board/core/fdc/z_s_reg*
    board/core/fdc/z_j_reg*
    board/core/fdc/zq_*_reg*
    board/core/fdc/lay_reg*
    board/core/mp_*_reg*
    board/core/med_*_reg*
    board/core/mr_*_reg*
    board/core/tf_cfg_reg*
    board/core/fp_cfg_reg*
    board/core/fp_tc_reg*
    board/core/fp_clr_reg*
    board/core/bk_*_reg*
}
# M10.2b (D32_DEAD1 = 1): tools/vivado/build.tcl reads ks3_dead1.xdc after
# this file, which gives the CPU and its strobe-driven flops one clk.
set ce_filter {NAME =~ board/core/* && REF_NAME =~ FD*}
foreach p $ce_excl { append ce_filter " && NAME !~ $p" }
set ce_ff [get_cells -hierarchical -filter $ce_filter]
set_multicycle_path 2 -setup -from $ce_ff -to $ce_ff
set_multicycle_path 1 -hold  -from $ce_ff -to $ce_ff
