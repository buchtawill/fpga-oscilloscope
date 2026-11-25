# build_synth_impl.tcl: synth + route with reports, no bitstream (fast timing check).
#   vivado -mode batch -source build_synth_impl.tcl
set project_name oscope_main_proj
set project_dir  ./$project_name
set max_jobs 8
open_project $project_dir/$project_name.xpr

reset_run synth_1
launch_runs synth_1 -jobs $max_jobs
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { error "SYNTHESIS FAILED" }
puts "==== SYNTHESIS COMPLETE ===="

reset_run impl_1
launch_runs impl_1 -to_step route_design -jobs $max_jobs
wait_on_run impl_1
open_run impl_1
puts "==== POST-ROUTE UTILIZATION ===="
report_utilization
puts "==== POST-ROUTE TIMING SUMMARY ===="
report_timing_summary -max_paths 1 -report_unconstrained
report_cdc -file $project_dir/cdc.rpt
puts "WNS = [get_property STATS.WNS [get_runs impl_1]]"
puts "==== BUILD DONE ===="
