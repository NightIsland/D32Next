# ks3_dead1.xdc - D32Next M10.2b timing overrides for a D32_DEAD1 = 1 build
# (dragon_core DEAD1).  tools/vivado/build.tcl reads it after ks3_timing.xdc
# only for that build; the same commands as tools/vivado/dead1real.tcl, which
# gave CPU -> CPU one-clk requirements on the routed 8 Nov checkpoint.  The
# overrides have the same -from/-to specificity as ks3_timing.xdc's 2-clk
# set, so these later ones win.
#
# In turbo the CPU strobes in any clk, so the CPU and the flops it loads at
# its strobe (tclk, fq, the posted-write buffer pw_*, dbus, the debug unit's
# window/skip/cycle count, watchpoint hit and trace-ring counters, M10.4's
# fp_on: the swap at the opcode fetch of safe_pc) get one
# clk on their paths to and from the core's flops (mc6809i alone: 8.5 ns).  The exception: CPU -> SAM through
# a_bus/rnw_bus or a_sel/rnw_sel (the SAM's register-write decode;
# dragon_core keeps those nets) keeps 2 clks: at 1x the CPU changes only in
# ce clks, and in turbo a_sel never selects the CPU's outputs (the SAM takes
# a waiting access from tq_a, loaded >= 1 tick after the CPU last changed).
# The debug stop's path from the CPU through cep stays single-cycle (real).
set d1_core [get_cells -hierarchical -filter {NAME =~ board/core/* && REF_NAME =~ FD*}]
set d1_dead [get_cells -hierarchical -filter {REF_NAME =~ FD* && (NAME =~ board/core/cpu/* || NAME =~ board/core/tclk_reg* || NAME =~ board/core/fq_reg* || NAME =~ board/core/fq_h_reg* || NAME =~ board/core/pw_*_reg* || NAME =~ board/core/dbus_reg* || NAME =~ board/core/dbg_bwin_reg* || NAME =~ board/core/dbg_skip_reg* || NAME =~ board/core/dbg_cyc_reg* || NAME =~ board/core/dbg_wh*_reg* || NAME =~ board/core/dbg_wpc_reg* || NAME =~ board/core/dbg_h[cvw]_reg* || NAME =~ board/core/fp_on_reg*)}]
set_multicycle_path 1 -setup -from $d1_dead -to $d1_core
set_multicycle_path 0 -hold  -from $d1_dead -to $d1_core
set_multicycle_path 1 -setup -from $d1_core -to $d1_dead
set_multicycle_path 0 -hold  -from $d1_core -to $d1_dead
set d1_cpu [get_cells -hierarchical -filter {NAME =~ board/core/cpu/* && REF_NAME =~ FD*}]
set d1_sam [get_cells -hierarchical -filter {NAME =~ board/core/sam/* && REF_NAME =~ FD*}]
set d1_abus [get_nets -quiet {board/core/a_bus[*] board/core/rnw_bus board/core/a_sel[*] board/core/rnw_sel}]
set_multicycle_path 2 -setup -from $d1_cpu -through $d1_abus -to $d1_sam
set_multicycle_path 1 -hold  -from $d1_cpu -through $d1_abus -to $d1_sam
