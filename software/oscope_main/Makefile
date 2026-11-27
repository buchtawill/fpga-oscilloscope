# oscope_main Vitis workspace: platform from the FPGA's XSA + the apps in apps/<app>/src.
#   make                 platform (if the XSA changed) + all app ELFs
#   make <app>           rebuild one app (e.g. make ddr_test)
#   make run APP=<app>   program the FPGA + run <app> over JTAG (HW_SERVER=<host> for remote JTAG)
#   make hw              rebuild the hardware (Vivado bitstream + XSA) first
#   make clean           delete workspace/
#
# Handoff: the FPGA build (fpga/oscope_main: make bitstream) writes the XSA. This Makefile
# only depends on that FILE: a newer XSA re-creates the platform and every app. It never runs
# Vivado on its own (a ~6 min build); use `make hw` for that explicitly.

SHELL := /bin/bash
XENV  := source $(abspath ../../tools/xilinx_env.sh) vitis
VITIS := $(XENV) && vitis -s
XSDB  := $(XENV) && xsdb

FPGA_DIR := ../../fpga/oscope_main
XSA      := $(FPGA_DIR)/oscope_main_proj/oscope_main_proj.xsa
WS       := workspace
LOG_DIR  := logs
PLATFORM_STAMP := $(WS)/.platform.stamp
APPS     := $(notdir $(patsubst %/src,%,$(wildcard apps/*/src)))
elf       = $(WS)/$(1)/build/$(1).elf

all: $(foreach a,$(APPS),$(call elf,$(a)))

$(XSA):
	@echo "ERROR [Makefile::xsa] $(XSA) not found: run 'make hw' (or make -C $(FPGA_DIR) bitstream)"; exit 1

# New XSA or script change: fresh workspace + platform (apps are then rebuilt by their own rules).
$(PLATFORM_STAMP): $(XSA) scripts/create_vitis.py scripts/vitis_common.py | $(LOG_DIR)
	$(VITIS) scripts/create_vitis.py --platform-only 2>&1 | tee $(LOG_DIR)/create_vitis.log; exit $${PIPESTATUS[0]}
	touch $@

# Per-app: rebuilt when its sources or the platform change.
define APP_RULES
$(call elf,$(1)): $(PLATFORM_STAMP) $(wildcard apps/$(1)/src/*) | $(LOG_DIR)
	$$(VITIS) scripts/build_app_only.py $(1) 2>&1 | tee $(LOG_DIR)/build_$(1).log; exit $$$${PIPESTATUS[0]}
$(1): $(call elf,$(1))
.PHONY: $(1)
endef
$(foreach a,$(APPS),$(eval $(call APP_RULES,$(a))))

run: $(if $(APP),$(call elf,$(APP)),)
	@test -n "$(APP)" || { echo "ERROR [Makefile::run] usage: make run APP=<$(subst $() ,|,$(APPS))>"; exit 1; }
	$(XSDB) scripts/run_app.tcl $(APP)

hw:
	$(MAKE) -C $(FPGA_DIR) bitstream

$(LOG_DIR):
	mkdir -p $@

clean:
	rm -rf $(WS) $(LOG_DIR)

.PHONY: all run hw clean
