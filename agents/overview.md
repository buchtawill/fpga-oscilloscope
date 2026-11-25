---
title: System Overview
area: overview
updated: 2026-11-25
sources: [README.md, docs/images/adc_block_diagram.JPG, board/schematic.pdf]
---
# System overview

Custom single-channel FPGA oscilloscope, board rev A (Eagle, 8 layers, fabbed 2023).

- **FPGA:** Xilinx Artix-7 XC7A50T-1FTG256, MicroBlaze soft CPU, see [MicroBlaze system](rtl/microblaze_system.md)
- **ADC:** AD9215BRUZ-65, 10-bit, 65 MSPS, see [ADC](pcb/adc_ad9215.md)
- **Memory:** DDR3, MT41J128M16 (x16, 2 Gb), see [DDR3 layout](pcb/ddr3_layout.md)
- **Front end:** relay attenuation + op-amp + single-to-diff driver, see [Analog front end](pcb/analog_front_end.md)
- **Outputs:** VGA-style video (ADV7125 DAC datasheet in sources), 4-digit 7-segment, UART (FT2232H)
- **Power:** ADP5052 multi-rail PMIC + LDOs, see [Power](pcb/power.md)

Signal flow: BNC → [front end](pcb/analog_front_end.md) → AD9215 → FPGA
[capture](rtl/adc_capture.md) → DDR3 → [video](rtl/video_pipeline.md). Full detail in
[Datapath](rtl/datapath.md).

## Repo map
| Path | What |
|---|---|
| `board/` | Eagle sources, fab outputs, analog sims, pinout |
| `fpga/` | Vivado projects (scripted), `ip_repo/` |
| `software/` | MicroBlaze/Vitis apps |
| `docs/` | lessons learned, photos, power plan |

> [!unverified] Video DAC part (ADV7125) and USB-UART (FT2232H) are inferred from the
> datasheets folder; confirm against the schematic.
