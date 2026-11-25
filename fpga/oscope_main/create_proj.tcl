# create_proj.tcl: recreate oscope_main_proj from sources.
#   vivado -mode batch -source create_proj.tcl
# Run from this directory.
set origin_dir [file normalize [file dirname [info script]]]
set proj_name  oscope_main_proj
set part       xc7a50tftg256-1
set shared     [file normalize $origin_dir/../shared_ip]

create_project $proj_name $origin_dir/$proj_name -part $part -force
set_property target_language Verilog [current_project]

# Shared RTL first: block-design module references need these to resolve
set rtl {}
foreach ip {common adc_capture afe_ctl seven_seg} {
    set rtl [concat $rtl [glob -nocomplain $shared/$ip/rtl/*.v $shared/$ip/rtl/*.sv]]
}
add_files -norecurse -fileset sources_1 $rtl
update_compile_order -fileset sources_1

add_files -norecurse -fileset constrs_1 [glob $origin_dir/src/constraints/*.xdc]

# Block design (exported from Vivado with write_bd_tcl). MIG config lives next to it.
set bd_script $origin_dir/src/bd/system.tcl
if {![file exists $bd_script]} {
    puts "WARNING: $bd_script not found; project created without a block design."
    puts "         Build the BD in the GUI, then: write_bd_tcl -force $bd_script"
} else {
    source $bd_script
    set bd [get_files [current_bd_design].bd]
    validate_bd_design
    save_bd_design
    close_bd_design [current_bd_design]
    make_wrapper -files $bd -top -import
    set_property top [file rootname [file tail $bd]]_wrapper [get_filesets sources_1]
}
update_compile_order -fileset sources_1
puts "Created $origin_dir/$proj_name/$proj_name.xpr"
close_project
