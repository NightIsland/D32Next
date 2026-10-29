# bram_hier.tcl - per-module BRAM/LUT report of a finished build (GPLv3).
# Vivado Tcl console (no project open):  source <core>/tools/vivado/bram_hier.tcl
# Reads build/ks3-cp2/post_route.dcp (edit DCP below for another build) and
# writes build/ks3-cp2/util_hier.rpt next to it.
set root [file normalize [file join [file dirname [info script]] .. ..]]
set DCP  $root/build/ks3-cp2/post_route.dcp
open_checkpoint $DCP
report_utilization -hierarchical -hierarchical_depth 4 -file [file dirname $DCP]/util_hier.rpt
close_design
puts "wrote [file dirname $DCP]/util_hier.rpt"
