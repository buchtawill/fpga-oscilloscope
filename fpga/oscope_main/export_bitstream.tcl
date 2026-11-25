# export_bitstream.tcl: synth + impl + bitstream + XSA (for Vitis).
#   vivado -mode batch -source export_bitstream.tcl
set project_name oscope_main_proj
set project_dir  ./$project_name
set max_jobs 8
open_project $project_dir/$project_name.xpr

reset_run synth_1
launch_runs synth_1 -jobs $max_jobs
if {[catch {wait_on_run synth_1} r] || [get_property PROGRESS [get_runs synth_1]] != "100%"} {
    puts "Synthesis failed: $r"; exit 1
}
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs $max_jobs
if {[catch {wait_on_run impl_1} r] || [get_property PROGRESS [get_runs impl_1]] != "100%"} {
    puts "Implementation failed: $r"; exit 1
}

open_run impl_1
puts "WNS = [get_property STATS.WNS [get_runs impl_1]]"
write_bitstream -force $project_dir/$project_name.bit
if {[catch {write_hw_platform -fixed -include_bit -force -file $project_dir/$project_name.xsa} r]} {
    puts "Error writing XSA: $r"; exit 1
}
puts "Exported $project_dir/$project_name.bit and .xsa"
close_project
exit 0
