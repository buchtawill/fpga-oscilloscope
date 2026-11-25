---
title: Datapath
area: rtl
updated: 2026-11-25
sources: [fpga/, docs/images/adc_block_diagram.JPG]
---
# Datapath

```
BNC → AFE → AD9215 ──10b+OR──► capture/attenuation ctl ──► (AXI-Stream) ──► DDR3 (MIG)
                                    │ relay ctl                                 │
                                    ▼                                           ▼
                                  relays                         VDMA → AXI4S-to-video → VGA DAC
                                                                 MicroBlaze (control, UART, 7-seg)
```

| Stage | Where | Page |
|---|---|---|
| Analog conditioning | board | [Analog front end](../pcb/analog_front_end.md) |
| Sampling | AD9215 | [ADC](../pcb/adc_ad9215.md) |
| Capture, auto-range, voltage math | `fpga/archive/adc_bringup/src/hdl` | [ADC capture](adc_capture.md) |
| Streaming into the SoC | `ip_repo/AD9215_stream_1_0`, `adc_ctl_*` | [Custom IP](custom_ip.md) |
| Buffering | MIG DDR3 | [MicroBlaze system](microblaze_system.md), [DDR3](../pcb/ddr3_layout.md) |
| Display | VTC/TPG/VDMA | [Video pipeline](video_pipeline.md) |

## Status by project (inferred from project history)
1. `oscope_periph_test`: RTL-only VGA/UART/7-seg (no CPU)
2. `adc_bringup`: ADC math standalone + testbenches
3. `oscope_ddr_test`: MicroBlaze + MIG bring-up
4. `oscope_microblaze_base`: + UART + 7-seg
5. `oscope_microblaze_video(_tpg)`: + video
6. `oscope_mblaze_adcstream`: + AD9215 stream (latest)

## Unified design (`fpga/oscope_main`)
AD9215 → `adc_capture` (AXIS 16b) → AXI DMA S2MM → DDR3; VDMA MM2S → vid_out → VGA;
`afe_ctl` drives relays. Details in `fpga/oscope_main/README.md`.

> [!unverified] archived `oscope_mblaze_adcstream`'s BD contains no AD9215_stream instance (the
> HDL is added as sources only, ILA present). The ADC → DDR path may not be complete.
