# ooc_synth.tcl: out-of-context synthesis + implementation of ad9215_capture_wrapper.
# Run from build/ooc (make synth). Clocks: aclk 87.5 MHz, adc_clk 100 MHz (worst case;
# the board runs 50 MHz). No clock groups: the XPM CDC macros carry their own
# constraints. Reports go to the current directory.
set ip_dir [file normalize [file join [file dirname [info script]] ..]]
set part   xc7a50tftg256-1
set top    ad9215_capture_wrapper

set_part $part
read_verilog -sv [list \
    $ip_dir/rdl/out/ad9215_capture_regs_pkg.sv \
    $ip_dir/rtl/ad9215_capture_pkg.sv \
    $ip_dir/rdl/out/ad9215_capture_regs.sv \
    $ip_dir/rtl/ad9215_cdc_hs.sv \
    $ip_dir/rtl/ad9215_adc_if.sv \
    $ip_dir/rtl/ad9215_lowz_det.sv \
    $ip_dir/rtl/ad9215_sine_lut.sv \
    $ip_dir/rtl/ad9215_test_src.sv \
    $ip_dir/rtl/ad9215_decim.sv \
    $ip_dir/rtl/ad9215_trigger.sv \
    $ip_dir/rtl/ad9215_acq.sv \
    $ip_dir/rtl/ad9215_readout.sv \
    $ip_dir/rtl/ad9215_ctrl.sv \
    $ip_dir/rtl/ad9215_capture.sv ]
read_verilog $ip_dir/rtl/ad9215_capture_wrapper.v
read_mem $ip_dir/rtl/ad9215_sine_lut.mem

set xdc [file join [pwd] ooc_clocks.xdc]
set fh [open $xdc w]
puts $fh "create_clock -name aclk    -period 11.428 \[get_ports aclk\]"
puts $fh "create_clock -name adc_clk -period 10.000 \[get_ports adc_clk\]"
close $fh
read_xdc -mode out_of_context $xdc

auto_detect_xpm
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
report_cdc -details          -file impl_cdc.rpt
report_bus_skew              -file impl_bus_skew.rpt
report_methodology           -file impl_methodology.rpt
report_drc                   -file impl_drc.rpt

# short summary on stdout
set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -hold]]
puts "OOC_SUMMARY WNS=$wns WHS=$whs"
