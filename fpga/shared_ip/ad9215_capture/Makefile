# ad9215_capture: simulation (xsim), elaboration, OOC synthesis, register generation.
#
#   make test TEST=test_x [SEED=n] [DEPTH=12]
#                               run one test of the shared testbench verif/tb_top.sv
#                               (tests: verif/tests/test_*.sv, one class per file). SEED
#                               defaults to a fresh random value (printed, and in the log
#                               name build/logs/<test>_d<depth>_s<seed>.log). DEPTH sets
#                               tb_top's DEPTH_LOG2 (12 for speed, 15 = the real core).
#                               PASS = log has the "PASS <test>" line and no "Error:" line
#                               (scoreboard error, SVA failure or watchdog = FAIL).
#                               NOBUILD=1 skips the compile / elab dependency check.
#                               PLUSARGS="A=1 B=2" adds +A=1 +B=2 (e.g. SOAK_N=300,
#                               TIMEOUT_US=<n>).
#   make regress [JOBS=4]       BFM self-test + every test with fresh seeds at DEPTH=12, plus
#                               REGRESS_D15 tests at DEPTH=15, JOBS sims in parallel; prints a
#                               summary table (build/logs/regress_results.txt), exits non-zero
#                               on any FAIL (scripts/regress.sh). Builds first, then runs the
#                               tests with NOBUILD=1 (no rebuild check, safe in parallel).
#   make tests                  list the tests
#   make compile                xvlog of RTL + testbench + all tests only
#   make waves TEST=test_x [SEED=n]   rerun one test with -debug typical, open the GUI
#   make sim TB=tb_ad9215_bfm   run a standalone testbench module (default tb_ad9215_bfm)
#   make elab                   compile + elaborate the RTL alone (top: ad9215_capture_wrapper)
#   make synth                  out-of-context synth + impl of the wrapper (scripts/ooc_synth.tcl),
#                               reports in build/ooc/
#   make regs                   generate rdl/out/ from rdl/*.rdl: regblock SV + C header (PeakRDL)
#                               and the testbench register package (scripts/gen_tb_regs.py,
#                               systemrdl-compiler), repo .venv. Build product: sim/elab/synth
#                               regenerate it when the .rdl changes; never edit or commit rdl/out/.
#   make clean                  remove build/ and rdl/out/
# Vivado: uses $(XILINX_VIVADO); on Linux it's resolved from tools/xilinx_env.sh, defaults to
# C:/Xilinx/Vivado/2024.1 on Windows, where the .bat launchers are called.
# One xvlog compile (build/.xvlog.stamp) covers RTL, BFM, testbench and all tests;
# build/test_list.svh (includes + name -> object factory) is generated from
# verif/tests/test_*.sv. xelab snapshots: tb_top_d<DEPTH>, <TB>. `make test` runs xsim in
# build/run/<test>_d<depth>_s<seed>/ on a copy of the snapshot (kept on FAIL for debug).
# All outputs in build/.

TB    ?= tb_ad9215_bfm
TEST  ?= test_regs_smoke
DEPTH ?= 12
ifndef SEED
SEED := $(shell echo $$(( (RANDOM << 15) | RANDOM )))
endif
REGRESS_D15 ?= test_ramp_record test_decim_sample test_continuous

ifeq ($(OS),Windows_NT)
XILINX_VIVADO ?= C:/Xilinx/Vivado/2024.1
BAT := .bat
VIVADO := $(XILINX_VIVADO)/bin/vivado$(BAT)
else
# Linux: install path comes from the single source of truth, tools/xilinx_env.sh
XILINX_VIVADO ?= $(shell bash -c 'source ../../../tools/xilinx_env.sh vivado >/dev/null 2>&1 && echo "$$XILINX_VIVADO"')
VIVADO := $(abspath ../../../tools/vivado_limited.sh)
endif
ifeq ($(strip $(XILINX_VIVADO)),)
$(error XILINX_VIVADO unresolved: check XILINX_ROOT / XILINX_VERSION in tools/xilinx_env.sh)
endif
XVLOG  := $(XILINX_VIVADO)/bin/xvlog$(BAT)
XELAB  := $(XILINX_VIVADO)/bin/xelab$(BAT)
XSIM   := $(XILINX_VIVADO)/bin/xsim$(BAT)

ifeq ($(OS),Windows_NT)
PEAKRDL ?= ../../../.venv/Scripts/peakrdl
PYTHON  ?= ../../../.venv/Scripts/python
else
PEAKRDL ?= ../../../.venv/bin/peakrdl
PYTHON  ?= ../../../.venv/bin/python
endif

REGS_DIR   := rdl/out
REGS_STAMP := $(REGS_DIR)/.stamp

PKGS := $(REGS_DIR)/ad9215_capture_regs_pkg.sv rtl/ad9215_capture_pkg.sv
RTL  := $(PKGS) $(REGS_DIR)/ad9215_capture_regs.sv \
        $(filter-out $(PKGS),$(wildcard rtl/*.sv)) $(wildcard rtl/*.v)
# testbench: compile order matters (interfaces and packages first)
TB_SRCS   := $(REGS_DIR)/ad9215_capture_tb_regs_pkg.sv verif/ad9215_bfm.sv verif/tb_if.sv \
             verif/tb_pkg.sv verif/tb_sva.sv verif/tb_top.sv \
             $(filter-out verif/ad9215_bfm.sv verif/tb_if.sv verif/tb_pkg.sv verif/tb_sva.sv verif/tb_top.sv,$(wildcard verif/*.sv))
TEST_SRCS := $(wildcard verif/tests/*.sv)
TESTS     := $(filter-out test_base,$(basename $(notdir $(wildcard verif/tests/test_*.sv))))
SRCS      := $(RTL) $(TB_SRCS)
# $readmemh tables (committed, scripts/gen_sine_lut.py): opened by name from the xsim run
# directory, so they are copied next to every run; OOC synth reads them with read_mem
MEMS      := $(wildcard rtl/*.mem)

XPM  := $(XILINX_VIVADO)/data/ip/xpm
LIBS := $(XPM)/xpm_cdc/hdl/xpm_cdc.sv $(XPM)/xpm_memory/hdl/xpm_memory.sv \
        $(XPM)/xpm_fifo/hdl/xpm_fifo.sv \
        $(XILINX_VIVADO)/data/verilog/src/glbl.v

COMPILE_STAMP := build/.xvlog.stamp
SNAP          := tb_top_d$(DEPTH)
SNAP_STAMP    := build/.elab_$(SNAP).stamp
LOG           := build/logs/$(TEST)_d$(DEPTH)_s$(SEED).log
# each run gets a private copy of the snapshot (xsim writes into xsim.dir/<snapshot>/
# at run time, so parallel runs of one snapshot clobber each other); removed on PASS
RUN_DIR       := build/run/$(TEST)_d$(DEPTH)_s$(SEED)

# ---------------------------------------------------------------- testbench
# test_list.svh: regenerated every run, replaced only when its content changes
build/test_list.svh: FORCE
	@mkdir -p build
	@{ echo "// generated by make from verif/tests/test_*.sv: do not edit"; \
	   for t in $(TESTS); do echo '`include "tests/'$$t'.sv"'; done; \
	   echo "function automatic test_base create_test(input string name, input env e);"; \
	   echo "    case (name)"; \
	   for t in $(TESTS); do echo "        \"$$t\": begin $$t t = new(e); return t; end"; done; \
	   echo "        default: return null;"; \
	   echo "    endcase"; \
	   echo "endfunction"; } > $@.tmp
	@if cmp -s $@.tmp $@; then rm -f $@.tmp; else mv -f $@.tmp $@; fi

$(COMPILE_STAMP): $(REGS_STAMP) $(SRCS) $(TEST_SRCS) build/test_list.svh
	mkdir -p build
	cd build && $(XVLOG) --sv -i ../verif -i . $(LIBS) $(addprefix ../,$(SRCS)) > xvlog.out 2>&1 \
	    || { grep -E "ERROR" xvlog.out; exit 1; }
	@grep -E "^WARNING" build/xvlog.out | head -20 || true
	touch $@

compile: $(COMPILE_STAMP)

# (-generic_top / -testplusarg go through option files: cmd.exe splits A=B arguments of the .bat)
build/.elab_tb_top_d%.stamp: $(COMPILE_STAMP)
	echo "-generic_top DEPTH_LOG2=$*" > build/elab_tb_top_d$*.opt
	cd build && $(XELAB) tb_top glbl -L unisims_ver -f elab_tb_top_d$*.opt -debug off \
	    -snapshot tb_top_d$* > xelab_tb_top_d$*.out 2>&1 || { grep -E "ERROR|Error" xelab_tb_top_d$*.out; exit 1; }
	@grep -E "^WARNING" build/xelab_tb_top_d$*.out | head -20 || true
	touch $@

test: $(if $(NOBUILD),,$(SNAP_STAMP))
	@mkdir -p build/logs
	@echo "test $(TEST) seed $(SEED) depth $(DEPTH) -> $(LOG)"
	@echo "-testplusarg TEST=$(TEST) -testplusarg SEED=$(SEED) -sv_seed $(SEED) $(foreach p,$(PLUSARGS),-testplusarg $(p))" > build/logs/$(TEST)_d$(DEPTH)_s$(SEED).opt
	@rm -rf $(RUN_DIR) && mkdir -p $(RUN_DIR)/xsim.dir && cp -r build/xsim.dir/$(SNAP) $(RUN_DIR)/xsim.dir/
	@cp $(MEMS) $(RUN_DIR)/
	@cd $(RUN_DIR) && $(XSIM) $(SNAP) -R -f ../../logs/$(TEST)_d$(DEPTH)_s$(SEED).opt -log ../../../$(LOG) > /dev/null 2>&1 || true
	@grep -E "^(PASS|FAIL) " $(LOG) || echo "FAIL $(TEST) seed=$(SEED) (no result line, see $(LOG))"
	@grep -q "^PASS $(TEST) " $(LOG) && ! grep -qE "^(Error|ERROR|Fatal|FATAL)" $(LOG) && rm -rf $(RUN_DIR)

waves: $(COMPILE_STAMP)
	mkdir -p build/logs
	echo "-generic_top DEPTH_LOG2=$(DEPTH)" > build/elab_tb_top_d$(DEPTH).opt
	cd build && $(XELAB) tb_top glbl -L unisims_ver -f elab_tb_top_d$(DEPTH).opt -debug typical -snapshot $(SNAP)_dbg
	echo "-testplusarg TEST=$(TEST) -testplusarg SEED=$(SEED) -sv_seed $(SEED)" > build/logs/waves.opt
	cp $(MEMS) build/
	cd build && $(XSIM) $(SNAP)_dbg -gui -f logs/waves.opt

JOBS ?= 4
regress:
	@JOBS=$(JOBS) sh scripts/regress.sh "$(TESTS)" "$(REGRESS_D15)"

tests:
	@for t in $(TESTS); do echo $$t; done

# ---------------------------------------------------------------- standalone TB / RTL
sim: $(COMPILE_STAMP)
	cd build && $(XELAB) $(TB) glbl -L unisims_ver -debug typical -snapshot $(TB)
	cp $(MEMS) build/
	cd build && $(XSIM) $(TB) -R -log $(TB).sim.log
	grep -q '^PASS' build/$(TB).sim.log

elab: $(REGS_STAMP)
	mkdir -p build/elab
	cd build/elab && $(XVLOG) --sv $(LIBS) $(addprefix ../../,$(RTL))
	cd build/elab && $(XELAB) ad9215_capture_wrapper glbl -L unisims_ver -debug typical -snapshot elab_wrapper

synth: $(REGS_STAMP)
	mkdir -p build/ooc
	cd build/ooc && $(VIVADO) -mode batch -nojournal -nolog -source ../../scripts/ooc_synth.tcl

# ---------------------------------------------------------------- registers
$(REGS_STAMP): $(wildcard rdl/*.rdl) scripts/gen_tb_regs.py
	rm -rf $(REGS_DIR)
	mkdir -p $(REGS_DIR)
	$(PEAKRDL) regblock rdl/ad9215_capture.rdl -o $(REGS_DIR) --cpuif axi4-lite-flat --hwif-report
	$(PEAKRDL) c-header rdl/ad9215_capture.rdl -o $(REGS_DIR)/ad9215_capture_regs.h
	$(PYTHON) scripts/gen_tb_regs.py rdl/ad9215_capture.rdl $(REGS_DIR)/ad9215_capture_tb_regs_pkg.sv
	touch $@

$(REGS_DIR)/ad9215_capture_regs_pkg.sv $(REGS_DIR)/ad9215_capture_regs.sv $(REGS_DIR)/ad9215_capture_tb_regs_pkg.sv: $(REGS_STAMP)

regs: $(REGS_STAMP)

clean:
	rm -rf build $(REGS_DIR) *.jou *.log *.pb .Xil xsim.dir

FORCE:
.PHONY: sim elab regress waves synth regs clean test tests compile FORCE
