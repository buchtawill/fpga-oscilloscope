# export_bd.tcl: write the project's block design to src/bd/system.tcl
set project_name oscope_main_proj
open_project ./$project_name/$project_name.xpr
open_bd_design [lindex [get_files *.bd] 0]
write_bd_tcl -force [file normalize ./src/bd/system.tcl]
close_project
