set_property PACKAGE_PIN N14 [get_ports clk100]
set_property PACKAGE_PIN R3 [get_ports rst]



# ----------------------------------------------------------------------------
# UART and STM32 Communication
# ----------------------------------------------------------------------------
#SCH RX is R1. input to FT2232 from FPGA
#SCH TX is R2. output from FT2232 to FPGA
#set_property PACKAGE_PIN R1 [get_ports ft_rx_in_fpga_tx_out]
#set_property PACKAGE_PIN R2 [get_ports ft_tx_out_fpga_rx_in]

set_property PACKAGE_PIN R1 [get_ports uart_txd]
set_property PACKAGE_PIN R2 [get_ports uart_rxd]


set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 14]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 0]]

set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 34]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 35]]