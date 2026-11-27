---
title: MicroBlaze System
area: rtl
updated: 2026-11-27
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

## Resource budget (routed oscope_main, 2026-11-26, before any ADC/DMA IP)
From `report_utilization -hierarchical` on `impl_1/design_1_wrapper_routed.dcp`:
- XC7A50T: 75 RAMB36 total (2,700 Kb). Used 11.5, free 63.5.
- MicroBlaze V: 5 RAMB36 (8 KB D-cache + 4 KB I-cache) + 4 RAMB36 LMB (16 KB) = 9. 6 DSPs (FPU on).
- VDMA (MM2S, 24-bit): 2 RAMB36 + 1 RAMB18. MIG, SmartConnect, VTC: 0.
- LUTs 22.6k / 32.6k (69%), so the remaining fabric is the tighter budget, not BRAM.

LUTs by block (`report_utilization -hierarchical_depth 3`, same checkpoint):
| Block | LUTs | Share |
|---|---|---|
| `axi_smc` (SmartConnect, 4 SI x 5 MI, 2 clocks) | 10,869 (2,106 LUTRAM) | 48% |
| `microblaze_0` (MicroBlaze V, FPU) | 5,721 | 25% |
| `mig_7series_0` | 4,346 | 19% |
| `axi_vdma_0` | 1,092 | 5% |
| everything else (mdm, video out, VTC, uart, intc, 7-seg, resets, LMB) | about 600 | 3% |

### Interconnect split (2026-11-26, in `oscope_main_proj` BD; not yet exported to `src/bd`)
`axi_smc` (one 4x5 crossbar mixing memory + AXI-Lite peripherals, plus a 148.5 MHz crossing)
replaced by:
- `axi_smc_mem`: SmartConnect, S = DC, IC, VDMA MM2S; M = MIG; ui_clk only.
- `axi_periph`: AXI Interconnect 2.1, STRATEGY=1 (min area), M_AXI_DP to uart, seven_seg,
  VDMA S_AXI_LITE, intc. All AXI-Lite on one clock, so it reduces to a SASD crossbar: 123 LUTs.
- VDMA `m_axi_mm2s_aclk` moved to ui_clk; `m_axis_mm2s_aclk` stays 148.5 MHz. Validate sets
  VDMA async mode itself (`c_prmry_is_aclk_async` is read-only). The old BD ran VDMA in sync
  mode across async clocks (likely unsafe).
- Addresses unchanged. Instruction-side peripheral segments removed (IC has no path to them).

| | LUTs | FFs | WNS (ui_clk) | WHS |
|---|---|---|---|---|
| before | 22,636 (69%) | 23,074 | 0.301 | 0.006 |
| after | 15,680 (48%) | 15,556 | 0.183 | 0.012 |

`axi_smc_mem` 3,814 LUTs. Worst path now inside MicroBlaze (decode to operand select, 12 levels).
New CDC-13 Critical (1 endpoint, 148.5 MHz to ui_clk) is inside VDMA's own async line-buffer FIFO
reset logic, IP-constrained false path.
> [!unverified] CDC-13 judged benign, not waived yet.

## ADC capture integration (2026-11-27, exported to `src/bd/system_bd.tcl`)
Added by `fpga/oscope_main/add_ad9215_capture.tcl`. See [ad9215_capture architecture](ad9215_capture_arch.md).
| Cell | Config | Address |
|---|---|---|
| `ad9215_capture_0` | module ref `ad9215_capture_wrapper` (DEPTH_LOG2 15), aclk = ui_clk, adc_clk 50 MHz | 0x44A1_0000 (4 KB) |
| `axi_dma_adc` | AXI DMA 7.1, S2MM only, no SG, 16-bit stream, length width 23, burst 16; writes via `axi_smc_mem/S03` | 0x41E0_0000 |
| `clk_wiz_adc` | MMCM, 100 MHz `ui_addn_clk_1` in, 50 MHz out (locked unused) | |
| `irq_concat` | In0 VDMA mm2s, In1 DMA s2mm, In2 ad9215 irq, In3 UART -> `axi_intc_0/intr` | |
| `trig_in_zero` | ties `trig_in` low (no trigger pin on rev A) | |
`axi_periph` NUM_MI 6 (M04 DMA lite, M05 capture). Pins: `adc_clk_out` B4, `adc_pdwn` A4 (schematic-checked).

MicroBlaze V has one external interrupt input (`Interrupt`; `Interrupt_Address`/`Ack` only in
FAST mode, `C_USE_INTERRUPT=2`), so several sources need `axi_intc`. Currently NORMAL (1).

Routed (2026-11-27): WNS +0.193 ns, WHS +0.025 ns, 19,480 LUT (60%), 20,798 FF, 28.5 RAMB36, 7 DSP.
> [!unverified] `report_cdc` not reviewed for the new adc_clk crossings in the full design.

## AXI DMA S2MM buffering (from Vivado 2024.1 `axi_dma_v7_1` / `axi_datamover_v5_1` source)
Store-and-forward FIFO depth = next power of 2 of (addr pipe depth 4 + 2) x max burst beats:
burst 16 gives 128 beats, burst 256 gives 2048 beats. It only smooths AXI write latency. In
simple (direct register) mode TREADY stays low between transfers until SW programs the next
LENGTH, so it cannot absorb a non-stoppable ADC stream across transfers.
