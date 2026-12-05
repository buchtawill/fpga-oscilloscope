# Host build of the hardware-independent oscope_self_test modules (no Vitis): make, then view
# out/screen.ppm. Not part of the Vitis build (the app only compiles src/*.c).
SRC_DIR := ../src
CFLAGS  := -std=gnu11 -O2 -Wall -Wextra -I$(SRC_DIR)
MODS    := gfx font8x13 fmt record measure scope_ui
OBJS    := $(addprefix out/,$(addsuffix .o,$(MODS))) out/host_sim.o

all: out/host_sim
	./out/host_sim

out/host_sim: $(OBJS)
	$(CC) -o $@ $^ -lm

out/%.o: $(SRC_DIR)/%.c $(wildcard $(SRC_DIR)/*.h) | out
	$(CC) $(CFLAGS) -c -o $@ $<

out/host_sim.o: host_sim.c $(wildcard $(SRC_DIR)/*.h) | out
	$(CC) $(CFLAGS) -c -o $@ $<

out:
	mkdir -p out

clean:
	rm -rf out

.PHONY: all clean
