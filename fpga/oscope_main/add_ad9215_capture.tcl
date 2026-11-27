# One-shot BD edit: integrate ad9215_capture + AXI DMA (S2MM) into design_1.
# Run from fpga/oscope_main:  vivado -mode batch -source add_ad9215_capture.tcl
# Afterwards build the bitstream and `make bdtcl` so src/bd/system_bd.tcl carries the change.

open_project oscope_main_proj/oscope_main_proj.xpr

# ---- sources: wrapper RTL + PeakRDL regblock (rdl/out is a build product: make regs) ----
set ip [file normalize ../shared_ip/ad9215_capture]
foreach f [list $ip/rdl/out/ad9215_capture_regs_pkg.sv $ip/rdl/out/ad9215_capture_regs.sv] {
  if {![file exists $f]} { error "$f missing: run `make -C ../shared_ip/ad9215_capture regs`" }
}
set srcs [concat [list $ip/rdl/out/ad9215_capture_regs_pkg.sv $ip/rdl/out/ad9215_capture_regs.sv] \
                 [glob $ip/rtl/*.sv $ip/rtl/*.v]]
set have [get_files -quiet -of_objects [get_filesets sources_1]]
foreach f $srcs { if {[lsearch -exact $have [file normalize $f]] < 0} { add_files -norecurse -fileset sources_1 $f } }
update_compile_order -fileset sources_1

open_bd_design [get_files design_1.bd]

# ---- ADC sample clock: 50 MHz from MIG ui_addn_clk_1 (100 MHz) ----
# MMCM, not PLL: a PLLE2 in ZHOLD mode must be fed from a clock-capable pin (DRC REQP-1712).
set clk_wiz_adc [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_adc]
set_property -dict [list \
  CONFIG.PRIMITIVE {MMCM} \
  CONFIG.PRIM_IN_FREQ {100.000} \
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {50.000} \
  CONFIG.CLK_OUT1_PORT {clk_out50} \
  CONFIG.ENABLE_CLOCK_MONITOR {false} \
] $clk_wiz_adc
connect_bd_net [get_bd_pins mig_7series_0/ui_addn_clk_1] [get_bd_pins clk_wiz_adc/clk_in1]
connect_bd_net [get_bd_pins mig_7series_0/ui_clk_sync_rst] [get_bd_pins clk_wiz_adc/reset]

# ---- capture core (module reference) ----
set cap [create_bd_cell -type module -reference ad9215_capture_wrapper ad9215_capture_0]

# ---- AXI DMA: S2MM only, simple mode, 16-bit stream, 23-bit length (8 MB) ----
set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_adc]
set_property -dict [list \
  CONFIG.c_include_sg {0} \
  CONFIG.c_include_mm2s {0} \
  CONFIG.c_include_s2mm {1} \
  CONFIG.c_s2mm_burst_size {16} \
  CONFIG.c_s_axis_s2mm_tdata_width {16} \
  CONFIG.c_sg_length_width {23} \
] $dma

# ---- interconnect ports ----
set_property CONFIG.NUM_SI {4} [get_bd_cells axi_smc_mem]
set_property CONFIG.NUM_MI {6} [get_bd_cells axi_periph]
connect_bd_intf_net [get_bd_intf_pins axi_dma_adc/M_AXI_S2MM] [get_bd_intf_pins axi_smc_mem/S03_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_periph/M04_AXI]     [get_bd_intf_pins axi_dma_adc/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins axi_periph/M05_AXI]     [get_bd_intf_pins ad9215_capture_0/s_axil]
connect_bd_intf_net [get_bd_intf_pins ad9215_capture_0/m_axis] [get_bd_intf_pins axi_dma_adc/S_AXIS_S2MM]

# ---- clocks / resets: everything AXI on ui_clk ----
set ui_clk [get_bd_nets -of_objects [get_bd_pins mig_7series_0/ui_clk]]
set rstn   [get_bd_nets -of_objects [get_bd_pins rst_mig_7series_0_87M/peripheral_aresetn]]
foreach p {axi_periph/M04_ACLK axi_periph/M05_ACLK axi_dma_adc/s_axi_lite_aclk axi_dma_adc/m_axi_s2mm_aclk ad9215_capture_0/aclk} {
  connect_bd_net -net $ui_clk [get_bd_pins $p]
}
foreach p {axi_periph/M04_ARESETN axi_periph/M05_ARESETN axi_dma_adc/axi_resetn ad9215_capture_0/aresetn} {
  connect_bd_net -net $rstn [get_bd_pins $p]
}
connect_bd_net [get_bd_pins clk_wiz_adc/clk_out50] [get_bd_pins ad9215_capture_0/adc_clk]

# ---- interrupts: one external line on MicroBlaze V, so concat -> axi_intc ----
delete_bd_objs [get_bd_nets axi_vdma_0_mm2s_introut]
set cc [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 irq_concat]
set_property CONFIG.NUM_PORTS {4} $cc
connect_bd_net [get_bd_pins axi_vdma_0/mm2s_introut]   [get_bd_pins irq_concat/In0]
connect_bd_net [get_bd_pins axi_dma_adc/s2mm_introut]  [get_bd_pins irq_concat/In1]
connect_bd_net [get_bd_pins ad9215_capture_0/irq]      [get_bd_pins irq_concat/In2]
connect_bd_net [get_bd_pins axi_uartlite_0/interrupt]  [get_bd_pins irq_concat/In3]
connect_bd_net [get_bd_pins irq_concat/dout]           [get_bd_pins axi_intc_0/intr]

# ---- no external trigger input on rev A: tie low ----
set c0 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 trig_in_zero]
set_property -dict [list CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {1}] $c0
connect_bd_net [get_bd_pins trig_in_zero/dout] [get_bd_pins ad9215_capture_0/trig_in]

# ---- top-level ports (names match src/constraints/oscope_main.xdc) ----
connect_bd_net [create_bd_port -dir I -from 9 -to 0 adc_data] [get_bd_pins ad9215_capture_0/adc_d]
connect_bd_net [create_bd_port -dir I adc_or]                 [get_bd_pins ad9215_capture_0/adc_or]
connect_bd_net [create_bd_port -dir O adc_clk_out]            [get_bd_pins ad9215_capture_0/adc_clk_out]
connect_bd_net [create_bd_port -dir O adc_pdwn]               [get_bd_pins ad9215_capture_0/adc_pdwn]
connect_bd_net [create_bd_port -dir O -from 1 -to 0 gain_ctl] [get_bd_pins ad9215_capture_0/gain_ctl]
connect_bd_net [create_bd_port -dir O -from 1 -to 0 k1k0]     [get_bd_pins ad9215_capture_0/k1k0]
connect_bd_net [create_bd_port -dir O k_50ohm]                [get_bd_pins ad9215_capture_0/k_50ohm]
connect_bd_net [create_bd_port -dir O k_acCplBar]             [get_bd_pins ad9215_capture_0/k_acCplBar]

# ---- addresses ----
assign_bd_address -offset 0x41E00000 -range 0x00010000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs axi_dma_adc/S_AXI_LITE/Reg] -force
assign_bd_address -offset 0x44A10000 -range 0x00001000 -target_address_space [get_bd_addr_spaces microblaze_0/Data] [get_bd_addr_segs ad9215_capture_0/s_axil/reg0] -force
assign_bd_address -offset 0x80000000 -range 0x10000000 -target_address_space [get_bd_addr_spaces axi_dma_adc/Data_S2MM] [get_bd_addr_segs mig_7series_0/memmap/memaddr] -force

validate_bd_design
save_bd_design
puts "ADDRMAP:"
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces microblaze_0/Data]] {
  puts [format "  %-55s %s %s" $s [get_property OFFSET $s] [get_property RANGE $s]]
}
close_bd_design [current_bd_design]

# Ports changed: regenerate the top wrapper in place (same path as make_wrapper in oscope_top_project.tcl)
make_wrapper -fileset sources_1 -files [get_files design_1.bd] -top -force
update_compile_order -fileset sources_1
close_project
puts "ADD_AD9215_DONE"
