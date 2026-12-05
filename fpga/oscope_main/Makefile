# Vivado runs under a systemd memory cap (see README: Memory limit for Vivado builds)
VIVADO ?= $(CURDIR)/../../tools/vivado_limited.sh

# Vivado logs go to logs/<target>.log (overwritten each run) instead of vivado.log/.jou
# in this dir. Batch runs skip the journal (it would just replay the .tcl); gui keeps one.
LOG_DIR := logs
vivado_batch = $(VIVADO) -mode batch -nojournal -log $(LOG_DIR)/$(1).log -source $(2)

PROJ_DIR := oscope_main_proj

all:
	@echo "proj:      (re)create the Vivado project"
	@echo "build:     synth + route with timing/utilization reports"
	@echo "bitstream: build bitstream + XSA"
	@echo "gui:       open the project in Vivado"
	@echo "bdtcl:     export the block design to src/bd/system_bd.tcl"

clean:
	rm -rf $(LOG_DIR)
	rm -f vivado*.jou vivado*.log vivado_pid*   # strays from runs outside make
	rm -rf .Xil NA $(PROJ_DIR)

$(PROJ_DIR): | $(LOG_DIR)
	$(MAKE) -C ../shared_ip/ad9215_capture regs
	$(MAKE) -C ../shared_ip/dac_awg regs
	$(call vivado_batch,proj,oscope_top_project.tcl)

proj: clean $(PROJ_DIR)

build: $(PROJ_DIR) | $(LOG_DIR)
	$(call vivado_batch,build,build_synth_impl.tcl)

bitstream: $(PROJ_DIR) | $(LOG_DIR)
	$(call vivado_batch,bitstream,export_bitstream.tcl)

gui: $(PROJ_DIR) | $(LOG_DIR)
	$(VIVADO) -log $(LOG_DIR)/gui.log -journal $(LOG_DIR)/gui.jou $(PROJ_DIR)/$(PROJ_DIR).xpr &

bdtcl: | $(LOG_DIR)
	$(call vivado_batch,bdtcl,export_bd.tcl)

$(LOG_DIR):
	mkdir -p $@

.PHONY: all clean proj build bitstream gui bdtcl
