# export_bd.tcl: export block design design_1 to src/bd/system_bd.tcl (write_bd_tcl).
#   vivado -mode batch -source export_bd.tcl
# Refuses to export unless impl_1 has completed write_bitstream on the current BD,
# so the checked-in BD script is always one that is known to build.
set script_dir   [file dirname [file normalize [info script]]]
set project_name oscope_main_proj
set project_dir  $script_dir/$project_name
set bd_tcl       $script_dir/src/bd/system_bd.tcl

proc fail {msg} { puts "ERROR: export_bd: $msg"; catch {close_project}; exit 1 }

if {![file exists $project_dir/$project_name.xpr]} { fail "project $project_dir/$project_name.xpr not found" }
open_project $project_dir/$project_name.xpr

set bd_file [get_files -quiet -norecurse design_1.bd]
if {$bd_file eq ""} { fail "design_1.bd not found in project" }

# --- impl_1 must have finished write_bitstream and be up to date ---
set impl [get_runs impl_1]
set status   [get_property STATUS   $impl]
set progress [get_property PROGRESS $impl]
puts "impl_1 STATUS='$status' PROGRESS=$progress NEEDS_REFRESH=[get_property NEEDS_REFRESH $impl]"
if {$progress ne "100%" || ![string match "write_bitstream Complete*" $status]} {
    fail "impl_1 has not completed write_bitstream (run build.bat bitstream / make bitstream first)"
}
if {[get_property NEEDS_REFRESH $impl]} { fail "impl_1 is out of date with the sources; rebuild the bitstream" }

set bit_file [get_property DIRECTORY $impl]/[get_property TOP [current_fileset]].bit
if {![file exists $bit_file]} { fail "bitstream $bit_file not found" }
if {[file mtime $bit_file] <= [file mtime $bd_file]} {
    fail "bitstream $bit_file is older than $bd_file; rebuild the bitstream"
}

# --- export (same options as the existing file: default write_bd_tcl, no layout) ---
open_bd_design $bd_file
if {[catch {write_bd_tcl -force $bd_tcl} r]} { fail "write_bd_tcl failed: $r" }
puts "Exported [file tail $bd_file] -> $bd_tcl"
close_project
exit 0
