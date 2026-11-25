PROJ_NAME := $(notdir $(CURDIR))

all:
	@echo "project:   clean and regenerate the Vivado project"
	@echo "bitstream: regenerate project, then run synthesis/implementation/bitstream"
	@echo "bdtcl:     export block design(s) to src/bd/<name>.tcl (needs 'project' first)"

clean:
	rm -f vivado*.jou vivado*.log vivado*.str
	rm -rf .Xil NA $(PROJ_NAME)_proj

project: clean
	vivado -mode batch -source create_proj.tcl

bitstream: project
	vivado -mode batch -source export_bitstream.tcl

bdtcl:
	vivado -mode batch -source ../scripts/export_bd_tcl.tcl -tclargs $(CURDIR)

.PHONY: all clean project bitstream bdtcl
