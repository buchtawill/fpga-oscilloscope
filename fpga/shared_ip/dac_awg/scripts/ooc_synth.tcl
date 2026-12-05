# ooc_synth.tcl: out-of-context synthesis + implementation of dac_awg_wrapper.
# Run from build/ooc (make synth). Clock: aclk 87.504375 MHz (MIG ui_clk). Reports go
# to the current directory.
set ip_dir [file normalize [file join [file dirname [info script]] ..]]
set part   xc7a50tftg256-1
set top    dac_awg_wrapper

set_part $part
read_verilog -sv [list \
    $ip_dir/rdl/out/dac_awg_regs_pkg.sv \
    $ip_dir/rdl/out/dac_awg_regs.sv \
    $ip_dir/../common/rtl/spi_master.sv \
    $ip_dir/rtl/ltc2630_ctrl.sv \
    $ip_dir/rtl/dac_awg.sv ]
read_verilog $ip_dir/rtl/dac_awg_wrapper.v

set xdc [file join [pwd] ooc_clocks.xdc]
set fh [open $xdc w]
puts $fh "create_clock -name aclk -period 11.428 \[get_ports aclk\]"
close $fh
read_xdc -mode out_of_context $xdc

synth_design -top $top -part $part -mode out_of_context -flatten_hierarchy rebuilt
write_checkpoint -force post_synth.dcp
report_utilization -file synth_util.rpt
report_timing_summary -file synth_timing.rpt

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force post_route.dcp

report_utilization           -file impl_util.rpt
report_utilization -hierarchical -file impl_util_hier.rpt
report_timing_summary -max_paths 20 -report_unconstrained -file impl_timing.rpt
report_methodology           -file impl_methodology.rpt
report_drc                   -file impl_drc.rpt

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -hold]]
puts "OOC_SUMMARY WNS=$wns WHS=$whs"
