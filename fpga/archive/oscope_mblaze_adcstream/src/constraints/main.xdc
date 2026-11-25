set_property PACKAGE_PIN N14 [get_ports clk100]
set_property PACKAGE_PIN R3 [get_ports rst]

# ----------------------------------------------------------------------------
#Seven segment display
# ----------------------------------------------------------------------------
set_property PACKAGE_PIN P6 [get_ports {an[1]}]
set_property PACKAGE_PIN P5 [get_ports {an[2]}]
set_property PACKAGE_PIN M5 [get_ports {an[3]}]
set_property PACKAGE_PIN P4 [get_ports {an[0]}]
set_property PACKAGE_PIN R6 [get_ports {seg[6]}]
set_property PACKAGE_PIN R5 [get_ports {seg[5]}]
set_property PACKAGE_PIN N6 [get_ports {seg[4]}]
set_property PACKAGE_PIN P8 [get_ports {seg[3]}]
set_property PACKAGE_PIN R8 [get_ports {seg[2]}]
set_property PACKAGE_PIN T7 [get_ports {seg[1]}]
set_property PACKAGE_PIN T8 [get_ports {seg[0]}]

# ----------------------------------------------------------------------------
# UART and STM32 Communication
# ----------------------------------------------------------------------------
#SCH RX is R1. input to FT2232 from FPGA
#SCH TX is R2. output from FT2232 to FPGA
#set_property PACKAGE_PIN R1 [get_ports ft_rx_in_fpga_tx_out]
#set_property PACKAGE_PIN R2 [get_ports ft_tx_out_fpga_rx_in]

set_property PACKAGE_PIN R1 [get_ports uart_txd]
set_property PACKAGE_PIN R2 [get_ports uart_rxd]

#############################################################################
# Bank 15 is taken care of by MIG ###########################################
#############################################################################
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 14]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 0]]

set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 34]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 35]]