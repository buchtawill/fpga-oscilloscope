# Vivado runs under a systemd memory cap (see README: Memory limit for Vivado builds)
VIVADO ?= $(CURDIR)/../../../tools/vivado_limited.sh

PROJ_NAME := $(notdir $(CURDIR))

all:
	@echo "project:   clean and regenerate the Vivado project"
	@echo "bitstream: regenerate project, then run synthesis/implementation/bitstream"
	@echo "bdtcl:     export block design(s) to src/bd/<name>.tcl (needs 'project' first)"

clean:
	rm -f vivado*.jou vivado*.log vivado*.str
	rm -rf .Xil NA $(PROJ_NAME)_proj

project: clean
	$(VIVADO) -mode batch -source create_proj.tcl

bitstream: project
	$(VIVADO) -mode batch -source export_bitstream.tcl

bdtcl:
	$(VIVADO) -mode batch -source ../scripts/export_bd_tcl.tcl -tclargs $(CURDIR)

.PHONY: all clean project bitstream bdtcl
