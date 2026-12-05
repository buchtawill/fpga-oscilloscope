# Program the FPGA and run an app on MicroBlaze V over JTAG.
#   xsdb scripts/run_app.tcl <app> [nofpga] [mode=<self_test|real>]   (or: make run APP=<app> [MODE=..])
# mode= (oscope_main_app*): after `dow`, before `con`, the magic word for the run mode is written to
# the ELF's g_run_mode (runmode.h; address from the toolchain nm), then read back and checked.
# Bitstream comes from the platform export (the same XSA the ELF was built against).
# JTAG on another machine: export HW_SERVER=<host>[:port] (that host runs `hw_server`).
#
# Also usable as a library (scripts/load_image.tcl): set ::run_app_as_library 1 before
# `source`, then call run_app_start <app> <program_fpga> [<pre_con script>]. It returns with the
# hart selected and running; <pre_con> is evaluated at global level after `dow`, while the hart is
# still halted (e.g. to clear a DDR handshake word).

# Workspace root, fixed at source time (info script = this file).
set ::run_app_root [file normalize [file join [file dirname [info script]] ..]]

proc ra_info {func msg} { puts "INFO \[run_app::$func\] $msg" }
proc ra_die {func msg} { puts "ERROR \[run_app::$func\] $msg"; exit 1 }

proc run_app_connect {} {
    if {[info exists ::env(HW_SERVER)] && $::env(HW_SERVER) ne ""} {
        set url $::env(HW_SERVER)
        if {![string match *:* $url]} { append url ":3121" }
        ra_info connect "Connecting to hw_server tcp:$url"
        connect -url tcp:$url
    } else {
        ra_info connect "Connecting to local hw_server"
        connect
    }
    after 1000
    set tlist [targets]
    if {[string trim $tlist] eq ""} {
        ra_die connect "no JTAG targets: board powered? FT2232H USB enumerated (lsusb 0403:6010)? mini-B fully seated (see agents/pcb/errata.md)?"
    }
    ra_info connect "JTAG targets:\n$tlist"
}

# Select the MicroBlaze V hart. It appears as "RISC-V" -> "Hart #0" (verified on HW 2026-11-27),
# but only a moment after the bitstream loads, so retry for up to ~5 s. Returns the target id.
proc run_app_select_hart {} {
    set found 0
    set err ""
    for {set i 0} {$i < 10 && !$found} {incr i} {
        if {[catch {targets -set -nocase -filter {name =~ "Hart #0*" || name =~ "*MicroBlaze*#0*"}} err]} {
            after 500
        } else { set found 1 }
    }
    if {!$found} { ra_die select_cpu "no MicroBlaze V target found: $err\n[targets]" }
    foreach t [targets -target-properties] {
        if {[dict get $t is_current]} {
            ra_info select_cpu "Selected target [dict get $t name] (id [dict get $t target_id])"
            return [dict get $t target_id]
        }
    }
    return ""
}

# Address of a global in an ELF, from the RISC-V toolchain nm (on PATH after xilinx_env.sh vitis;
# xsdb cannot reliably evaluate symbols). Override the tool with env NM.
proc run_app_symbol_addr {elf sym} {
    set nm riscv64-unknown-elf-nm
    if {[info exists ::env(NM)] && $::env(NM) ne ""} { set nm $::env(NM) }
    if {[catch {exec $nm $elf} out]} { ra_die symbol "$nm $elf failed: $out" }
    foreach line [split $out "\n"] {
        set f [split [string trim $line]]
        if {[llength $f] == 3 && [lindex $f 2] eq $sym} { return 0x[string trimleft [lindex $f 0] 0] }
    }
    ra_die symbol "$sym not found in $elf"
}

# Write the run-mode word (runmode.h: RUN_MODE_MAGIC | n) into g_run_mode; the hart is halted.
proc run_app_set_mode {elf mode} {
    switch -- $mode {
        self_test { set word 0x4D4F4400 }
        real      { set word 0x4D4F4401 }
        default   { ra_die set_mode "unknown mode '$mode' (self_test|real)" }
    }
    set addr [run_app_symbol_addr $elf g_run_mode]
    ra_info set_mode "mode $mode: g_run_mode @ $addr <- $word"
    mwr $addr $word
    # mrd prints "<addr>:   <hex value>"; take the last field
    set back [lindex [string trim [mrd $addr]] end]
    if {![string match -nocase 0x* $back]} { set back 0x$back }
    if {$back != $word} { ra_die set_mode "readback $back != $word" }
}

proc run_app_start {app program_fpga {pre_con ""}} {
    set ws       $::run_app_root/workspace
    set platform oscope_main_platform
    set bit      $ws/$platform/export/$platform/hw/sdt/oscope_main_proj.bit
    set elf      $ws/$app/build/$app.elf
    foreach f [list $bit $elf] { if {![file exists $f]} { ra_die main "missing $f (run make first)" } }

    run_app_connect
    if {$program_fpga} {
        targets -set -nocase -filter {name =~ "xc7a50t*"}
        ra_info program_fpga "Programming $bit"
        fpga -file $bit
        after 1000
    }
    set hart [run_app_select_hart]
    rst -processor
    ra_info download "Downloading $elf"
    dow $elf
    if {$pre_con ne ""} { uplevel #0 $pre_con }
    con
    ra_info main "$app running; output on the UART (115200 8N1)"
    return $hart
}

if {![info exists ::run_app_as_library]} {
    if {[llength $argv] < 1} { ra_die main "usage: xsdb run_app.tcl <app> \[nofpga\]" }
    set ra_fpga 1
    set ra_pre ""
    foreach a [lrange $argv 1 end] {
        if {$a eq "nofpga"} {
            set ra_fpga 0
        } elseif {[string match mode=* $a]} {
            set ra_elf $::run_app_root/workspace/[lindex $argv 0]/build/[lindex $argv 0].elf
            set ra_pre [list run_app_set_mode $ra_elf [string range $a 5 end]]
        } else {
            ra_die main "unknown argument '$a'"
        }
    }
    run_app_start [lindex $argv 0] $ra_fpga $ra_pre
    exit 0
}
