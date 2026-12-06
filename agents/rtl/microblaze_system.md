---
title: MicroBlaze System
area: rtl
updated: 2026-12-06 00:30 UTC
sources: [fpga/oscope_main/src/bd/system_bd.tcl, fpga/oscope_main/oscope_main_proj/oscope_main_proj.runs/impl_1/, fpga/archive/oscope_microblaze_video_tpg/src/bd/design_1/design_1.bd]
---
# MicroBlaze system (`design_1`)

`fpga/oscope_main`, Vivado 2024.1, source of truth `src/bd/system_bd.tcl` (last exported 2026-12-06 00:13 UTC: includes `axi_qspi_flash` + `axi_gpio_btn`, checked 2026-12-06 00:30 UTC).
All AXI runs on MIG `ui_clk` (87.504375 MHz) except the VDMA (148.5 MHz pixel clock, as of 2026-11-29 18:46 UTC).

| Cell | IP | Address / notes |
|---|---|---|
| `microblaze_0` | MicroBlaze V (`microblaze_riscv` 1.0), FPU, 8 KB D$ (write-through) / 4 KB I$ | one external interrupt input (see below) |
| `microblaze_0_local_memory` | LMB BRAM **64 KB** (was 16 KB until 2026-12-05 20:03 UTC; `system_bd.tcl` range 0x10000, checked 2026-12-05 23:25 UTC) | 0x0000_0000 (I + D); holds the app's hot data (`.lmb_bss`) and 16 KB stack, which fixed the VGA lock loss ([video pipeline](video_pipeline.md)) |
| `mdm_1` | `mdm_riscv` 1.0; **C_DBG_MEM_ACCESS 1** (`M_AXI` → `axi_smc_mem` S04, address space `mdm_1/Data` = DDR only); C_DBG_REG_ACCESS **0** (setting it removes JTAG debug, see [Build flow](build_flow.md); reverted 2026-11-30 04:53 UTC) | xsdb target `RISC-V` → `Hart #0` |
| `mig_7series_0` | MIG 7-series, see [DDR3](../pcb/ddr3_layout.md) | 0x8000_0000, 256 MB |
| `axi_smc_mem` | SmartConnect, S00 DC, S01 IC, S02 VDMA MM2S (148.5 MHz, aclk1), S03 DMA S2MM, S04 MDM debug memory access → MIG; NUM_CLKS 2 (2026-11-29 18:46 UTC) | |
| `axi_periph` | AXI Interconnect 2.1 (min area), M_AXI_DP → M00..M09 (NUM_MI 10, `system_bd.tcl`; was 8 until 2026-12-06) | |
| `axi_uartlite_0` | UART Lite 115200 | 0x4060_0000 |
| `axi_seven_seg_v1_0_0` | module ref `seven_seg`, see [custom IP](custom_ip.md) | 0x0001_0000 (4 KB; moved above the 64 KB LMB, `system_bd.tcl` line 1022, checked 2026-12-05 23:25 UTC) |
| `axi_intc_0` | AXI INTC 4.1, fed by `irq_concat` (In0 VDMA, In1 DMA S2MM, In2 ad9215, In3 UART) | 0x4120_0000 |
| `axi_vdma_0` | VDMA 6.3, MM2S only, all clocks 148.5 MHz, burst 8, 64-bit, line buffer 512 (reverted 2026-11-29 19:28 UTC; VDMA async=0); see [video pipeline](video_pipeline.md) | 0x44A0_0000 |
| `ad9215_capture_0` | module ref `ad9215_capture_wrapper`, see [architecture](ad9215_capture_arch.md) | 0x44A1_0000 (4 KB) |
| `axi_dma_adc` | AXI DMA 7.1, S2MM simple mode, 16-bit stream | 0x41E0_0000 |
| `clk_wiz_vidout` / `clk_wiz_adc` | MMCMs from `ui_addn_clk_1` (100 MHz): 148.5 MHz / 50 MHz | |
| `v_tc_0`, `v_axi4s_vid_out_0` | fixed 1080p timing + video out | |
| `rst_mig_7series_0_87M`, `rst_clk_wiz_0_148M` | resets for ui_clk / pixel clock | |
| `axi_gpio_vid` + `vid_dbg_concat` | vid_out status register (inputs only, 2 ch), see [video pipeline](video_pipeline.md) | 0x4000_0000 |
| `vid_blank_gate_0` | blanks pixels outside active video | |
| `trig_in_zero`, `xlconstant_0` | ties (no trigger pin; video clock enables) | |
| `dac_awg_0` | module ref `dac_awg_wrapper` (added 2026-12-05 20:52 UTC, `axi_periph` M07, NUM_MI 8), ui_clk; pins `dac_cs_n` G1, `dac_sck` G2, `dac_sdi` F4 (IOB); `s_axis` tied off (`dac_axis_tvalid_zero` / `dac_axis_tdata_zero`), `irq` and `sync` unconnected (user, 2026-12-05). See [DAC AWG](dac_awg_arch.md) | 0x44A2_0000 (4 KB) |
| `axi_qspi_flash` | AXI Quad SPI 3.2 on `axi_periph` M08 (QSPI boot, [qspi_boot](../sw/qspi_boot.md)): quad, Spansion, FIFO 256, 1 SS, SCK ratio 4 (~21.9 MHz from ui_clk), internal STARTUPE2 (`C_USE_STARTUP 1`), AXI4-Lite, XIP off, irq unconnected; external port `qspi_flash` (`qspi_flash_io0..3_io`, `qspi_flash_ss_io[0:0]`) to U4 ([pinout](../pcb/fpga_pinout.md)). Added 2026-12-06 00:40 UTC, HW-validated 2026-12-06 (user) | 0x44A3_0000 (64 KB) |
| `axi_gpio_btn` | AXI GPIO on `axi_periph` M09, dual channel, all inputs: ch1 2 bit = port `btn_tri_i[1:0]` (BTN0 D5, BTN1 D6, active high), ch2 1 bit = `mig_7series_0/init_calib_complete` (DATA 0x0, DATA2 0x8). No interrupt. Added 2026-12-06 00:40 UTC, HW-validated 2026-12-06 (user) | 0x4001_0000 (64 KB) |

Software: [Vitis flow](../sw/vitis_flow.md). Build: [build flow](build_flow.md).
2023 archived projects used MicroBlaze classic 11.0 + one SmartConnect ([legacy IP](legacy_ip.md)).

## Resource budget (routed oscope_main, 2026-11-26, before any ADC/DMA IP)
From `report_utilization -hierarchical` on `impl_1/design_1_wrapper_routed.dcp`:
- XC7A50T: 75 RAMB36 total (2,700 Kb). Used 11.5, free 63.5.
- MicroBlaze V: 5 RAMB36 (8 KB D-cache + 4 KB I-cache) + 4 RAMB36 LMB (16 KB; 16 RAMB36 now with the 64 KB LMB) = 9 at that time. 6 DSPs (FPU on).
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
- (**Reverted 2026-11-29 18:46 UTC**: this starved 1080p60, see [video pipeline](video_pipeline.md); the whole VDMA is now on 148.5 MHz.) VDMA `m_axi_mm2s_aclk` moved to ui_clk; `m_axis_mm2s_aclk` stays 148.5 MHz. Validate sets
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
Added by `add_ad9215_capture.tcl` (one-shot BD script, deleted after export; result in `src/bd/system_bd.tcl`, see [BD Tcl editing](bd_tcl_editing.md)). See [ad9215_capture architecture](ad9215_capture_arch.md).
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
Routed (2026-11-29 18:55 UTC, + waveform gen, video debug GPIO, stream monitor, VDMA on 148.5 MHz): WNS +0.180 ns,
20,386 LUT (62.5%), 38.5 BRAM tiles.
Routed (2026-12-06, with `axi_qspi_flash` + `axi_gpio_btn`; compressed bitstream 1.62 MiB): WNS / LUT numbers **not recorded in the wiki** (re-read `impl_1` reports if needed).
Routed (2026-12-05 21:33 UTC, main after the dac-awg merge: LMB 64 KB + `dac_awg_0`): WNS +0.257 ns, WHS +0.013 ns,
22,668 LUT (69.5%), 51 BRAM tiles, 14 IOB FFs. Earlier dac-awg-only build (2026-12-05 21:10 UTC, LMB 16 KB): WNS +0.271 ns, WHS +0.022 ns, 22,698 LUT (69.6%),
24,962 FF, 39 BRAM tiles; DAC pins in IOB flops (14 IOB FFs total). Exercised by the HW-validated runs of 2026-12-05 (user).
Routed (2026-11-29 19:28 UTC, cleanup build: VDMA burst 8/64-bit/512 on 148.5 MHz, stream monitor + its 2 GPIOs removed, `axi_periph` NUM_MI 7, vid status GPIO + blank gate kept): WNS +0.549 ns, WHS +0.010 ns, 19,907 LUT (61.1%), 30 BRAM tiles (29 RAMB36 + 2 RAMB18). Pending hardware validation.
> [!unverified] `report_cdc` not reviewed for the new adc_clk crossings in the full design.

## AXI DMA S2MM buffering (from Vivado 2024.1 `axi_dma_v7_1` / `axi_datamover_v5_1` source)
Store-and-forward FIFO depth = next power of 2 of (addr pipe depth 4 + 2) x max burst beats:
burst 16 gives 128 beats, burst 256 gives 2048 beats. It only smooths AXI write latency. In
simple (direct register) mode TREADY stays low between transfers until SW programs the next
LENGTH, so it cannot absorb a non-stoppable ADC stream across transfers.

Routed (2026-11-30 04:29 UTC, + MDM debug memory/register access): WNS +0.190 ns, WHS +0.012 ns, 20,951 LUT (64.3%), 30 BRAM tiles.

Routed (2026-11-30 05:00 UTC, MDM: debug memory access ON, register access OFF, BSCANE2 = 1): WNS +0.312 ns, 21,849 LUT (67.0%), 30 BRAM tiles.

Routed (2026-11-30 05:20 UTC, VDMA burst 256 + 128-bit memory side, line buffer 512, stream 24-bit; for DDR contention from CPU drawing): WNS +0.116 ns, 21,971 LUT (67.4%), 37 BRAM tiles (+7: datamover FIFO for long bursts, not the line buffer).
