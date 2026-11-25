---
title: MicroBlaze System
area: rtl
updated: 2026-11-25
sources: [fpga/archive/oscope_microblaze_video_tpg/src/bd/design_1/design_1.bd, fpga/archive/oscope_mblaze_adcstream/src/bd/design_1/design_1.bd]
---
# MicroBlaze system (`design_1`)

Common BD cells (2023.1 versions):
| Cell | IP |
|---|---|
| `microblaze_0` | microblaze 11.0 + local LMB BRAM |
| `mdm_1` | debug module 3.2 |
| `mig_7series_0` | MIG 4.2, see [DDR3](../pcb/ddr3_layout.md) |
| `axi_smc` | SmartConnect 1.0 |
| `axi_uartlite_0` | UART |
| `axi_seven_seg_v1_0_0` | **module reference** (HDL in `src/hdl/`), see [custom IP](custom_ip.md) |
| `rst_mig_7series_0_87M` | reset synced to MIG UI clock |

Video projects add the [video pipeline](video_pipeline.md); `adcstream` adds an ILA.
Software for each lives in `software/` (rebuild platforms from new `.xsa`).
Build: [build flow](build_flow.md).
