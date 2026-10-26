# build.tcl - D32Next KS3 (ZX Spectrum Next issue 5) bitstream, non-project mode.
#
#   cd <repo> && vivado -mode batch -source tools/vivado/build.tcl
#   (optional: -tclargs <outdir>, default build/ks3)
#
# Needs Vivado 2023.1 or later (free/ML Standard edition covers xc7a35t).
# Output: <outdir>/ks3_top.bit (rename to core.bit for the Next SD card,
# docs/BOARD.md), plus timing / utilisation reports and checkpoints.

set root [file normalize [file join [file dirname [info script]] .. ..]]
set out  [expr {[llength $argv] > 0 ? [file normalize [lindex $argv 0]] : [file join $root build ks3]}]
file mkdir $out
set_part xc7a35tcsg324-2

# machine (Verilog-2005) and board logic
read_verilog [list \
    $root/rtl/mc6809i.v $root/rtl/sam6883.v $root/rtl/vdg6847.v $root/rtl/pia6821.v \
    $root/rtl/dragon_core.v \
    $root/rtl/board/sram_ctl.v $root/rtl/board/ks3_board.v $root/rtl/board/ks3_top.v \
    $root/rtl/board/next/hdmidataencoder.v]
# official ZX Next blocks (VHDL, GPLv3 headers in the files)
read_vhdl [list \
    $root/rtl/board/next/hdmidelay.vhd $root/rtl/board/next/encoder.vhd \
    $root/rtl/board/next/hdmi.vhd $root/rtl/board/next/hdmi_out_xilinx_a7.vhd \
    $root/rtl/board/next/membrane.vhd $root/rtl/board/next/md6_joystick_connector_x2.vhd \
    $root/rtl/board/next/flashboot_256.vhd $root/rtl/board/next/dac.vhd]
read_xdc $root/rtl/board/ks3.xdc
read_xdc $root/rtl/board/ks3_timing.xdc

# Set to 1 for the slow "Explore" directives (official project style). Default
# directives are much faster, which matters under x64 emulation; use Explore only
# if timing fails with the defaults.
set explore 0
set log [open $out/progress.log w]
proc step {name} {
    global log out
    puts $log "[clock format [clock seconds] -format %H:%M:%S] $name done"; flush $log
    report_timing_summary -max_paths 10 -file $out/timing_$name.rpt
}
puts $log "[clock format [clock seconds] -format %H:%M:%S] start (explore=$explore)"; flush $log

synth_design -top ks3_top -part xc7a35tcsg324-2
write_checkpoint -force $out/post_synth.dcp
report_utilization -file $out/utilization_synth.rpt
step synth

if {$explore} {
    opt_design -directive ExploreWithRemap;  step opt
    place_design -directive Explore;         write_checkpoint -force $out/post_place.dcp; step place
    phys_opt_design -directive Explore;      step physopt
    route_design -directive Explore;         step route
    phys_opt_design -directive Explore;      step physopt2
} else {
    opt_design;   step opt
    place_design; write_checkpoint -force $out/post_place.dcp; step place
    route_design; step route
}
write_checkpoint -force $out/post_route.dcp

report_timing_summary -max_paths 20 -file $out/timing.rpt
report_utilization -file $out/utilization.rpt
report_clocks -file $out/clocks.rpt
report_clock_interaction -file $out/clock_interaction.rpt
report_drc -file $out/drc.rpt

# bitstream: SPI x4 / 32-bit address / 40 MHz options come from ks3.xdc
# (copied from the official zxnext_pins_issue5.xdc)
write_bitstream -force $out/ks3_top.bit

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -hold]]
puts "D32Next: bitstream $out/ks3_top.bit  WNS=$wns ns  WHS=$whs ns"
puts $log "[clock format [clock seconds] -format %H:%M:%S] bitstream WNS=$wns WHS=$whs"; close $log
if {$wns < 0 || $whs < 0} { puts "D32Next: WARNING timing not met, see $out/timing.rpt" }
