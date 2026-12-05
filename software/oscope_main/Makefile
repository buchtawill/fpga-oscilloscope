# oscope_main Vitis workspace: platform from the FPGA's XSA + the apps in apps/<app>/src.
#   make                 platform (if the XSA changed) + all app ELFs
#   make <app>           rebuild one app (e.g. make ddr_test)
#   make run APP=<app>   program the FPGA + run <app> over JTAG (HW_SERVER=<host> for remote JTAG)
#   make run APP=oscope_main_app [MODE=self_test|real]   (default real; also the variants)
#                        self_test = ad9215_capture test source, real = ADC input (BNC): the ELF has
#                        both, run_app.tcl patches g_run_mode over JTAG before the CPU starts.
#                        The draw-only / stress variants have no capture: MODE is logged, ignored
#   make run APP=oscope_adc_zero_avg | oscope_adc_noise   variants of oscope_main_app (variants.txt): forced real mode, range 4,
#                        no DAC: it does not match oscope_main_app% below, so no MODE write is made
#                        (MODE=... is warned about and ignored)
#   make run APP=awg_zero_output     AOUT DC level + UART trim keys (+ - > < 0 z Z h l s ?), no video
#   make run APP=color_bar_image [IMAGE=<path>] [SIZE=720x720] [MODE=auto|running|halt]
#                        run color_bars, then scan IMAGE (fit within SIZE, centred) into the live
#                        framebuffer over JTAG line by line (scripts/color_bar_image.py)
#                        (MODE here: default auto)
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
# Apps = apps/*/src + build variants (apps/variants.txt: <variant> <source_app> <defines...>;
# also read by scripts/vitis_common.py). A variant depends on its source app's files.
VARIANTS := $(shell awk '{sub(/#.*/,"")} NF>=2 {print $$1}' apps/variants.txt 2>/dev/null)
src_app   = $(or $(shell awk '{sub(/#.*/,"")} $$1=="$(1)" {print $$2}' apps/variants.txt 2>/dev/null),$(1))
APPS     := $(notdir $(patsubst %/src,%,$(wildcard apps/*/src))) $(VARIANTS)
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
$(call elf,$(1)): $(PLATFORM_STAMP) $(wildcard apps/$(call src_app,$(1))/src/*) apps/variants.txt | $(LOG_DIR)
	$$(VITIS) scripts/build_app_only.py $(1) 2>&1 | tee $(LOG_DIR)/build_$(1).log; exit $$$${PIPESTATUS[0]}
$(1): $(call elf,$(1))
.PHONY: $(1)
endef
$(foreach a,$(APPS),$(eval $(call APP_RULES,$(a))))

# Run modes that are not apps of their own: RUN_ELF_<mode> = the app ELF they run.
RUN_MODES := color_bar_image
RUN_ELF_color_bar_image := color_bars
run_app_name = $(or $(RUN_ELF_$(APP)),$(APP))
PYTHON := $(abspath ../../.venv/bin/python)
IMAGE  ?= assets/mini_tc_quad_720.jpg
SIZE   ?= 720x720
MODE   ?=
# MODE meaning/default/values depend on APP (see the usage at the top).
ifeq ($(APP),color_bar_image)
RUN_MODE_DEFAULT := auto
RUN_MODE_VALUES  := auto running halt
else ifneq ($(filter oscope_main_app%,$(APP)),)
RUN_MODE_DEFAULT := real
RUN_MODE_VALUES  := self_test real
endif
RUN_MODE := $(or $(MODE),$(RUN_MODE_DEFAULT))

run: $(if $(APP),$(call elf,$(run_app_name)),) | $(LOG_DIR)
	@test -n "$(APP)" || { echo "ERROR [Makefile::run] usage: make run APP=<$(subst $() ,|,$(APPS) $(RUN_MODES))> (color_bar_image: [IMAGE=<path>] [SIZE=WxH] [MODE=auto|running|halt]; oscope_main_app*: [MODE=self_test|real])"; exit 1; }
	@test -z "$(RUN_MODE_VALUES)" -o -z "$(MODE)" -o -n "$(filter $(MODE),$(RUN_MODE_VALUES))" || { echo "ERROR [Makefile::run] MODE=$(MODE) invalid for APP=$(APP): use one of: $(RUN_MODE_VALUES)"; exit 1; }
	@test -n "$(RUN_MODE_VALUES)" -o -z "$(MODE)" || echo "WARN [Makefile::run] MODE is not used by APP=$(APP): ignored"
ifeq ($(APP),color_bar_image)
	$(PYTHON) scripts/color_bar_image.py --image "$(IMAGE)" --size $(SIZE) --mode $(RUN_MODE) 2>&1 | tee $(LOG_DIR)/run_color_bar_image.log; exit $${PIPESTATUS[0]}
else ifneq ($(filter oscope_main_app%,$(APP)),)
	$(XSDB) scripts/run_app.tcl $(APP) mode=$(RUN_MODE)
else
	$(XSDB) scripts/run_app.tcl $(APP)
endif

hw:
	$(MAKE) -C $(FPGA_DIR) bitstream

$(LOG_DIR):
	mkdir -p $@

clean:
	rm -rf $(WS) $(LOG_DIR)

.PHONY: all run hw clean
