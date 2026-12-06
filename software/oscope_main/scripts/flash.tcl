# QSPI boot flash helper (Vivado batch Tcl). Not run directly: make boot-image / flash / flash-app.
#   vivado -mode batch -source scripts/flash.tcl -tclargs mcs <out.mcs> <addr> <file> [<addr> <file>]...
#       write_cfgmem: 16 MB x4 MCS holding the given files at the given flash addresses.
#       e.g. mcs boot.mcs 0x0 boot.bit 0x400000 slot0.bin 0x500000 slot1.bin   (.bit files -> -loadbit)
#   vivado -mode batch -source scripts/flash.tcl -tclargs program <file.mcs> [noboot]
#       S25FL128L: erase + program + verify the ranges in the MCS (via the JTAG-to-SPI bridge Vivado
#       loads automatically), then boot_hw_device (reconfigure from flash) unless `noboot`.
# HW_SERVER=<host>[:port] selects a remote hw_server (same variable as `make run`).
# Indirect programming uses Vivado's own bridge bitstream, so it works whatever design is loaded.

set ::fl_part s25fl128l-spi-x1_x2_x4
# FLASH_IFACE=SPIx1 only to test the offline flow with a bitstream built without SPI_BUSWIDTH 4 (never boots from flash)
set ::fl_iface [expr {[info exists ::env(FLASH_IFACE)] && $::env(FLASH_IFACE) ne "" ? $::env(FLASH_IFACE) : "SPIx4"}]

proc fl_info {func msg} { puts "INFO \[flash::$func\] $msg" }
proc fl_die {func msg} { puts "ERROR \[flash::$func\] $msg"; exit 1 }

proc fl_mcs {out files} {
    set load {}
    foreach {addr f} $files {
        if {![file exists $f]} { fl_die mcs "$f does not exist" }
        lappend load $addr $f
    }
    set loaddata {}
    set loadbit {}
    foreach {a f} $load {
        if {[string match *.bit $f]} { lappend loadbit "up $a $f" } else { lappend loaddata "up $a $f" }
    }
    set cmd [list write_cfgmem -force -format mcs -size 16 -interface $::fl_iface -file $out]
    if {$loadbit ne ""}  { lappend cmd -loadbit  [join $loadbit " "] }
    if {$loaddata ne ""} { lappend cmd -loaddata [join $loaddata " "] }
    fl_info mcs [join $cmd " "]
    eval $cmd
    fl_info mcs "wrote $out ([file size $out] bytes)"
}

proc fl_program {mcs boot} {
    if {![file exists $mcs]} { fl_die program "$mcs does not exist" }
    open_hw_manager
    if {[info exists ::env(HW_SERVER)] && $::env(HW_SERVER) ne ""} {
        set url $::env(HW_SERVER)
        if {![string match *:* $url]} { append url ":3121" }
        fl_info program "connecting to hw_server $url"
        connect_hw_server -url $url
    } else {
        connect_hw_server
    }
    open_hw_target
    set dev [lindex [get_hw_devices xc7a50t*] 0]
    if {$dev eq ""} { fl_die program "no xc7a50t on the JTAG chain: [get_hw_devices]" }
    current_hw_device $dev
    fl_info program "device $dev, flash part $::fl_part"
    create_hw_cfgmem -hw_device $dev [lindex [get_cfgmem_parts $::fl_part] 0]
    set cm [get_property PROGRAM.HW_CFGMEM $dev]
    set_property PROGRAM.ADDRESS_RANGE  {use_file} $cm
    set_property PROGRAM.FILES          [list $mcs] $cm
    set_property PROGRAM.PRM_FILE       {} $cm
    set_property PROGRAM.UNUSED_PIN_TERMINATION {pull-none} $cm
    set_property PROGRAM.BLANK_CHECK    0 $cm
    set_property PROGRAM.ERASE          1 $cm
    set_property PROGRAM.CFG_PROGRAM    1 $cm
    set_property PROGRAM.VERIFY         1 $cm
    set_property PROGRAM.CHECKSUM       0 $cm
    create_hw_bitstream -hw_device $dev [get_property PROGRAM.HW_CFGMEM_BITFILE $dev]
    program_hw_devices $dev          ;# loads the SPI bridge bitstream
    refresh_hw_device $dev
    fl_info program "erase + program + verify $mcs (takes a few minutes for the full image)"
    program_hw_cfgmem -hw_cfgmem $cm
    fl_info program "flash programmed and verified"
    if {$boot} {
        fl_info program "boot_hw_device: reconfiguring from flash"
        boot_hw_device $dev
        fl_info program "done: the design now runs from flash (watch the UART)"
    }
    close_hw_target
    disconnect_hw_server
    close_hw_manager
}

set cmd [lindex $argv 0]
switch -- $cmd {
    mcs     { fl_mcs [lindex $argv 1] [lrange $argv 2 end] }
    program { fl_program [lindex $argv 1] [expr {[lindex $argv 2] ne "noboot"}] }
    default { fl_die main "usage: -tclargs mcs <out.mcs> <addr file>... | program <file.mcs> \[noboot\]" }
}
