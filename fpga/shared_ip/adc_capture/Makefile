# Simulate verif/tb_adc_capture.sv with xsim.
#   make sim    run the testbench (prints PASS/FAIL)
#   make waves  run, then open the waveform in the Vivado GUI
#   make clean
# Vivado install path comes from tools/xilinx_env.sh (Linux).

XILINX_VIVADO ?= $(shell bash -c 'source ../../../tools/xilinx_env.sh vivado >/dev/null 2>&1 && echo "$$XILINX_VIVADO"')
ifeq ($(strip $(XILINX_VIVADO)),)
$(error XILINX_VIVADO unresolved: check XILINX_ROOT / XILINX_VERSION in tools/xilinx_env.sh)
endif
XBIN := $(XILINX_VIVADO)/bin

TB   := tb_adc_capture
SRCS := ../common/rtl/axil_slave.v $(wildcard rtl/*.v) $(wildcard verif/*.sv)

XPM  := $(XILINX_VIVADO)/data/ip/xpm
LIBS := $(XPM)/xpm_cdc/hdl/xpm_cdc.sv $(XPM)/xpm_memory/hdl/xpm_memory.sv \
        $(XPM)/xpm_fifo/hdl/xpm_fifo.sv \
        $(XILINX_VIVADO)/data/verilog/src/unisims/ODDR.v \
        $(XILINX_VIVADO)/data/verilog/src/glbl.v

sim:
	mkdir -p build
	cd build && $(XBIN)/xvlog --sv $(LIBS) $(addprefix ../,$(SRCS))
	cd build && $(XBIN)/xelab $(TB) glbl -debug typical -snapshot $(TB)
	cd build && $(XBIN)/xsim $(TB) -R

waves:
	cd build && $(XBIN)/xsim $(TB) -gui -tclbatch ../verif/waves.tcl

clean:
	rm -rf build *.jou *.log *.pb .Xil xsim.dir

.PHONY: sim waves clean
