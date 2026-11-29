---
title: Project status
area: overview
updated: 2026-11-29 19:28 UTC
sources: [agents/log.md, fpga/oscope_main/, software/oscope_main/, fpga/shared_ip/ad9215_capture/]
---
# Project status (keep current: update whenever something is verified, breaks, or is decided)

Build machine: Linux (Vivado/Vitis 2024.1 under `/tools/Xilinx`), JTAG + UART over the board's
FT2232H (`/dev/ttyUSB0` JTAG, `/dev/ttyUSB1` UART 115200). Flows: [Build flow](rtl/build_flow.md),
[Vitis flow](sw/vitis_flow.md). Overview: [System overview](overview.md).

## Verified on hardware
| What | As of | Evidence |
|---|---|---|
| FT2232H USB enumeration, JTAG chain (xc7a50t), MicroBlaze V debug (`Hart #0`) | 2026-11-27 22:32 UTC | [errata](pcb/errata.md) bring-up notes |
| `oscope_main` bitstream programs over JTAG; UART output | 2026-11-27 22:35 UTC | `ddr_test` log |
| DDR3 / MIG: data bus, address bus, byte lanes, full 256 MB x2 patterns, 0 errors | 2026-11-27 22:38 UTC | `ddr_test` RESULT PASS, ~3 min |
| VDMA MM2S streams a 1080p frame from DDR without error | 2026-11-27 (time not recorded) | `color_bars`: MM2S SR 0x00011000 |
| **1080p60 VGA output**: VDMA → vid_out locked, hsync/vsync, 1920x1080 frames, 0 starve; colour bars correct (24 bpp, memory B,G,R) | 2026-11-29 18:55 UTC | `color_bars` debug log; user confirmed. See [Video pipeline](rtl/video_pipeline.md) |

## Built, simulated or synthesized, not yet on hardware
- `ad9215_capture` with the waveform generator (patterns 8 square+duty, 9 triangle, 10 table
  sine): regress 25/25 (as of 2026-11-27, time not recorded), in the bitstream built
  2026-11-27 23:45 UTC (WNS +0.190 ns, 19.6k LUT / 29 BRAM).
  See [architecture](rtl/ad9215_capture_arch.md), [verification](rtl/ad9215_capture_verif.md).
- AXI DMA S2MM record path, ADC clock (B4) / PDWN (A4), AFE relay outputs: in the BD, no SW yet
  (as of 2026-11-29 17:34 UTC).
- The board ran the 2026-11-29 18:51 UTC bitstream (VDMA on 148.5 MHz + debug hooks + waveform
  generator; superseded by the cleanup build above) for the VGA fix; the waveform generator itself is still untested on hardware.

- **Hardware cleanup build (2026-11-29 19:28 UTC), pending hardware validation by the user:** VDMA reverted to burst 8 /
  64-bit / line buffer 512 (all clocks 148.5 MHz), stream monitor + `axi_gpio_mon0/1` removed, vid_out
  status GPIO (`axi_gpio_vid`), FIFO 1024 and blank gate kept. Routed WNS +0.549 ns, WHS +0.010 ns, 19,907 LUT,
  30 BRAM tiles. `color_bars` rebuilt (no stream-monitor reads). First step: `make run APP=color_bars`,
  expect vid_out locked=1 and picture OK.

## Open issues
- `report_cdc` not reviewed for the adc_clk crossings in the full design (as of 2026-11-29 17:34 UTC).
- ADC/AFE I/O timing unconstrained (ok at 50 MSPS by margin).
- `K_50OHM_ON` polarity vs schematic unverified.

## Next steps
1. Capture app: program `ad9215_capture` (test-source patterns first, then the ADC), arm
   `axi_dma_adc`, check records in DDR (header/samples/trailer, `rdl/out/ad9215_capture_regs.h`).
2. Draw captured records on the display.
3. Decide: retire legacy test patterns 4-6? delete `fpga/archive` (+ legacy `software/oscope_*`)?

## Pending decisions (owner: user, as of 2026-11-29 17:34 UTC)
- Legacy test patterns 4-6 (redundant with 8-10; ~100 LUT).
- Deleting `fpga/archive` and the legacy software apps (all in git; tag before deleting).
