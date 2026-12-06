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
#   make boot-image      QSPI boot image (agents/sw/qspi_boot.md), offline, no hardware: qspi_boot ELF baked into the
#                        bitstream BRAM (updatemem) -> workspace/boot/boot.bit; slot0.bin = SLOT0_APP (default
#                        oscope_main_app, SLOT0_MODE=real|self_test) + slot1.bin = SLOT1_APP (default color_bars)
#                        packed with scripts/pack_app.py; boot.mcs = bit @0x0, slot0 @0x400000, slot1 @0x500000
#   make flash           boot-image, then erase + program + verify the S25FL128L (Vivado hw_manager,
#                        HW_SERVER=<host> for remote JTAG) and reconfigure the FPGA from flash (JP1 = Master SPI)
#   make flash-app APP=<app> SLOT=<0..3> [MODE=real|self_test]   pack + program only that slot (0x400000 + SLOT*0x100000)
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

# ---- QSPI boot image + flashing (agents/sw/qspi_boot.md) ----
BOOT        := $(WS)/boot
PLAT_HW     := $(WS)/oscope_main_platform/hw/sdt
SLOT0_APP   ?= oscope_main_app
SLOT0_MODE  ?= real
SLOT1_APP   ?= color_bars
SLOT1_MODE  ?=
XENV_VIVADO := source $(abspath ../../tools/xilinx_env.sh) vivado
VIVADO_LIM  := $(abspath ../../tools/vivado_limited.sh)
vivado_batch = $(VIVADO_LIM) -mode batch -nojournal -log $(LOG_DIR)/$(1).log -source scripts/flash.tcl -tclargs $(2)
RUN_MODE_WORD_real      := 0x4D4F4401
RUN_MODE_WORD_self_test := 0x4D4F4400
# pack_slot,<app>,<mode>,<out>: only oscope_main_app* carry g_run_mode (patched into .data: no JTAG at flash boot)
pack_slot = python3 scripts/pack_app.py $(call elf,$(1)) -o $(3) --name "$(1)$(if $(2), $(2))" \
	$(if $(filter oscope_main_app%,$(1)),$(if $(2),--set g_run_mode=$(or $(RUN_MODE_WORD_$(2)),$(error MODE=$(2): use real|self_test))))

$(BOOT):
	mkdir -p $@

# qspi_boot.elf -> LMB BRAM init of the platform bitstream (the mmi says Endianness="Big": updatemem
# reads the ELF's own byte order, checked 2026-12-05: Big/Little mmi give identical bitstreams)
$(BOOT)/boot.bit: $(PLAT_HW)/oscope_main_proj.bit $(PLAT_HW)/oscope_main_proj.mmi $(call elf,qspi_boot) | $(BOOT) $(LOG_DIR)
	$(XENV_VIVADO) && updatemem -meminfo $(PLAT_HW)/oscope_main_proj.mmi -data $(call elf,qspi_boot) \
	    -bit $(PLAT_HW)/oscope_main_proj.bit -proc design_1_i/microblaze_0 -out $@ -force 2>&1 | tee $(LOG_DIR)/updatemem.log; exit $${PIPESTATUS[0]}
$(BOOT)/slot0.bin: $(call elf,$(SLOT0_APP)) scripts/pack_app.py | $(BOOT)
	$(call pack_slot,$(SLOT0_APP),$(SLOT0_MODE),$@)
$(BOOT)/slot1.bin: $(call elf,$(SLOT1_APP)) scripts/pack_app.py | $(BOOT)
	$(call pack_slot,$(SLOT1_APP),$(SLOT1_MODE),$@)
$(BOOT)/boot.mcs: $(BOOT)/boot.bit $(BOOT)/slot0.bin $(BOOT)/slot1.bin scripts/flash.tcl | $(LOG_DIR)
	$(call vivado_batch,flash_mcs,mcs $@ 0x0 $(BOOT)/boot.bit 0x400000 $(BOOT)/slot0.bin 0x500000 $(BOOT)/slot1.bin)

boot-image: $(BOOT)/boot.mcs
	@ls -l $(BOOT)/boot.bit $(BOOT)/slot0.bin $(BOOT)/slot1.bin $(BOOT)/boot.mcs

flash: boot-image
	$(call vivado_batch,flash_program,program $(BOOT)/boot.mcs)

# One slot only: MCS with just that address range (erase / program / verify cover only it), then reboot.
flash-app: | $(BOOT) $(LOG_DIR)
	@test -n "$(APP)" -a -n "$(filter 0 1 2 3,$(SLOT))" || { echo "ERROR [Makefile::flash-app] usage: make flash-app APP=<app> SLOT=<0..3> [MODE=real|self_test]"; exit 1; }
	@test -f $(call elf,$(APP)) || $(MAKE) $(APP)
	$(call pack_slot,$(APP),$(or $(MODE),$(if $(filter oscope_main_app%,$(APP)),real)),$(BOOT)/slot_$(SLOT).bin)
	$(call vivado_batch,flash_mcs,mcs $(BOOT)/slot_$(SLOT).mcs $(shell printf '0x%X' $$((0x400000 + $(or $(SLOT),0) * 0x100000))) $(BOOT)/slot_$(SLOT).bin)
	$(call vivado_batch,flash_program,program $(BOOT)/slot_$(SLOT).mcs)

$(LOG_DIR):
	mkdir -p $@

clean:
	rm -rf $(WS) $(LOG_DIR)

.PHONY: all run hw clean boot-image flash flash-app
