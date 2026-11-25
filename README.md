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
| `fpga/ip_repo/` | Custom AXI IP (AD9215 stream, ADC control, 7-seg) |
| `fpga/<project>/` | `create_proj.tcl`, `export_bitstream.tcl`, `Makefile`, `src/{bd,constraints,hdl,ip,sim}` |
| `software/<app>/src/` | Vitis/MicroBlaze application sources |
| `tools/` | `png_to_rom.py` (generates `rom_image.v`) |
| `docs/` | Lessons learned, power plan, photos |

## Rebuilding Vivado projects

Vivado 2023.1, part `xc7a50tftg256-1`.

```sh
cd fpga
make project   PROJ=oscope_mblaze_adcstream   # recreate fpga/<proj>/<proj>_proj/
make bitstream PROJ=oscope_mblaze_adcstream   # + synth/impl, writes .bit and .xsa
```

| Project | Description |
|---|---|
| `oscope_mblaze_adcstream` | MicroBlaze + DDR3 + AD9215 stream (latest) |
| `oscope_microblaze_base` | MicroBlaze + DDR3 + UART + 7-seg |
| `oscope_microblaze_video` | + VDMA / video out |
| `oscope_microblaze_video_tpg` | + test pattern generator |
| `oscope_ddr_test` | DDR3 (MIG) bring-up |
| `oscope_periph_test` | RTL-only VGA / UART / 7-seg test |
| `adc_bringup` | RTL ADC math / float conversion + testbenches |

Block designs are stored as the native `.bd` + IP `.xci` + MIG `.prj` under
`src/bd/design_1/`. After the first successful `make project`, run `make bdtcl`
inside a project to export a portable `src/bd/design_1.tcl`; `create_proj.tcl`
prefers that file if present, and the `src/bd/design_1/` folder can then be deleted.

### Windows

`fpga\build.bat` mirrors the Makefiles (defaults to `C:\Xilinx\Vivado\2024.1`;
override with `set VIVADO_DIR=...`):

```bat
cd fpga
build.bat project   oscope_mblaze_adcstream
build.bat bitstream oscope_mblaze_adcstream
build.bat bdtcl     oscope_mblaze_adcstream
build.bat clean
```

Projects were authored in 2023.1; on 2024.1 `create_proj.tcl` upgrades the IP
automatically and writes `ip_upgrade_*.log` / `ip_status_*.rpt` into the build dir.
