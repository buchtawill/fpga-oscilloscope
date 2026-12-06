# Host test of the QSPI bootloader's image code (boot_image.c) against the real app ELFs (no Vitis,
# no hardware). make: packs oscope_main_app (MODE=real patched) and color_bars with scripts/pack_app.py,
# extracts the reference segment with objcopy, parses + loads the "flash" files in C into a simulated
# DDR, compares byte for byte and runs the negative tests. Needs the built ELFs (make all) and the
# Vitis RISC-V binutils (nm/objcopy; PATH after `source tools/xilinx_env.sh vitis`, or RISCV_BIN).
SRC_DIR  := ../src
PACK     := ../../../scripts/pack_app.py
WS       := ../../../workspace
RISCV_BIN ?= /tools/Xilinx/Vitis/2024.1/gnu/riscv/lin/riscv64-unknown-elf/bin
NM       := $(RISCV_BIN)/riscv64-unknown-elf-nm
OBJCOPY  := $(RISCV_BIN)/riscv64-unknown-elf-objcopy
MAIN_ELF := $(WS)/oscope_main_app/build/oscope_main_app.elf
BARS_ELF := $(WS)/color_bars/build/color_bars.elf
MODE_REAL := 0x4D4F4401
CFLAGS   := -std=gnu11 -O1 -g -Wall -Wextra -fsanitize=address,undefined -I$(SRC_DIR)

all: test

out/host_test: host_test.c $(SRC_DIR)/boot_image.c $(SRC_DIR)/boot_image.h | out
	$(CC) $(CFLAGS) -o $@ host_test.c $(SRC_DIR)/boot_image.c

out/slot0.bin: $(MAIN_ELF) $(PACK) | out
	python3 $(PACK) $< -o $@ --name "oscope_main_app real" --set g_run_mode=$(MODE_REAL)
out/slot1.bin: $(BARS_ELF) $(PACK) | out
	python3 $(PACK) $< -o $@ --name color_bars
# reference = file-backed contents of the ELF (the NOLOAD LMB segment has no contents)
out/%.ref.bin: out/%.elf | out
	$(OBJCOPY) -O binary $< $@
out/slot0.elf: $(MAIN_ELF) | out
	cp $< $@
out/slot1.elf: $(BARS_ELF) | out
	cp $< $@

test: out/host_test out/slot0.bin out/slot1.bin out/slot0.ref.bin out/slot1.ref.bin
	python3 $(PACK) --dump out/slot0.bin
	python3 $(PACK) --dump out/slot1.bin
	./out/host_test out/slot0.bin out/slot0.ref.bin \
	    0x$$($(NM) out/slot0.elf | awk '$$3=="g_run_mode"{print $$1}') $(MODE_REAL) \
	    out/slot1.bin out/slot1.ref.bin 0 0
	$(MAKE) --no-print-directory packer-errors

# pack_app.py error paths
packer-errors: | out
	@! python3 $(PACK) $(MAIN_ELF) -o out/x.bin --set no_such_symbol=1 2>/dev/null || { echo "FAIL missing symbol accepted"; exit 1; }
	@! python3 $(PACK) $(MAIN_ELF) -o out/x.bin --set __bss_start=1 2>/dev/null || { echo "FAIL bss symbol accepted"; exit 1; }
	@! python3 $(PACK) out/slot0.bin -o out/x.bin 2>/dev/null || { echo "FAIL non-ELF accepted"; exit 1; }
	@! python3 $(PACK) $(WS)/oscope_main_platform/hw/sdt/oscope_main_proj.bit -o out/x.bin 2>/dev/null || { echo "FAIL non-ELF accepted"; exit 1; }
	@echo "packer error paths ok"

out:
	mkdir -p $@

clean:
	$(RM) -r out

.PHONY: all test packer-errors clean
