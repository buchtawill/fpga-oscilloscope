# Host build of the hardware-independent oscope_main_app modules (no Vitis): make, then view
# out/screen_<mode>.ppm. Not part of the Vitis build (the app only compiles src/*.c).
# One binary, run once per run mode (runmode.h, same as 'make run MODE='): real = ADC source
# (per-range calibration of calib.h), self_test = built-in test source (2 Vpp = 512 codes).
SRC_DIR := ../src
CFLAGS  := -std=gnu11 -O2 -Wall -Wextra -I$(SRC_DIR)
MODS    := gfx font8x13 fmt record measure scope_ui runmode zero_stats
MODES   := self_test real
HDRS    := $(wildcard $(SRC_DIR)/*.h)

all: $(addprefix run_,$(MODES))

out/host_sim: $(addprefix out/,$(addsuffix .o,$(MODS))) out/host_sim.o
	$(CC) -o $@ $^ -lm
out/%.o: $(SRC_DIR)/%.c $(HDRS) | out
	$(CC) $(CFLAGS) -c -o $@ $<
out/host_sim.o: host_sim.c $(HDRS) | out
	$(CC) $(CFLAGS) -c -o $@ $<
out:
	mkdir -p $@

define RUN_RULE
run_$(1): out/host_sim
	./out/host_sim out/screen_$(1).ppm $(1)
endef
$(foreach m,$(MODES),$(eval $(call RUN_RULE,$(m))))

clean:
	$(RM) -r out

.PHONY: all clean $(addprefix run_,$(MODES))
