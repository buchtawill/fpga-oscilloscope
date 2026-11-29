---
title: Editing the block design from Tcl (worked example)
area: rtl
updated: 2026-11-29 19:03 UTC
sources: [fpga/oscope_main/src/bd/system_bd.tcl, fpga/shared_ip/video_util/rtl/axis_stream_mon.v]
---
# Editing the block design from Tcl (worked example)

The BD can be edited headless (Vivado batch, Linux): write a one-shot Tcl script, run it against
`oscope_main_proj`, build through bitstream, then `make bdtcl`. After the export the script is
**obsolete** (its result lives in `src/bd/system_bd.tcl`) and must not be re-run: it targets one
specific BD state and would duplicate cells. The scripts used 2026-11-27..29 were deleted after
export; this page keeps one as a reference (copied verbatim 2026-11-29 19:03 UTC). Flow and the
source-control rule: [Build flow](build_flow.md); the design it edits: [MicroBlaze system](microblaze_system.md).

Run from `fpga/oscope_main`:
```sh
../../tools/vivado_limited.sh -mode batch -nojournal -log logs/<name>.log -source <name>.tcl
```
Then check the log for `ERROR` / `CRITICAL WARNING`, especially **BD 41-759** ("input pins ...
tied-off to all 0's"), which means a connection was lost. Then `make bitstream` and `make bdtcl`.

## Patterns it shows
| Pattern | Commands |
|---|---|
| Add an RTL file to the project (idempotent), instantiate it as a module reference | `add_files`, `create_bd_cell -type module -reference` |
| Reuse existing clock/reset **nets** instead of hard-coding net names | `get_bd_nets -of_objects [get_bd_pins <driver>]`, `connect_bd_net -net` |
| Passive tap on a live AXIS connection: module ref ports with `X_INTERFACE_MODE "monitor"`, connected to the stream's **source** interface pin | `connect_bd_intf_net <mon> [get_bd_intf_pins axi_vdma_0/M_AXIS_MM2S]` |
| Grow an AXI interconnect, hook up the new master port | `CONFIG.NUM_MI`, `M0x_AXI` / `M0x_ACLK` / `M0x_ARESETN` |
| Create and configure an IP (inputs-only dual-channel GPIO) | `create_bd_cell -type ip`, `set_property -dict` |
| Fixed addresses | `assign_bd_address -offset ... -force` |
| Drive plain wires into sub-pins of an interface that is **not otherwise connected** (GPIO `gpio_io_i`) | `connect_bd_net` |
| Finish: validate, save, print what changed, regenerate the top wrapper (ports may change) | `validate_bd_design`, `save_bd_design`, `make_wrapper -force` |

Pitfalls (also in [Build flow](build_flow.md) known issues):
- **Never** tap an already-connected AXIS interface with `connect_bd_net` on its sub-pins (tvalid,
  ...): that detaches them from the interface net. The first version of this script did and saved a
  BD with an undriven `vid_out` tvalid (BD 41-759). Use the monitor-mode interface as below.
- Module-reference interface params are cached in `oscope_main_proj.gen/.../mref/<module>/`; after
  changing `X_INTERFACE_*` attributes, delete that dir with the BD closed.
- Debug signals sampled from another clock domain need false paths in `src/constraints/timing.xdc`.

## The script (`add_stream_mon.tcl`, verbatim)
```tcl
# One-shot BD edit (2026-11-29): AXIS stream monitor on VDMA M_AXIS_MM2S -> vid_out.
#   axis_stream_mon_0 (shared_ip/video_util, monitor-mode AXIS) + axi_gpio_mon0 @ 0x4001_0000,
#   axi_gpio_mon1 @ 0x4002_0000 (inputs only, dual channel, 32 bit each).
# NOTE: never tap AXIS sub-pins with connect_bd_net: that detaches tvalid/tready from the
# interface net (first attempt did; repaired). The monitor-mode intf attach below is correct.
# Run from fpga/oscope_main; then make bitstream + make bdtcl.
open_project oscope_main_proj/oscope_main_proj.xpr
set f [file normalize ../shared_ip/video_util/rtl/axis_stream_mon.v]
if {[lsearch -exact [get_files -quiet -of_objects [get_filesets sources_1]] $f] < 0} { add_files -norecurse -fileset sources_1 $f }
update_compile_order -fileset sources_1
open_bd_design [get_files design_1.bd]

set mon [create_bd_cell -type module -reference axis_stream_mon axis_stream_mon_0]
set pclk [get_bd_nets -of_objects [get_bd_pins clk_wiz_vidout/clk_out148_5]]
set prst [get_bd_nets -of_objects [get_bd_pins rst_clk_wiz_0_148M/peripheral_aresetn]]
connect_bd_net -net $pclk [get_bd_pins axis_stream_mon_0/clk]
connect_bd_net -net $prst [get_bd_pins axis_stream_mon_0/resetn]

# Monitor-mode interface: connect to the stream SOURCE pin (adds a passive branch to the net).
connect_bd_intf_net [get_bd_intf_pins axis_stream_mon_0/mon] [get_bd_intf_pins axi_vdma_0/M_AXIS_MM2S]

set_property CONFIG.NUM_MI {9} [get_bd_cells axi_periph]
set uclk [get_bd_nets -of_objects [get_bd_pins mig_7series_0/ui_clk]]
set urst [get_bd_nets -of_objects [get_bd_pins rst_mig_7series_0_87M/peripheral_aresetn]]
foreach {name mi base} {axi_gpio_mon0 M07 0x40010000 axi_gpio_mon1 M08 0x40020000} {
  set g [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 $name]
  set_property -dict [list CONFIG.C_IS_DUAL {1} CONFIG.C_ALL_INPUTS {1} CONFIG.C_GPIO_WIDTH {32} \
                           CONFIG.C_ALL_INPUTS_2 {1} CONFIG.C_GPIO2_WIDTH {32} CONFIG.C_INTERRUPT_PRESENT {0}] $g
  connect_bd_intf_net [get_bd_intf_pins axi_periph/${mi}_AXI] [get_bd_intf_pins $name/S_AXI]
  connect_bd_net -net $uclk [get_bd_pins axi_periph/${mi}_ACLK] [get_bd_pins $name/s_axi_aclk]
  connect_bd_net -net $urst [get_bd_pins axi_periph/${mi}_ARESETN] [get_bd_pins $name/s_axi_aresetn]
  assign_bd_address -offset $base -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs $name/S_AXI/Reg] -force
}
connect_bd_net [get_bd_pins axis_stream_mon_0/mon0_ch1] [get_bd_pins axi_gpio_mon0/gpio_io_i]
connect_bd_net [get_bd_pins axis_stream_mon_0/mon0_ch2] [get_bd_pins axi_gpio_mon0/gpio2_io_i]
connect_bd_net [get_bd_pins axis_stream_mon_0/mon1_ch1] [get_bd_pins axi_gpio_mon1/gpio_io_i]
connect_bd_net [get_bd_pins axis_stream_mon_0/mon1_ch2] [get_bd_pins axi_gpio_mon1/gpio2_io_i]

validate_bd_design
save_bd_design
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces microblaze_0/Data]] {
  if {[string match *gpio* $s]} { puts [format "ADDR %-45s %s" $s [get_property OFFSET $s]] }
}
close_bd_design [current_bd_design]
make_wrapper -fileset sources_1 -files [get_files design_1.bd] -top -force
close_project
puts "ADD_STREAM_MON_DONE"
```

## Appendix: moving an IP to another clock domain (from `vdma_mm2s_148.tcl`)
```tcl
set pclk [get_bd_nets -of_objects [get_bd_pins clk_wiz_vidout/clk_out148_5]]
set prst [get_bd_nets -of_objects [get_bd_pins rst_clk_wiz_0_148M/peripheral_aresetn]]
foreach p {axi_vdma_0/m_axi_mm2s_aclk axi_vdma_0/s_axi_lite_aclk axi_periph/M02_ACLK} {
  set pin [get_bd_pins $p]; disconnect_bd_net [get_bd_nets -of_objects $pin] $pin; connect_bd_net -net $pclk $pin
}
foreach p {axi_vdma_0/axi_resetn axi_periph/M02_ARESETN} {
  set pin [get_bd_pins $p]; disconnect_bd_net [get_bd_nets -of_objects $pin] $pin; connect_bd_net -net $prst $pin
}
set_property CONFIG.NUM_CLKS {2} [get_bd_cells axi_smc_mem]   ;# SmartConnect crosses for S02
connect_bd_net -net $pclk [get_bd_pins axi_smc_mem/aclk1]
validate_bd_design
puts "VDMA async=[get_property CONFIG.c_prmry_is_aclk_async [get_bd_cells axi_vdma_0]]"  ;# always check
```
Move **all** clocks (and the reset) of a multi-clock IP together: moving only `m_axi_mm2s_aclk`
made validate put the VDMA in sync mode across asynchronous clocks.
