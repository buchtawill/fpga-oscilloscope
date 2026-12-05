# Run color_bars, then scan an image into the LIVE framebuffer over JTAG, one line at a time.
#   xsdb scripts/load_image.tcl <raw.bgr24> <w> <h> <x0> <y0> <auto|running|halt> <ready_timeout_s> [nofpga]
# Normally started by scripts/color_bar_image.py (make run APP=color_bar_image), which converts the
# image to raw BGR24 (w*3 bytes per row, w a multiple of 4) and computes the centred x0/y0.
#
# Flow: run_app.tcl (program FPGA, download color_bars, clear the DDR mailbox, start) -> pick a
# memory-access method -> wait for the app's READY word in DDR -> write rows -> verify last row.
#
# Memory access (see agents/sw/vitis_flow.md):
#   running: DDR written while the hart keeps running. Needs mdm_1 C_DBG_MEM_ACCESS=1 (MDM AXI
#            master into DDR only). Tried on the hart target, then on the "RISC-V" debug-module
#            target; each is checked by a write + read-back of a scratch word. NOT yet verified on HW.
#   halt:    stop the hart, write all rows, con. The VDMA keeps scanning DDR, so the image still
#            appears line by line.
#   auto:    running if a probe passes, else halt.
# HW_SERVER=<host>[:port] for a remote hw_server (handled by run_app.tcl).

fconfigure stdout -buffering line
set ::run_app_as_library 1
source [file join [file dirname [info script]] run_app.tcl]

proc li_info {func msg} { puts "INFO \[load_image::$func\] $msg" }
proc li_warn {func msg} { puts "WARN \[load_image::$func\] $msg" }

# DDR layout shared with apps/color_bars/src/main.c
set FB_BASE    0x81000000
set STRIDE     5760
set FB_W       1920
set FB_H       1080
set MBOX       0x80FFFF00
set SCRATCH    0x80FFFF10
set MBOX_READY 0xC01BF00D
set MBOX_FAIL  0xC01BFA11

set ::halted_by_us 0
set ::hart ""

# Exit with an error, but never leave the hart halted by this script.
proc li_die {func msg} {
    puts "ERROR \[load_image::$func\] $msg"
    if {$::halted_by_us && $::hart ne ""} {
        catch {targets $::hart; con}
    }
    exit 1
}

proc u32 {v} { return [expr {$v & 0xFFFFFFFF}] }
proc hex {v} { return [format 0x%08X [u32 $v]] }

# ---- arguments -------------------------------------------------------------------------------
if {[llength $argv] < 7} {
    li_die main "usage: xsdb load_image.tcl <raw.bgr24> <w> <h> <x0> <y0> <auto|running|halt> <ready_timeout_s> \[nofpga\]"
}
lassign $argv raw img_w img_h x0 y0 mode ready_timeout
set program_fpga [expr {[lindex $argv 7] ne "nofpga"}]
if {$mode ni {auto running halt}} { li_die main "mode must be auto, running or halt (got '$mode')" }
if {$img_w % 4 || $x0 % 4} { li_die main "w ($img_w) and x0 ($x0) must be multiples of 4 (word-aligned rows)" }
if {$x0 + $img_w > $FB_W || $y0 + $img_h > $FB_H} { li_die main "image ${img_w}x$img_h at $x0,$y0 exceeds ${FB_W}x$FB_H" }
set row_bytes [expr {$img_w * 3}]
set row_words [expr {$row_bytes / 4}]
set fh [open $raw rb]
set data [read $fh]
close $fh
if {[string length $data] != $row_bytes * $img_h} {
    li_die main "$raw is [string length $data] bytes, expected [expr {$row_bytes * $img_h}] (${img_w}x$img_h BGR24)"
}
li_info main "image ${img_w}x$img_h ($row_bytes B/row, $row_words words) at x=$x0 y=$y0, mode $mode"

proc row_addr {y} {
    return [expr {$::FB_BASE + ($::y0 + $y) * $::STRIDE + $::x0 * 3}]
}
proc row_words {y} {
    binary scan $::data "@[expr {$y * $::row_bytes}]iu$::row_words" w
    return $w
}

# ---- 1. run the plain color_bars app; clear mailbox + scratch while the hart is still halted --
set ::hart [run_app_start color_bars $program_fpga [list apply {{mbox scratch} {
    mwr -force $mbox 0
    mwr -force $scratch 0
    li_info handshake "cleared mailbox [hex $mbox] and scratch [hex $scratch] before start"
}} $MBOX $SCRATCH]]
if {$::hart eq ""} { li_die main "could not determine the hart target id" }

proc hart_state {} {
    targets $::hart
    if {[catch {state} s]} { return "unknown ($s)" }
    return [string trim $s]
}

# ---- 2. memory access method -------------------------------------------------------------------
# Write two patterns to the scratch word with the hart running and read them back.
proc probe_running {tid} {
    targets $tid
    foreach p {0x5AC3A55A 0xA53C5AA5} {
        if {[catch {mwr -force -bypass-cache-sync $::SCRATCH $p} e]} { return "mwr failed: [string trim $e]" }
        if {[catch {mrd -force -value $::SCRATCH} v]} { return "mrd failed: [string trim $v]" }
        if {[u32 [lindex $v 0]] != [u32 $p]} { return "read back [hex [lindex $v 0]], wrote [hex $p]" }
    }
    return ""
}

set ::acc ""   ;# target id used for running access ("" = halt mode)
if {$mode ne "halt"} {
    set cands [list $::hart "hart (id $::hart)"]
    foreach t [targets -target-properties] {
        if {[string match -nocase "RISC-V*" [dict get $t name]]} {
            lappend cands [dict get $t target_id] "[dict get $t name] debug module (id [dict get $t target_id])"
        }
    }
    foreach {tid label} $cands {
        set err [probe_running $tid]
        if {$err eq ""} {
            set ::acc $tid
            li_info access "running-hart DDR access WORKS via $label (scratch write/read-back ok; hart state: [hart_state])"
            break
        }
        li_info access "running-hart DDR access via $label: $err"
    }
    if {$::acc eq ""} {
        if {$mode eq "running"} { li_die access "no target gives DDR access with the hart running (mode running); try MODE=halt" }
        li_warn access "no running-hart DDR access: falling back to halt mode (stop hart, write, con)"
        set mode halt
        set st [hart_state]
        if {![string match -nocase "*running*" $st]} {
            li_warn access "hart state after the probes: $st; resuming it"
            catch {con}
        }
    } else {
        set mode running
    }
}

# Read one word from DDR with the current method.
proc ddr_read {addr} {
    if {$::acc ne ""} {
        targets $::acc
        return [u32 [lindex [mrd -force -value $addr] 0]]
    }
    targets $::hart
    stop
    set ::halted_by_us 1
    set rc [catch {mrd -force -value $addr} v]
    con
    set ::halted_by_us 0
    if {$rc} { error $v }
    return [u32 [lindex $v 0]]
}

# ---- 3. wait for the app: bars drawn + VDMA running -----------------------------------------
set poll_ms [expr {$mode eq "running" ? 100 : 500}]
set t_end [expr {[clock milliseconds] + $ready_timeout * 1000}]
set last ""
while 1 {
    if {[catch {ddr_read $MBOX} v]} {
        li_die ready "reading mailbox [hex $MBOX] failed: [string trim $v]"
    }
    if {$v == [u32 $MBOX_READY]} { li_info ready "color_bars ready (mailbox [hex $MBOX] = [hex $v]): bars drawn, VDMA running"; break }
    if {$v == [u32 $MBOX_FAIL]}  { li_die ready "color_bars reports VDMA failure (mailbox = [hex $v], 7-seg FA11): see the UART log" }
    if {$v ne $last} { li_info ready "mailbox [hex $MBOX] = [hex $v], waiting (0 = app booting)"; set last $v }
    if {[clock milliseconds] > $t_end} {
        li_die ready "timeout after ${ready_timeout} s: mailbox [hex $MBOX] = [hex $v], expected [hex $MBOX_READY]. Is color_bars running (7-seg C01B, UART log)? Was it rebuilt with the mailbox handshake (make color_bars)?"
    }
    after $poll_ms
}

# ---- 4. write the image, one row per mwr --------------------------------------------------
if {$mode eq "halt"} {
    targets $::hart
    stop
    set ::halted_by_us 1
    li_info write "hart stopped; VDMA keeps scanning, the image appears line by line"
} else {
    targets $::acc
}
set total [expr {$row_bytes * $img_h}]
li_info write "writing $img_h rows x $row_bytes B = $total B to [hex [row_addr 0]].. (stride $STRIDE)"
set t0 [clock milliseconds]
set next_pct 10
for {set y 0} {$y < $img_h} {incr y} {
    if {[catch {mwr -force -bypass-cache-sync [row_addr $y] [row_words $y]} e]} {
        li_die write "row $y at [hex [row_addr $y]]: [string trim $e]"
    }
    set pct [expr {100 * ($y + 1) / $img_h}]
    if {$pct >= $next_pct} {
        set dt [expr {max(1, [clock milliseconds] - $t0)}]
        set done [expr {($y + 1) * $row_bytes}]
        li_info write [format "%3d%%  row %d/%d  %d B  %.1f s  %.0f B/s" $pct [expr {$y + 1}] $img_h $done \
            [expr {$dt / 1000.0}] [expr {$done * 1000.0 / $dt}]]
        while {$next_pct <= $pct} { incr next_pct 10 }
    }
}
set dt [expr {max(1, [clock milliseconds] - $t0)}]

# ---- 5. verify the last row, release the hart --------------------------------------------------
set want [row_words [expr {$img_h - 1}]]
if {[catch {mrd -force -value [row_addr [expr {$img_h - 1}]] $row_words} got]} {
    li_warn verify "read-back failed: [string trim $got]"
} else {
    set bad 0
    foreach a $want b $got { if {[u32 $a] != [u32 $b]} { incr bad } }
    if {$bad} { li_warn verify "last row: $bad of $row_words words differ" } else { li_info verify "last row read back OK ($row_words words)" }
}
if {$mode eq "halt"} {
    targets $::hart
    con
    set ::halted_by_us 0
    li_info write "hart resumed"
}
li_info result [format "%d B in %.2f s = %.0f B/s (%.1f KiB/s) over JTAG, mode %s" \
    $total [expr {$dt / 1000.0}] [expr {$total * 1000.0 / $dt}] [expr {$total * 1000.0 / $dt / 1024.0}] $mode]
exit 0
