---
title: Datapath
area: rtl
updated: 2026-11-29
sources: [fpga/oscope_main/src/bd/system_bd.tcl, fpga/shared_ip/ad9215_capture/rtl/, fpga/archive/]
---
# Datapath

```
BNC → AFE relays/gain ← gain_ctl, k1k0, k_50ohm, k_acCplBar ─┐
   → AD9215 ──10b + OR @ 50 MHz (adc_clk_out B4)──► ad9215_capture ──AXIS 16b, TLAST/record──► axi_dma_adc (S2MM)
                                                     │ AXI-Lite 0x44A1_0000          │                 │
                                                     │ irq                           ▼                 ▼
                                                     └────────────► MicroBlaze V ◄── axi_smc_mem ──► MIG DDR3 (256 MB)
                                                                     │  axi_periph          ▲
                                                     UART, 7-seg, INTC                      │ MM2S
                                                     VGA (ADV7125) ◄─ vid_out ◄─ v_tc ◄─ axi_vdma_0 (1080p60)
```

| Stage | Where | Page |
|---|---|---|
| Analog conditioning | board | [Analog front end](../pcb/analog_front_end.md) |
| Sampling | AD9215, clock forwarded by the FPGA | [ADC](../pcb/adc_ad9215.md) |
| Capture: test source, decimation, trigger, ring, readout, AFE/PDWN control | `fpga/shared_ip/ad9215_capture` | [architecture](ad9215_capture_arch.md), [verification](ad9215_capture_verif.md) |
| Record into DDR | `axi_dma_adc` (simple mode, SW re-arms per record) | [MicroBlaze system](microblaze_system.md) |
| Processing, UI | MicroBlaze V software | [Vitis flow](../sw/vitis_flow.md) |
| Display | VDMA → v_tc / v_axi4s_vid_out → ADV7125 | [Video pipeline](video_pipeline.md) |

Clocks: ui_clk 87.504375 MHz (MIG, all AXI + aclk side of the capture IP), adc_clk 50 MHz
(`clk_wiz_adc`), 148.5 MHz pixel clock (`clk_wiz_vidout`); clock table in `fpga/oscope_main/README.md`.

What runs on hardware is in [Status](../status.md).

## History (2023 bring-up, `fpga/archive/`)
`oscope_periph_test` (RTL VGA/UART/7-seg) → `adc_bringup` (ADC float math) → `oscope_ddr_test`
(MicroBlaze + MIG) → `oscope_microblaze_base` → `oscope_microblaze_video(_tpg)` →
`oscope_mblaze_adcstream`. Details: [legacy IP](legacy_ip.md).
> [!unverified] The archived adcstream BD contains no AD9215_stream instance (HDL added as
> sources only, ILA present), so the ADC → DDR path was probably never complete before `oscope_main`.
