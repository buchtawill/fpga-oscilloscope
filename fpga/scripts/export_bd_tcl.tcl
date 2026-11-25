# Export every block design in a project to src/bd/<name>.tcl (portable, diff-able).
# After exporting, you may delete src/bd/<name>/ -- create_proj.tcl prefers the .tcl.
set d [lindex $argv 0]
source $d/project.tcl
open_project $d/${proj_name}_proj/$proj_name.xpr
foreach bd [get_files -quiet *.bd] {
    open_bd_design $bd
    write_bd_tcl -force -no_ip_version $d/src/bd/[file rootname [file tail $bd]].tcl
    close_bd_design [current_bd_design]
}
close_project
