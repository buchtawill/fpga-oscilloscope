---
title: Custom IP
area: rtl
updated: 2026-12-05 23:30 UTC
sources: [fpga/shared_ip/, fpga/oscope_main/oscope_top_project.tcl, fpga/oscope_main/src/bd/system_bd.tcl]
---
# Custom IP (`fpga/shared_ip/<ip>/{rtl,verif,Makefile}`)

All hand-written reusable RTL lives here; projects hold only project-specific files. Cores used
in the BD are **module references** (Verilog-2001 top wrapper; interface attributes on ports).
`oscope_top_project.tcl` adds `common`, `seven_seg`, `video_util`, `adc_capture`, `afe_ctl` (`rtl/*.v|*.sv`)
plus `ad9215_capture` (`rtl/*.v|*.sv|*.mem` and the generated `rdl/out` regblock).

| IP | In `oscope_main` BD | What | Tests |
|---|---|---|---|
| `ad9215_capture` | `ad9215_capture_0` @ 0x44A1_0000 | AD9215 front-end controller: test source + waveform generator, decimation, trigger, BRAM ring, AXIS record readout, AFE relays/PDWN, PeakRDL regs | `make regress` 25/25; see [verification](ad9215_capture_verif.md), [architecture](ad9215_capture_arch.md) |
| `seven_seg` | `axi_seven_seg_v1_0_0` @ 0x0001_0000 (since the 64 KB LMB, checked 2026-12-05 23:25 UTC) | AXI 4-digit 7-seg: reg0[15:0] = 4 hex digits (bits 15:12 leftmost) | none |
| `video_util` (`axis_stream_mon.v`) | **not instantiated** (removed from the BD 2026-11-29 19:22 UTC; kept for reuse) | monitor-mode AXIS tap: frame shape, starve and backpressure counters |
| `video_util` (`vid_blank_gate.v`) | `vid_blank_gate_0` (added 2026-11-29 18:10 UTC) | combinational gate: `vid_out_color` = 0 outside `vid_active_video` (ADV7125 ~BLANK tied high) | none |
| `dac_awg` | `dac_awg_0` @ 0x44A2_0000 (added 2026-12-05, HW-validated by the user 2026-12-05) | LTC2630 AWG: pacer, DDS wavetable, AXIS stream in, gain/offset, PeakRDL regs; uses `common/spi_master` | `make regress` passing; see [verification](dac_awg_verif.md), [architecture](dac_awg_arch.md) |
| `common/rtl/axil_slave.v` | (via users) | minimal AXI4-Lite slave → register strobes | via users |
| `common/rtl/spi_master.sv` | (via `dac_awg`; added to `oscope_main` sources by the `common/rtl/*.sv` glob, unused there) | generic SPI master: 4 modes, 1..MAX_BITS, SCK divider, CS gap, MISO | `dac_awg` `make sim TB=tb_spi_master` |
| `adc_capture`, `afe_ctl` | **no** (still added as sources) | legacy, superseded by `ad9215_capture`; see [legacy IP](legacy_ip.md) | `adc_capture`: `make sim` PASS (2026-11-27) |

Module-reference pitfalls (see [Build flow](build_flow.md) known issues): interface params are
cached under `oscope_main_proj.gen/.../mref/`; don't hardcode `FREQ_HZ`; `.mem` files must be
in the project for `$readmemh`.

See [Datapath](datapath.md), [MicroBlaze system](microblaze_system.md).
