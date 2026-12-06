---
title: System overview
area: overview
updated: 2026-12-06 17:53 UTC
sources: [fpga/oscope_main/src/bd/system_bd.tcl, board/eagle/reva_artix.sch, software/oscope_main/]
---
# System overview

Custom single-channel FPGA oscilloscope, board rev A (Eagle, 8 layers, fabbed 2023).
Current state and next steps: [Status](status.md).

- **FPGA:** Xilinx Artix-7 XC7A50T-1FTG256. Active design `fpga/oscope_main` (Vivado 2024.1),
  MicroBlaze V (RISC-V) soft CPU, see [MicroBlaze system](rtl/microblaze_system.md)
- **ADC:** AD9215BRUZ-105 (populated; BOM says -65), 10-bit, up to 105 MSPS (run at 50 MSPS), see [ADC](pcb/adc_ad9215.md)
- **Capture IP:** `ad9215_capture` (trigger, decimation, ring buffer, AFE control, test
  waveform source), see [architecture](rtl/ad9215_capture_arch.md)
- **Memory:** DDR3, MT41J128M16 (x16, 256 MB at 0x8000_0000), see [DDR3 layout](pcb/ddr3_layout.md)
- **Front end:** relay attenuation + op-amp + single-to-diff driver, see [Analog front end](pcb/analog_front_end.md)
- **Outputs:** VGA via ADV7125 DAC (1080p60), 4-digit 7-segment, UART + JTAG via FT2232H
  (both parts confirmed in the schematic), AOUT BNC from the LTC2630 DAC driven by `dac_awg` ([DAC output](pcb/dac_ltc2630.md))
- **Also on the board (unused so far):** STM32F103 (U7) with rotary-encoder headers ROT1-3, an STM32 <-> FPGA SPI + 2 GPIO link and a J2 USB-A port that cannot work (device-only MCU, [errata](pcb/errata.md)); config flash U4 = S25FL128L, now used for power-on boot ([QSPI boot](sw/qspi_boot.md), HW-validated 2026-12-06)
- **Power:** ADP5052 multi-rail PMIC + LDOs, see [Power](pcb/power.md)

Signal flow: BNC → [front end](pcb/analog_front_end.md) → AD9215 → `ad9215_capture` → AXI DMA
→ DDR3 → MicroBlaze V / VDMA → [video](rtl/video_pipeline.md). Full detail in [Datapath](rtl/datapath.md).

## Repo map
| Path | What |
|---|---|
| `board/` | Eagle sources, fab outputs, analog sims, pinout |
| `fpga/oscope_main/` | active Vivado design (scripted; `make proj/bitstream`), see [Build flow](rtl/build_flow.md) |
| `fpga/shared_ip/` | hand-written IP + testbenches, see [Custom IP](rtl/custom_ip.md) |
| `software/oscope_main/` | scripted Vitis workspace + apps, see [Vitis flow](sw/vitis_flow.md) |
| `tools/` | `xilinx_env.sh` (tool paths), `vivado_limited.sh` (memory cap), `png_to_rom.py` |
| `docs/` | diagrams (`docs/diagrams/`, generated draw.io), datasheets, photos, lessons learned, power plan |

`fpga/archive/` and the legacy `software/oscope_*` apps were removed in git 3772d10 ("Remove unused projects"); see [legacy IP](rtl/legacy_ip.md).
