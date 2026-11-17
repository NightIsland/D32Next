# dead1real.tcl - the real D32_DEAD1 timing of a -d1 build, without a rebuild.
# No longer needed for builds after m103 (M10): build.tcl reads
# rtl/board/ks3_dead1.xdc (these constraints) for a -d1 build.  Kept for
# checkpoints built before that.
# ks3_timing.xdc enables its DEAD1 block only when it finds tclk_reg cells,
# which synthesis renames, so a -d1 build is still timed as if DEAD1 were off.
# This opens the routed -d1 checkpoint and applies the DEAD1 constraints
# itself:
# - the CPU and the flops it loads at its strobe get one clk;
# - CPU -> SAM through a_bus/rnw_bus keeps two.
# Vivado: Tools > Run Tcl Script (this file stays in core-<hash>/tools/vivado).
# Output: build/ks3-d1/dead1_real.rpt and a WNS line in the Tcl console.
set out [file normalize [file join [file dirname [info script]] .. .. build ks3-d1]]
open_checkpoint $out/post_route.dcp
set core [get_cells -hierarchical -filter {NAME =~ board/core/* && REF_NAME =~ FD*}]
set f {REF_NAME =~ FD* && (NAME =~ board/core/cpu/*}
foreach p {tclk fq fq_h pw pw_a pw_d pw_n pw_r dbus dbg_bwin dbg_skip dbg_cyc dbg_wh dbg_whit dbg_wpc dbg_hc dbg_hv dbg_hw} { append f " || NAME =~ board/core/${p}_reg*" }
set dead [get_cells -hierarchical -filter "$f)"]
puts "D32Next DEAD1: [llength $dead] strobe flops; tclk-like cells: [get_cells -quiet -hierarchical -filter {NAME =~ board/core/*tclk*}]"
# same -from/-to specificity as the xdc's 2-clk set: the later constraint wins
set_multicycle_path 1 -setup -from $dead -to $core
set_multicycle_path 0 -hold  -from $dead -to $core
set_multicycle_path 1 -setup -from $core -to $dead
set_multicycle_path 0 -hold  -from $core -to $dead
set sam [get_cells -hierarchical -filter {NAME =~ board/core/sam/* && REF_NAME =~ FD*}]
set abus [get_nets -quiet {board/core/a_bus[*] board/core/rnw_bus board/core/a_sel[*] board/core/rnw_sel}]
set cpu [get_cells -hierarchical -filter {NAME =~ board/core/cpu/* && REF_NAME =~ FD*}]
set_multicycle_path 2 -setup -from $cpu -through $abus -to $sam
set_multicycle_path 1 -hold  -from $cpu -through $abus -to $sam
report_timing_summary -max_paths 20 -file $out/dead1_real.rpt
report_timing -from $cpu -to $cpu -max_paths 3 -file $out/dead1_cpu.rpt -append
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
puts "D32Next DEAD1 (real constraints): WNS=$wns ns  WHS=$whs ns  (see $out/dead1_real.rpt)"
