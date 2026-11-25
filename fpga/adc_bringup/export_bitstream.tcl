# export_bitstream.tcl: synth + impl + bitstream (+ XSA if there is a block design)
#   vivado -mode batch -source export_bitstream.tcl
set origin_dir [file normalize [file dirname [info script]]]
source $origin_dir/project.tcl
set proj_dir $origin_dir/${proj_name}_proj
open_project $proj_dir/$proj_name.xpr
set max_jobs 8

reset_run synth_1
launch_runs synth_1 -jobs $max_jobs
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { error "SYNTHESIS FAILED" }

launch_runs impl_1 -to_step write_bitstream -jobs $max_jobs
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} { error "IMPLEMENTATION FAILED" }

open_run impl_1
report_timing_summary -max_paths 1 -file $proj_dir/timing_summary.rpt
report_utilization -file $proj_dir/utilization.rpt
puts "WNS = [get_property STATS.WNS [get_runs impl_1]]"
write_bitstream -force $proj_dir/$proj_name.bit

if {[llength [get_files -quiet *.bd]]} {
    write_hw_platform -fixed -include_bit -force -file $proj_dir/$proj_name.xsa
    puts "Exported XSA: $proj_dir/$proj_name.xsa"
}
close_project
exit 0
