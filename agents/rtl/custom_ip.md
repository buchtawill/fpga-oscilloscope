---
title: Custom IP
area: rtl
updated: 2026-11-25
sources: [fpga/shared_ip/, fpga/archive/ip_repo/]
---
# Custom IP

## `fpga/shared_ip/<ip>/{rtl,verif,Makefile}` (current)
All hand-written reusable RTL lives here; projects hold only project-specific files.
`make sim` in an IP dir runs its `verif/` testbench with xsim.

| IP | What | Tests |
|---|---|---|
| `common/rtl/axil_slave.v` | minimal AXI4-Lite slave → reg strobes | via users |
| `adc_capture` | AD9215 → async FIFO → AXIS frames (16b) for AXI DMA; ODDR clock forward | `tb_adc_capture.sv` |
| `afe_ctl` | relay / gain register (manual only) | none yet |
| `seven_seg` | AXI seven-seg (from archive IP) | none |

Register maps: `fpga/oscope_main/README.md`. Module refs need Verilog-2001 tops
(`adc_capture_wrapper.v`).

> [!unverified] None of the shared_ip RTL has been compiled or simulated yet (no
> simulator in WSL). Record the first `make sim` result here.

## `fpga/archive/ip_repo/` (legacy packaged IP)
`AD9215_stream_1_0` (M00_AXIS is still the Vivado template), `adc_ctl_1_0/2_0`,
`axi_seven_seg_1_0`, `seven_seg_8segs_1_0`. Used only by archived projects.

See [Datapath](datapath.md), [MicroBlaze system](microblaze_system.md).
