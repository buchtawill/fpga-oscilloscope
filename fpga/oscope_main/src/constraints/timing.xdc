# timing.xdc: I/O timing. CDC inside adc_capture uses XPM (self-constrained).
# TODO: once adc_clk_out has a pin, add a generated clock + AD9215 input delays, e.g.
#create_generated_clock -name adc_clk_fwd -source [get_pins -hier *u_clk_fwd/C] -divide_by 1 [get_ports adc_clk_out]
#set_input_delay -clock adc_clk_fwd -max <tPD_max> [get_ports {adc_data[*] adc_or}]
#set_input_delay -clock adc_clk_fwd -min <tPD_min> [get_ports {adc_data[*] adc_or}]

# axi_gpio_vid (ui_clk) samples video-domain (148.5 MHz) debug/status signals: quasi-static,
# read by SW only, and AXI GPIO double-registers its inputs. Not a functional path.
set_false_path -through [get_pins -hier -filter {NAME =~ *axi_gpio_vid/gpio_io_i[*]}]
set_false_path -through [get_pins -hier -filter {NAME =~ *axi_gpio_vid/gpio2_io_i[*]}]
