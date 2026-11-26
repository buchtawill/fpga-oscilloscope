PROJ_DIR := oscope_main_proj

all:
	@echo "proj:      (re)create the Vivado project"
	@echo "build:     synth + route with timing/utilization reports"
	@echo "bitstream: build bitstream + XSA"
	@echo "gui:       open the project in Vivado"
	@echo "bdtcl:     export the block design to src/bd/system_bd.tcl"

clean:
	rm -f vivado*.jou vivado*.log vivado_pid*
	rm -rf .Xil NA $(PROJ_DIR)

$(PROJ_DIR):
	vivado -mode batch -source oscope_top_project.tcl

proj: clean $(PROJ_DIR)

build: $(PROJ_DIR)
	vivado -mode batch -source build_synth_impl.tcl

bitstream: $(PROJ_DIR)
	vivado -mode batch -source export_bitstream.tcl

gui: $(PROJ_DIR)
	vivado $(PROJ_DIR)/$(PROJ_DIR).xpr &

bdtcl:
	vivado -mode batch -source export_bd.tcl

.PHONY: all clean proj build bitstream gui bdtcl
