---
title: Custom IP
area: rtl
updated: 2026-11-25
sources: [fpga/ip_repo/]
---
# Custom IP (`fpga/ip_repo`)

| IP | Interfaces | Status |
|---|---|---|
| `AD9215_stream_1_0` | AXI-Lite slave + AXI-Stream master (32-bit) | M00_AXIS is still the Vivado template counter FSM (IDLE/INIT_COUNTER/SEND_STREAM); ADC hookup incomplete |
| `adc_ctl_1_0`, `adc_ctl_2_0` | AXI-Lite | ADC control registers |
| `axi_seven_seg_1_0` | AXI-Lite | used as a module reference in all MicroBlaze BDs |
| `seven_seg_8segs_1_0` | AXI-Lite | variant |

Editing: package edits via Vivado "Edit in IP Packager"; copies of the seven-seg and
AD9215 HDL also live in each project's `src/hdl/` (module refs). Keep them in sync.

Used by [MicroBlaze system](microblaze_system.md) and [Datapath](datapath.md).
