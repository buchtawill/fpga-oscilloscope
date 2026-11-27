# FPGA Oscilloscope

A custom 8-layer FPGA oscilloscope board built around a Xilinx Artix-7 **XC7A50T-FTG256**
and an **AD9215** ADC, with 256MB DDR3 and a MicroBlaze soft processor.

![Rev A board running, 7-segment showing "bEEF"](docs/images/beef_7seg.JPG)

- Project page: https://buchtawill.github.io/fpga_scope.html
- Writeup: https://buchtawill.github.io/documents/fpga_writeup.pdf

## Layout

| Path | Contents |
|---|---|
| `board/eagle/` | Eagle schematic, board, and part libraries (rev A) |
| `board/fab/reva/` | Gerbers, drill, pick-and-place, stackup, BOM |
| `board/analog-sim/` | LTspice / PSpice front-end and supply simulations |
| `board/pinout/` | FPGA package files and bank pin assignments |
| `board/scripts/` | Eagle symbol and connection script generators |
| `fpga/oscope_main/` | Unified design: build scripts, block design, constraints |
| `fpga/shared_ip/<ip>/` | Hand-written cores: `rtl/`, `verif/`, `Makefile` (xsim) |
| `fpga/archive/` | Earlier bring-up projects (scripted, Vivado 2023.1) |
| `software/<app>/src/` | Vitis/MicroBlaze application sources |
| `tools/` | `xilinx_env.sh` (Xilinx install paths), `vivado_limited.sh` (memory cap), `png_to_rom.py` (generates `rom_image.v`) |
| `docs/` | Lessons learned, power plan, photos |

## Xilinx tool paths

`tools/xilinx_env.sh` is the **only** place that knows where the Xilinx tools are installed. Every Makefile and script sources it itself, so a fresh shell needs no setup. It skips a tool whose environment is already loaded.

```sh
XILINX_ROOT="${XILINX_ROOT:-/tools/Xilinx}"   # per-machine defaults
XILINX_VERSION="${XILINX_VERSION:-2024.1}"
```

**These are per-machine values.** Override them with env vars (`XILINX_ROOT=/opt/Xilinx make ...`) or edit the defaults. To load tools into an interactive shell: `source tools/xilinx_env.sh [vivado] [vitis] [petalinux]` (Vivado is the default), or `source boot_env.sh` for all three plus the Python venv.

## Memory limit for Vivado builds

Vivado runs launched from the Makefiles go through `tools/vivado_limited.sh`, which wraps `vivado` in a transient `systemd-run --user --scope` unit so a runaway synth/impl can't crash the whole machine:

| Limit | Value | Behavior |
|-------|-------|----------|
| `MemoryHigh` (soft) | **26G** | kernel throttles and reclaims aggressively above this |
| `MemoryMax` (hard) | **27G** | processes in the scope are OOM-killed above this |

Swap is disabled for the scope (`MemorySwapMax=0`) so the hard limit can't be sidestepped.

**These values are tuned for a 32 GB machine and must be modified per machine.** Leave a few GB of headroom for the OS/desktop. Override without editing files:

```sh
VIVADO_MEM_HIGH=12G VIVADO_MEM_MAX=14G make bitstream
```

or change the defaults at the top of `tools/vivado_limited.sh`. To bypass the wrapper entirely: `make VIVADO=vivado ...` (needs Vivado already on `PATH`). Requires a systemd user session with the `memory` controller delegated (default on Ubuntu 22.04+); otherwise the wrapper warns and runs Vivado unlimited. Only `make`-launched Vivado is covered; a Vivado started by hand needs `tools/vivado_limited.sh <args>`.

## Building

See [`fpga/oscope_main/README.md`](fpga/oscope_main/README.md). In short:

```sh
cd fpga/oscope_main
make proj && make bitstream        # Linux
build.bat proj & build.bat bitstream   # Windows (Vivado 2024.1)
```

Unit tests: `cd fpga/shared_ip/adc_capture && make sim`.
Archived projects: `cd fpga/archive && make project PROJ=<name>` / `build.bat project <name>`.
