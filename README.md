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
| `tools/` | `png_to_rom.py` (generates `rom_image.v`) |
| `docs/` | Lessons learned, power plan, photos |

## Building

See [`fpga/oscope_main/README.md`](fpga/oscope_main/README.md). In short:

```sh
cd fpga/oscope_main
make proj && make bitstream        # Linux
build.bat proj & build.bat bitstream   # Windows (Vivado 2024.1)
```

Unit tests: `cd fpga/shared_ip/adc_capture && make sim`.
Archived projects: `cd fpga/archive && make project PROJ=<name>` / `build.bat project <name>`.
