# Program the FPGA and run an app on MicroBlaze V over JTAG.
#   xsdb scripts/run_app.tcl <app> [nofpga]      (or: make run APP=<app>)
# Bitstream comes from the platform export (the same XSA the ELF was built against).
# JTAG on another machine: export HW_SERVER=<host>[:port] (that host runs `hw_server`).
# NOTE: the MicroBlaze V target-name filter below is not yet verified on hardware.

set tag "run_app"
proc info_msg {func msg} { puts "INFO \[$::tag\::$func\] $msg" }
proc die {func msg} { puts "ERROR \[$::tag\::$func\] $msg"; exit 1 }

if {[llength $argv] < 1} { die main "usage: xsdb run_app.tcl <app> \[nofpga\]" }
set app [lindex $argv 0]
set program_fpga [expr {[lindex $argv 1] ne "nofpga"}]

set root     [file normalize [file join [file dirname [info script]] ..]]
set ws       $root/workspace
set platform oscope_main_platform
set bit      $ws/$platform/export/$platform/hw/sdt/oscope_main_proj.bit
set elf      $ws/$app/build/$app.elf
foreach f [list $bit $elf] { if {![file exists $f]} { die main "missing $f (run make first)" } }

if {[info exists ::env(HW_SERVER)] && $::env(HW_SERVER) ne ""} {
    set url $::env(HW_SERVER)
    if {![string match *:* $url]} { append url ":3121" }
    info_msg connect "Connecting to hw_server tcp:$url"
    connect -url tcp:$url
} else {
    info_msg connect "Connecting to local hw_server"
    connect
}
after 1000
set tlist [targets]
if {[string trim $tlist] eq ""} {
    die connect "no JTAG targets: board powered? FT2232H USB enumerated (lsusb 0403:6010)? mini-B fully seated (see agents/pcb/errata.md)?"
}
info_msg connect "JTAG targets:\n$tlist"

if {$program_fpga} {
    targets -set -nocase -filter {name =~ "xc7a50t*"}
    info_msg program_fpga "Programming $bit"
    fpga -file $bit
    after 1000
}

# MicroBlaze V appears as "RISC-V" -> "Hart #0" (verified on HW 2026-11-27), but only a
# moment after the bitstream loads, so retry for up to ~5 s.
set found 0
for {set i 0} {$i < 10 && !$found} {incr i} {
    if {[catch {targets -set -nocase -filter {name =~ "Hart #0*" || name =~ "*MicroBlaze*#0*"}} err]} {
        after 500
    } else { set found 1 }
}
if {!$found} { die select_cpu "no MicroBlaze V target found: $err\n[targets]" }
foreach t [targets -target-properties] {
    if {[dict get $t is_current]} { info_msg select_cpu "Selected target [dict get $t name] (id [dict get $t target_id])" }
}
rst -processor
info_msg download "Downloading $elf"
dow $elf
con
info_msg main "$app running; output on the UART (115200 8N1)"
exit 0
