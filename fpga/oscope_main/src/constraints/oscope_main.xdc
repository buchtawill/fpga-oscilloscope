# oscope_main.xdc: board pins (rev A). DDR3 pins come from the MIG (src/bd/mig_b.prj).

## Clock / reset (also used by MIG: sys_clk_i=N14, sys_rst=R3)
set_property PACKAGE_PIN N14 [get_ports clk100]
set_property PACKAGE_PIN R3 [get_ports rst]
set_property PACKAGE_PIN P14 [get_ports vid_out_hsync]
set_property PACKAGE_PIN N9 [get_ports vga_clk]
set_property PACKAGE_PIN P15 [get_ports vid_out_vsync]
set_property PACKAGE_PIN T14 [get_ports {vid_out_color[23]}]
set_property PACKAGE_PIN T15 [get_ports {vid_out_color[22]}]
set_property PACKAGE_PIN R15 [get_ports {vid_out_color[21]}]
set_property PACKAGE_PIN R16 [get_ports {vid_out_color[20]}]
set_property PACKAGE_PIN L13 [get_ports {vid_out_color[19]}]
set_property PACKAGE_PIN L14 [get_ports {vid_out_color[18]}]
set_property PACKAGE_PIN K12 [get_ports {vid_out_color[17]}]
set_property PACKAGE_PIN K13 [get_ports {vid_out_color[16]}]
set_property PACKAGE_PIN T12 [get_ports {vid_out_color[15]}]
set_property PACKAGE_PIN R12 [get_ports {vid_out_color[14]}]
set_property PACKAGE_PIN M12 [get_ports {vid_out_color[13]}]
set_property PACKAGE_PIN N12 [get_ports {vid_out_color[12]}]
set_property PACKAGE_PIN N13 [get_ports {vid_out_color[11]}]
set_property PACKAGE_PIN T13 [get_ports {vid_out_color[10]}]
set_property PACKAGE_PIN R13 [get_ports {vid_out_color[9]}]
set_property PACKAGE_PIN P13 [get_ports {vid_out_color[8]}]
set_property PACKAGE_PIN T9  [get_ports {vid_out_color[7]}]
set_property PACKAGE_PIN P9  [get_ports {vid_out_color[6]}]
set_property PACKAGE_PIN T10 [get_ports {vid_out_color[5]}]
set_property PACKAGE_PIN R10 [get_ports {vid_out_color[4]}]
set_property PACKAGE_PIN R11 [get_ports {vid_out_color[3]}]
set_property PACKAGE_PIN P10 [get_ports {vid_out_color[2]}]
set_property PACKAGE_PIN P11 [get_ports {vid_out_color[1]}]
set_property PACKAGE_PIN N11 [get_ports {vid_out_color[0]}]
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
set_property PACKAGE_PIN R1 [get_ports uart_txd]
set_property PACKAGE_PIN R2 [get_ports uart_rxd]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 14]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 0]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 34]]
set_property IOSTANDARD LVCMOS33 [get_ports -of_objects [get_iobanks 35]]

## AD9215 ADC (bank 35). From archive/adc_bringup/src/constraints/main.xdc
set_property PACKAGE_PIN A3 [get_ports {adc_data[9]}]
set_property PACKAGE_PIN A2 [get_ports {adc_data[8]}]
set_property PACKAGE_PIN B1 [get_ports {adc_data[7]}]
set_property PACKAGE_PIN B2 [get_ports {adc_data[6]}]
set_property PACKAGE_PIN C1 [get_ports {adc_data[5]}]
set_property PACKAGE_PIN C2 [get_ports {adc_data[4]}]
set_property PACKAGE_PIN D1 [get_ports {adc_data[3]}]
set_property PACKAGE_PIN E2 [get_ports {adc_data[2]}]
set_property PACKAGE_PIN E1 [get_ports {adc_data[1]}]
set_property PACKAGE_PIN F2 [get_ports {adc_data[0]}]
set_property PACKAGE_PIN B5 [get_ports adc_or]
# ADC0_CLK: B4 (IO_L4P_T0_35) -> R316 24.9R -> ADC CLK. Forwarded by ODDR in ad9215_adc_if.
set_property PACKAGE_PIN B4 [get_ports adc_clk_out]
# ADC0_PDWN: A4 (IO_L3N_T0_DQS_AD5N_35), 15k pull-up R650 (ADC in standby unless driven low)
set_property PACKAGE_PIN A4 [get_ports adc_pdwn]

## Analog front end relays
set_property PACKAGE_PIN C6 [get_ports {gain_ctl[1]}]
set_property PACKAGE_PIN A5 [get_ports {gain_ctl[0]}]
set_property PACKAGE_PIN A7 [get_ports {k1k0[1]}]
set_property PACKAGE_PIN C7 [get_ports {k1k0[0]}]
set_property PACKAGE_PIN B6 [get_ports k_50ohm]
set_property PACKAGE_PIN B7 [get_ports k_acCplBar]

# Explicit per-port IOSTANDARD for bank 35: the get_iobanks lines above run before these
# PACKAGE_PINs, so they match no ports (DRC NSTD-1 otherwise).
set_property IOSTANDARD LVCMOS33 [get_ports {adc_data[*] adc_or adc_clk_out adc_pdwn gain_ctl[*] k1k0[*] k_50ohm k_acCplBar}]

## DAC (U5 LTC2630, SPI write-only), bank 35, 24.9R series R646-R648 (board/eagle/reva_artix.sch)
# DAC_LD (CS/LD, 15k pull-up R651) G1 IO_L17N_T2_35, DAC_SCK G2 IO_L17P_T2_35, DAC_SDI F4 IO_L14P_T2_SRCC_35
set_property PACKAGE_PIN G1 [get_ports dac_cs_n]
set_property PACKAGE_PIN G2 [get_ports dac_sck]
set_property PACKAGE_PIN F4 [get_ports dac_sdi]
set_property IOSTANDARD LVCMOS33 [get_ports {dac_cs_n dac_sck dac_sdi}]
# the three are flops in spi_master: pack them into the IOB (equal clock-to-out)
set_property IOB TRUE [get_ports {dac_cs_n dac_sck dac_sdi}]

## ---- QSPI boot (agents/sw/qspi_boot.md): config flash U4 (S25FL128L) + boot-slot buttons ----
# NOTE: the port constraints below need the BD change (axi_qspi_flash external SPI_0 named qspi_flash,
# axi_gpio_btn external btn): in a design without those ports get_ports matches nothing (warning / error).
# qspi_flash_ss_io is a 1-bit VECTOR port in the wrapper. The bitstream properties are valid immediately.
# Bitstream configuration for booting from the SPI flash: x4 read, 33 MHz, compressed (~2.2 MB -> less).
# Config bank 14 is powered from 3.3 V (checked: no other CONFIG_VOLTAGE / CFGBVS lines in this file).
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
# Flash data pins (bank 14, dedicated-use after config; user access via axi_quad_spi + STARTUPE2).
# D00 J13, D01 J14, D02 K15, D03 K16, FCS_B L12 (CCLK E8 is dedicated: STARTUPE2.USRCCLKO).
set_property PACKAGE_PIN J13 [get_ports qspi_flash_io0_io]
set_property PACKAGE_PIN J14 [get_ports qspi_flash_io1_io]
set_property PACKAGE_PIN K15 [get_ports qspi_flash_io2_io]
set_property PACKAGE_PIN K16 [get_ports qspi_flash_io3_io]
set_property PACKAGE_PIN L12 [get_ports {qspi_flash_ss_io[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {qspi_flash_io0_io qspi_flash_io1_io qspi_flash_io2_io qspi_flash_io3_io qspi_flash_ss_io[*]}]
set_property PULLUP true [get_ports {qspi_flash_io2_io qspi_flash_io3_io qspi_flash_ss_io[*]}]
## Boot-slot buttons BTN0 D5, BTN1 D6 (bank 35, active high, 4k7 pull-down on the board)
set_property PACKAGE_PIN D5 [get_ports {btn_tri_i[0]}]
set_property PACKAGE_PIN D6 [get_ports {btn_tri_i[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {btn_tri_i[*]}]
