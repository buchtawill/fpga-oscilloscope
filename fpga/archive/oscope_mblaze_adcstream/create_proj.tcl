# create_proj.tcl: recreate the Vivado project from sources in ./src
#   vivado -mode batch -source create_proj.tcl
#
# Layout:
#   src/hdl/          Verilog/VHDL (recursive), incl. module-ref sources for the BD
#   src/constraints/  *.xdc
#   src/sim/          testbenches (sim_1)
#   src/ip/           standalone IP (*.xci)
#   src/bd/<name>/    block design (<name>.bd + ip/*.xci + MIG *.prj + ui/)
#                     or src/bd/<name>.tcl from write_bd_tcl (preferred if present)
set origin_dir [file normalize [file dirname [info script]]]
source $origin_dir/project.tcl
set proj_dir $origin_dir/${proj_name}_proj

proc rglob {dir pats} {
    set out {}
    foreach p $pats { foreach f [glob -nocomplain -types f -directory $dir $p] { lappend out $f } }
    foreach sub [glob -nocomplain -types d -directory $dir *] { set out [concat $out [rglob $sub $pats]] }
    return $out
}

create_project $proj_name $proj_dir -part $part -force
set_property target_language Verilog [current_project]
set_property ip_repo_paths [file normalize $origin_dir/../ip_repo] [current_project]
update_ip_catalog -rebuild

# HDL first: block-design module references need these to resolve
set hdl [rglob $origin_dir/src/hdl {*.v *.sv *.vhd}]
if {[llength $hdl]} { add_files -norecurse -fileset sources_1 $hdl }

set xdc [rglob $origin_dir/src/constraints {*.xdc}]
if {[llength $xdc]} { add_files -norecurse -fileset constrs_1 $xdc }

set sim [rglob $origin_dir/src/sim {*.v *.sv *.vhd}]
if {[llength $sim]} { add_files -norecurse -fileset sim_1 $sim }

set xci [rglob $origin_dir/src/ip {*.xci}]
if {[llength $xci]} {
    import_files -fileset sources_1 $xci
    set old [get_ips -quiet -filter {UPGRADE_VERSIONS != ""}]
    if {[llength $old]} { upgrade_ip $old }
    generate_target all [get_ips]
}

# Block designs
foreach bd_tcl [glob -nocomplain $origin_dir/src/bd/*.tcl] {
    source $bd_tcl
    set bd_file [get_files [current_bd_design].bd]
    save_bd_design
    add_files -norecurse [make_wrapper -files $bd_file -top]
}
foreach bd_dir [glob -nocomplain -types d $origin_dir/src/bd/*] {
    set name [file tail $bd_dir]
    if {[llength [get_files -quiet $name.bd]]} { continue }
    # Copy so Vivado's generated output never lands in the repo
    file mkdir $proj_dir/bd_src
    file copy -force $bd_dir $proj_dir/bd_src/$name
    add_files -norecurse $proj_dir/bd_src/$name/$name.bd
    open_bd_design [get_files $name.bd]
    # Upgrade IP if opened in a newer Vivado (e.g. 2023.1 -> 2024.1)
    report_ip_status -file $proj_dir/ip_status_$name.rpt
    set old [get_ips -quiet -filter {UPGRADE_VERSIONS != ""}]
    if {[llength $old]} { upgrade_ip $old -log $proj_dir/ip_upgrade_$name.log }
    validate_bd_design
    save_bd_design
    close_bd_design [current_bd_design]
    add_files -norecurse [make_wrapper -files [get_files $name.bd] -top]
}

set_property top $top [get_filesets sources_1]
if {$sim_top ne ""} { set_property top $sim_top [get_filesets sim_1] }
update_compile_order -fileset sources_1
puts "Project created: $proj_dir/$proj_name.xpr"
close_project
