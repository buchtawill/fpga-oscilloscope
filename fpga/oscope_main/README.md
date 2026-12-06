# oscope_main

The oscilloscope FPGA design: MicroBlaze V + DDR3 (MIG) + 1080p60 VGA out (VDMA) + ADC capture
(`ad9215_capture` + AXI DMA) + AWG (`dac_awg`) + QSPI boot flash. Part `xc7a50tftg256-1`,
Vivado 2024.1.

![FPGA block design](../../docs/diagrams/02_fpga_block_design.png)

```
AD9215 ─► ad9215_capture ──AXIS 16b records──► axi_dma_adc (S2MM) ──┐
  AFE relays ◄─┘  │ AXI-Lite                                         ▼
                  ▼                                       axi_smc_mem ◄──► MIG DDR3 (256 MB)
LTC2630 ◄─ dac_awg ◄── MicroBlaze V (64 KB LMB) ◄────────────►  │
            (SPI)        │ axi_periph                              ▼
                         ├─ UART, 7-seg, INTC        VGA ◄─ vid_out ◄─ VTC ◄─ axi_vdma (MM2S)
                         └─ axi_qspi_flash (U4), axi_gpio_btn, axi_gpio_vid
```

## Build

| Linux | Windows | |
|---|---|---|
| `make proj` | `build.bat proj` | recreate `oscope_main_proj/` (deletes the old one: `make bdtcl` first if you edited the BD) |
| `make gui` | `build.bat gui` | open in Vivado |
| `make build` | `build.bat build` | synth + route, timing/utilization reports |
| `make bitstream` | `build.bat bitstream` | `.bit` + `.xsa` (the XSA is what `software/oscope_main` builds from) |
| `make bdtcl` | `build.bat bdtcl` | export the BD to `src/bd/system_bd.tcl` |

Vivado logs go to `logs/<target>.log`. Builds run under the memory cap in
`tools/vivado_limited.sh` (see the [top-level README](../../README.md#memory-limit-for-vivado-builds)).

`make proj` first runs `make regs` in `../shared_ip/ad9215_capture` and `../shared_ip/dac_awg`
(SystemRDL → register RTL), then `oscope_top_project.tcl` (a `write_project_tcl` export, edited
to be repo-relative) creates the project: shared RTL from `../shared_ip/<ip>/rtl` first (so the
block design's module references resolve), then the block design from `src/bd/system_bd.tcl`,
then `src/constraints/*.xdc`.

### Editing the block design

The block design source of truth is `src/bd/system_bd.tcl`. Edit the BD in
`oscope_main_proj/` (GUI or Tcl), build through bitstream, then `make bdtcl` and commit
`system_bd.tcl`. `make proj` and `make clean` delete the project, so export first. Notes and
pitfalls: [`agents/rtl/build_flow.md`](../../agents/rtl/build_flow.md),
[`agents/rtl/bd_tcl_editing.md`](../../agents/rtl/bd_tcl_editing.md).

The MIG config is `src/bd/mig_b.prj`. MIG keeps `mig_a.prj`/`mig_b.prj` as alternating save
slots; `XML_INPUT_FILE` picks the live one.

## Address map

| Cell | IP | Base | Size |
|---|---|---|---|
| `microblaze_0_local_memory` | LMB BRAM (bootloader / hot data + stack) | `0x0000_0000` | 64 KB |
| `axi_seven_seg_v1_0_0` | `seven_seg` (module ref) | `0x0001_0000` | 4 KB |
| `axi_gpio_vid` | vid_out status (inputs) | `0x4000_0000` | |
| `axi_gpio_btn` | ch1 BTN0/BTN1, ch2 MIG `init_calib_complete` | `0x4001_0000` | 64 KB |
| `axi_uartlite_0` | UART Lite, 115200 | `0x4060_0000` | |
| `axi_intc_0` | interrupts: VDMA, DMA S2MM, ad9215_capture, UART | `0x4120_0000` | |
| `axi_dma_adc` | AXI DMA, S2MM simple mode, 16-bit stream | `0x41E0_0000` | |
| `axi_vdma_0` | VDMA, MM2S only | `0x44A0_0000` | |
| `ad9215_capture_0` | `ad9215_capture_wrapper` (module ref, DEPTH_LOG2 15) | `0x44A1_0000` | 4 KB |
| `dac_awg_0` | `dac_awg_wrapper` (module ref) | `0x44A2_0000` | 4 KB |
| `axi_qspi_flash` | AXI Quad SPI → S25FL128L (boot flash) | `0x44A3_0000` | 64 KB |
| `mig_7series_0` | DDR3 MT41J128M16 | `0x8000_0000` | 256 MB |

Source: `src/bd/system_bd.tcl` (`assign_bd_address`). Full cell list:
[`agents/rtl/microblaze_system.md`](../../agents/rtl/microblaze_system.md); flash and CPU
memory map diagram: [`docs/diagrams/05_memory_map.png`](../../docs/diagrams/05_memory_map.png).

## Register maps

The capture and AWG registers are defined in SystemRDL. The generated register RTL and C
headers (`rdl/out/`, not committed) come from:

- `../shared_ip/ad9215_capture/rdl/ad9215_capture.rdl`, described in
  [`agents/rtl/ad9215_capture_arch.md`](../../agents/rtl/ad9215_capture_arch.md)
- `../shared_ip/dac_awg/rdl/dac_awg.rdl`, described in
  [`agents/rtl/dac_awg_arch.md`](../../agents/rtl/dac_awg_arch.md)

Software gets the C headers copied in by `software/oscope_main/scripts/vitis_common.py`.

## Clocks

| Clock | Source | Used by |
|---|---|---|
| 100 MHz `clk100` (N14) | oscillator | MIG `sys_clk_i` |
| 87.5 MHz `ui_clk` | MIG | MicroBlaze V, all AXI, DMA, `ad9215_capture` / `dac_awg` AXI side, QSPI |
| 200 MHz `ui_addn_clk_0` | MIG | MIG `clk_ref_i` (IDELAYCTRL) |
| 100 MHz `ui_addn_clk_1` | MIG | `clk_wiz_vidout`, `clk_wiz_adc`, 7-seg |
| 148.5 MHz | `clk_wiz_vidout` | VTC, vid_out, VDMA MM2S (1080p60) |
| 50 MHz | `clk_wiz_adc` | ADC sampling (`adc_clk`, forwarded on `adc_clk_out`) |

## Top-level ports (must match `src/constraints/oscope_main.xdc`)

| Group | Ports |
|---|---|
| Clock / reset | `clk100`, `rst` (active low) |
| DDR3 | `DDR3_0` |
| UART | `uart_rxd`, `uart_txd` |
| 7-seg, buttons | `seg[6:0]`, `an[3:0]`, `btn_tri_i[1:0]` |
| VGA | `vga_clk`, `vid_out_color[23:0]`, `vid_out_hsync`, `vid_out_vsync` |
| ADC | `adc_data[9:0]`, `adc_or`, `adc_clk_out`, `adc_pdwn` |
| Analog front end | `gain_ctl[1:0]`, `k1k0[1:0]`, `k_50ohm`, `k_acCplBar` |
| DAC (LTC2630) | `dac_cs_n`, `dac_sck`, `dac_sdi` |
| QSPI flash | `qspi_flash_io0_io` .. `qspi_flash_io3_io`, `qspi_flash_ss_io` |

Timing constraints are in `src/constraints/timing.xdc`.

## Open items

- ADC / AFE I/O timing is unconstrained. That is fine at 50 MS/s; above about 70-80 MS/s the
  capture edge needs I/O constraints plus a phase shift or IDELAY.
- `report_cdc` has not been reviewed for the `adc_clk` crossings in the full design.
- The legacy `adc_capture` and `afe_ctl` sources are still added to the project
  (`oscope_top_project.tcl`) but are not instantiated in the block design.

Current status and next steps: [`agents/status.md`](../../agents/status.md).
