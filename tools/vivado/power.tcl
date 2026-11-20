# power.tcl - power estimate of an existing D32Next build (GPLv3).
#
#   Vivado Tcl console:  set dcp /abs/path/build/ks3/post_route.dcp
#                        source /abs/path/tools/vivado/power.tcl
#   batch:  vivado -mode batch -source tools/vivado/power.tcl -tclargs build/ks3/post_route.dcp
#
# Opens the routed checkpoint of tools/vivado/build.tcl (it carries our XDC)
# and writes, next to it: power.rpt (summary, per clock, hierarchy to depth 4,
# confidence level), check_timing.rpt (unclocked registers, unconstrained
# clocks, combinational loops) and clocks.rpt.  What to read: docs/BOARD.md
# "Power estimate".  RC1 Dragon: 0.77 W total (MMCMs 0.48 W, I/O 0.15 W).
if {![info exists dcp] || $dcp eq ""} { set dcp [expr {[info exists argv] ? [lindex $argv 0] : ""}] }
if {$dcp eq ""} { error "D32Next: set dcp <build dir>/post_route.dcp first (or -tclargs <dcp>)" }
set dir [file dirname [file normalize $dcp]]
open_checkpoint $dcp
check_timing -file $dir/check_timing.rpt
report_clocks -file $dir/clocks.rpt
set_operating_conditions -heatsink none -airflow 0   ;# the KS3: no heat sink, no fan
report_power -hierarchical_depth 4 -file $dir/power.rpt
set f [open $dir/power.rpt]; set r [read $f]; close $f
foreach l [split $r \n] {
    if {[regexp {Total On-Chip Power|Junction Temperature|Confidence Level} $l]} { puts "D32Next: [string trim $l]" }
}
puts "D32Next: reports in $dir (power.rpt, check_timing.rpt, clocks.rpt)"
