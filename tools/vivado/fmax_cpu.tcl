# fmax_cpu.tcl - D32Next M10.3: how fast can rtl/mc6809i.v (alone, and with
# the SAM) be clocked on the KS3's xc7a35tcsg324-2?  Non-project mode,
# out-of-context, default directives; a few minutes per target.
#
#   cd <repo> && vivado -mode batch -source tools/vivado/fmax_cpu.tcl
#   Vivado GUI (no project open): Tools > Run Tcl Script... > this file, or in
#   the Tcl console:  source /abs/path/to/repo/tools/vivado/fmax_cpu.tcl
#
# Settings (GUI can't set environment variables): edit the gui() lines below,
# or set Tcl variables of the same names in the Tcl console before sourcing,
# e.g.  set FMAX_TARGETS cpu ; set FMAX_CPU_NS 6.0
#   FMAX_TARGETS  "cpu cone" (default) - cpu = mc6809i alone; cone = mc6809i
#                 driving sam6883 (the CPU -> SAM register-write path that is
#                 multicycle-2 in the real build)
#   FMAX_CPU_NS   clock period for cpu  (default 8.0 ns = 125 MHz, tight)
#   FMAX_CONE_NS  clock period for cone (default 20.0 ns = 50 MHz, tight)
#   FMAX_OUT      output directory (default <repo>/build/fmax)
#
# Each target is wrapped with registers on every input and output, so every
# path is register to register and nothing depends on I/O constraints:
#   in_*  -> CPU    : D bus / interrupt inputs into the core
#   CPU   -> CPU    : the core's own state (ALU, flags, EA, sequencer)
#   CPU   -> out_*  : ADDR / DOut / RnW, combinational from state (what the
#                     SAM and RAM see in the clk after e_fall)
# fmax = 1 / (period - WNS).  The CPU advances one bus cycle per e_fall, so
# fmax is the best case of "bus cycles per second" if one bus cycle took one
# clk; with a synchronous BRAM a bus cycle needs at least 2 clks (docs/
# investigations/speed.md).
#
# Output: <out>/fmax_summary.txt (WNS, fmax, LUT/FF, the 10 worst paths and
# the worst path per group), plus timing/utilisation reports per target.
# Send fmax_summary.txt back.

# ---- GUI settings ("" = not set) ----
set gui(FMAX_TARGETS) ""
set gui(FMAX_CPU_NS)  ""
set gui(FMAX_CONE_NS) ""
set gui(FMAX_OUT)     ""
# ----
proc fopt {name def} {
    if {$::gui($name) ne ""} { return $::gui($name) }
    if {[info exists ::$name] && [set ::$name] ne ""} { return [set ::$name] }
    expr {[info exists ::env($name)] && $::env($name) ne "" ? $::env($name) : $def}
}
if {[llength [info commands get_projects]] && [llength [get_projects -quiet]]} {
    error "D32Next: close the open project first (File > Close Project); this is a non-project run"
}
set root [file normalize [file join [file dirname [info script]] .. ..]]
set out  [file normalize [fopt FMAX_OUT [file join $root build fmax]]]
file mkdir $out
set part xc7a35tcsg324-2

# register-wrapped tops (written next to the reports)
set f [open $out/fmax_wrap.v w]
puts $f {
`default_nettype none
module fmax_cpu (
    input  wire clk,
    input  wire [7:0] d, input wire ef, qf, irq, firq, nmi, halt, rst,
    output reg  [15:0] out_a, output reg [7:0] out_do, output reg out_rnw
);
reg [7:0] in_d; reg in_ef, in_qf, in_irq, in_firq, in_nmi, in_halt, in_rst;
wire [15:0] a; wire [7:0] dout; wire rnw;
always @(posedge clk) begin
    in_d <= d; in_ef <= ef; in_qf <= qf; in_irq <= irq; in_firq <= firq;
    in_nmi <= nmi; in_halt <= halt; in_rst <= rst;
    out_a <= a; out_do <= dout; out_rnw <= rnw;
end
mc6809i cpu (.D(in_d), .DOut(dout), .ADDR(a), .RnW(rnw), .clk(clk),
    .e_fall(in_ef), .q_fall(in_qf), .BS(), .BA(), .nIRQ(~in_irq), .nFIRQ(~in_firq),
    .nNMI(~in_nmi), .AVMA(), .BUSY(), .LIC(), .nHALT(~in_halt), .nRESET(~in_rst),
    .nDMABREQ(1'b1), .RegData());
endmodule

module fmax_cone (
    input  wire clk,
    input  wire [7:0] d, input wire ce, irq, firq, rst, vf, hs, fs,
    output reg  [7:0] out_zrow, out_zcol, out_vrow, out_vcol, out_do,
    output reg  [2:0] out_s, output reg out_we, out_ras0, out_cs
);
reg [7:0] in_d; reg in_ce, in_irq, in_firq, in_rst, in_vf, in_hs, in_fs;
wire [15:0] a; wire [7:0] dout, zrow, zcol, vrow, vcol; wire rnw, e_fall, q_fall, we_n, ras0, cs;
wire [2:0] s;
always @(posedge clk) begin
    in_d <= d; in_ce <= ce; in_irq <= irq; in_firq <= firq; in_rst <= rst;
    in_vf <= vf; in_hs <= hs; in_fs <= fs;
    out_zrow <= zrow; out_zcol <= zcol; out_vrow <= vrow; out_vcol <= vcol;
    out_do <= dout; out_s <= s; out_we <= we_n; out_ras0 <= ras0; out_cs <= cs;
end
mc6809i cpu (.D(in_d), .DOut(dout), .ADDR(a), .RnW(rnw), .clk(clk),
    .e_fall(e_fall | in_rst), .q_fall(q_fall), .BS(), .BA(), .nIRQ(~in_irq), .nFIRQ(~in_firq),
    .nNMI(1'b1), .AVMA(), .BUSY(), .LIC(), .nHALT(1'b1), .nRESET(~in_rst),
    .nDMABREQ(1'b1), .RegData());
sam6883 sam (.clk(clk), .ce(in_ce), .reset(in_rst), .a(a), .rnw(rnw), .s(s),
    .cycle_start(cs), .e_fall(e_fall), .q_fall(q_fall), .e(), .q(),
    .ram_we_n(we_n), .ras0(ras0), .ras1(), .zrow(zrow), .zcol(zcol),
    .vdg_fetch(in_vf), .vrow(vrow), .vcol(vcol), .hs_n(in_hs), .fs_n(in_fs), .cr());
endmodule
`default_nettype wire
}
close $f

proc pinfo {p} {
    format "%7.3f ns  %2d levels  %s -> %s" [get_property DATAPATH_DELAY $p] \
        [get_property LOGIC_LEVELS $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]
}

set sum [open $out/fmax_summary.txt w]
puts $sum "D32Next fmax_cpu.tcl  [clock format [clock seconds]]  Vivado [version -short]  part $part"
puts $sum "source: $root  (git: [expr {[catch {exec git -C $root rev-parse --short HEAD} r] ? "?" : $r}])"

read_verilog $root/rtl/mc6809i.v $root/rtl/sam6883.v $out/fmax_wrap.v
foreach t [fopt FMAX_TARGETS "cpu cone"] {
    set per [expr {$t eq "cpu" ? [fopt FMAX_CPU_NS 8.0] : [fopt FMAX_CONE_NS 20.0]}]
    puts "D32Next fmax: target $t at $per ns"
    close_design -quiet
    synth_design -top fmax_$t -part $part -mode out_of_context
    create_clock -name clk -period $per [get_ports clk]
    opt_design
    place_design
    route_design
    report_timing_summary -max_paths 10 -file $out/${t}_timing.rpt
    report_utilization -file $out/${t}_util.rpt

    set wp  [lindex [get_timing_paths -max_paths 1 -setup] 0]
    set wns [get_property SLACK $wp]
    set lut [llength [get_cells -hier -filter {REF_NAME =~ LUT*}]]
    set ff  [llength [get_cells -hier -filter {REF_NAME =~ FD*}]]
    puts $sum "\n== $t: period $per ns, WNS $wns ns -> critical path [format %.3f [expr {$per - $wns}]] ns,\
fmax [format %.1f [expr {1000.0 / ($per - $wns)}]] MHz;  $lut LUT, $ff FF"
    puts $sum "-- 10 worst paths"
    foreach p [get_timing_paths -max_paths 10 -nworst 1 -setup] { puts $sum "   [pinfo $p]" }
    puts $sum "-- worst per group"
    set cpu  [get_cells -hier -filter {IS_SEQUENTIAL && NAME =~ cpu/*}]
    set sam  [get_cells -hier -quiet -filter {IS_SEQUENTIAL && NAME =~ sam/*}]
    set inr  [get_cells -filter {IS_SEQUENTIAL && NAME =~ in_*}]
    set outr [get_cells -filter {IS_SEQUENTIAL && NAME =~ out_*}]
    set groups [list "in_* -> cpu" $inr $cpu "cpu -> cpu" $cpu $cpu "cpu -> out_*" $cpu $outr]
    if {[llength $sam]} { lappend groups "cpu -> sam" $cpu $sam "sam -> cpu" $sam $cpu "sam -> sam" $sam $sam "sam -> out_*" $sam $outr }
    foreach {name from to} $groups {
        set p [get_timing_paths -quiet -max_paths 1 -setup -from $from -to $to]
        puts $sum [format "   %-13s %s" $name [expr {[llength $p] ? [pinfo $p] : "(none)"}]]
    }
    flush $sum
}
close $sum
puts "D32Next fmax: done, see $out/fmax_summary.txt"
