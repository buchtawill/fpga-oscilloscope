# ----------------------------------------------------------------------------
# Clock Source
# ----------------------------------------------------------------------------
set_property PACKAGE_PIN N14 [get_ports clk100]

# ----------------------------------------------------------------------------
# VGA
# ----------------------------------------------------------------------------
set_property PACKAGE_PIN P14 [get_ports hsync]
set_property PACKAGE_PIN N9 [get_ports vgaClkOut]
set_property PACKAGE_PIN P15 [get_ports vsync]

set_property PACKAGE_PIN T14 [get_ports {red[7]}]
set_property PACKAGE_PIN T15 [get_ports {red[6]}]
set_property PACKAGE_PIN R15 [get_ports {red[5]}]
set_property PACKAGE_PIN R16 [get_ports {red[4]}]
set_property PACKAGE_PIN L13 [get_ports {red[3]}]
set_property PACKAGE_PIN L14 [get_ports {red[2]}]
set_property PACKAGE_PIN K12 [get_ports {red[1]}]
set_property PACKAGE_PIN K13 [get_ports {red[0]}]
set_property PACKAGE_PIN T12 [get_ports {green[7]}]
set_property PACKAGE_PIN R12 [get_ports {green[6]}]
set_property PACKAGE_PIN M12 [get_ports {green[5]}]
set_property PACKAGE_PIN N12 [get_ports {green[4]}]
set_property PACKAGE_PIN N13 [get_ports {green[3]}]
set_property PACKAGE_PIN T13 [get_ports {green[2]}]
set_property PACKAGE_PIN R13 [get_ports {green[1]}]
set_property PACKAGE_PIN P13 [get_ports {green[0]}]
set_property PACKAGE_PIN T9 [get_ports {blue[7]}]
set_property PACKAGE_PIN P9 [get_ports {blue[6]}]
set_property PACKAGE_PIN T10 [get_ports {blue[5]}]
set_property PACKAGE_PIN R10 [get_ports {blue[4]}]
set_property PACKAGE_PIN R11 [get_ports {blue[3]}]
set_property PACKAGE_PIN P10 [get_ports {blue[2]}]
set_property PACKAGE_PIN P11 [get_ports {blue[1]}]
set_property PACKAGE_PIN N11 [get_ports {blue[0]}]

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
# Buttons
# ----------------------------------------------------------------------------
set_property PACKAGE_PIN D5 [get_ports {btn[1]}]
set_property PACKAGE_PIN D6 [get_ports {btn[0]}]

# ----------------------------------------------------------------------------
# UART and STM32 Communication
# ----------------------------------------------------------------------------
#SCH RX is R1. input to FT2232 from FPGA
#SCH TX is R2. output from FT2232 to FPGA
set_property PACKAGE_PIN R1 [get_ports ft_rx_in_fpga_tx_out]
set_property PACKAGE_PIN R2 [get_ports ft_tx_out_fpga_rx_in]


set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 14]]
set_property IOSTANDARD LVCMOS1 [get_ports -of_objects [get_iobanks 15]];
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 0]];

set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 34]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 35]];




