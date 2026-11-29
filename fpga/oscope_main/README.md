# oscope_main

Unified oscilloscope design: MicroBlaze + DDR3 (MIG) + VGA out (VDMA) + ADC capture
(AXI DMA) + analog front end control. Part `xc7a50tftg256-1`, Vivado 2024.1.

```
AD9215 ─► adc_capture ──AXIS 16b──► AXI DMA (S2MM) ──┐
             │ AXI-Lite                               ▼
afe_ctl ◄── MicroBlaze ◄──── SmartConnect ◄────► MIG DDR3 (256 MB)
 relays       │                                       │
           UART, 7-seg, INTC      VGA ◄─ vid_out ◄─ VTC ◄─ VDMA (MM2S)
```

## Build

| Linux | Windows | |
|---|---|---|
| `make proj` | `build.bat proj` | recreate `oscope_main_proj/` |
| `make gui` | `build.bat gui` | open in Vivado |
| `make build` | `build.bat build` | synth + route, timing/utilization report |
| `make bitstream` | `build.bat bitstream` | `.bit` + `.xsa` |
| `make bdtcl` | `build.bat bdtcl` | export BD to `src/bd/system_bd.tcl` |

`oscope_top_project.tcl` (a `write_project_tcl` export, edited to be repo-relative)
creates the project: shared RTL from `../shared_ip/<ip>/rtl` first (so module references
resolve), then the block design from `src/bd/system_bd.tcl`, then `src/constraints/*.xdc`. Unit tests: `cd ../shared_ip/adc_capture && make sim`.

## Creating the block design (one-time)

> **Done (2026-11-27).** `src/bd/system_bd.tcl` now includes `ad9215_capture` + AXI DMA
> (added 2026-11-27 by a one-shot Tcl script, since deleted; see `agents/rtl/bd_tcl_editing.md`). The steps below describe the original plan; `adc_capture`
> and `afe_ctl` were superseded by `ad9215_capture`.

`src/bd/system_bd.tcl` currently holds the base design from `oscope_microblaze_video`. To make it:

1. `cd ../archive && build.bat project oscope_microblaze_video` (or `make project PROJ=...`).
   Let Vivado 2024.1 upgrade the IP, then open the project.
2. **File → Project → Save As** isn't needed; just edit the BD:
   - delete the old `axi_seven_seg` module-ref cell and re-add it from `seven_seg/rtl`
     (add `../shared_ip/*/rtl/*.v` as sources first),
   - add `axi_dma` (S2MM only, no SG, stream width 16, buffer length width 23),
   - add module refs `adc_capture_wrapper` and `afe_ctl`, both on `ui_clk` / peripheral reset,
   - add `clk_wiz_adc` (100 MHz in from `ui_addn_clk_1`, 50 MHz out) → `adc_capture/adc_clk`,
   - `adc_capture/m_axis` → `axi_dma/S_AXIS_S2MM`; `axi_dma/M_AXI_S2MM` → SmartConnect,
   - `xlconcat` interrupts (vdma, dma s2mm, uart) → `axi_intc`,
   - make the ports external with the names below, then **Assign Addresses**, **Validate**.
3. In the Tcl console: `write_bd_tcl -force <repo>/fpga/oscope_main/src/bd/system_bd.tcl`
4. `make proj` here. Commit `system_bd.tcl`.

The MIG config is `src/bd/mig_b.prj` (from `oscope_microblaze_video`). MIG keeps
`mig_a.prj`/`mig_b.prj` as alternating save slots; `XML_INPUT_FILE` picks the live one.
The only difference is the extra UI clocks: a = 200/50/100 MHz, b = 200/100 MHz. If the exported
script writes its own copy of the MIG file via `write_mig_file_*`, this file is reference only.

### Top-level port names (must match `src/constraints/oscope_main.xdc`)
`clk100`, `rst` (active low), `DDR3_0`, `uart_rxd/uart_txd` (`uart` interface),
`seg[6:0]`, `an[3:0]`, `vga_clk`, `vid_out_color[23:0]`, `vid_out_hsync`, `vid_out_vsync`,
`adc_data[9:0]`, `adc_or`, `adc_clk_out`, `gain_ctl[1:0]`, `k1k0[1:0]`, `k_50ohm`, `k_acCplBar`.

## Clocks
| Clock | Source | Used by |
|---|---|---|
| 100 MHz `clk100` (N14) | oscillator | MIG `sys_clk_i` |
| ~87.5 MHz `ui_clk` | MIG | MicroBlaze, AXI, DMA, adc_capture/afe_ctl AXI side |
| 200 MHz `ui_addn_clk_0` | MIG | MIG `clk_ref_i` (IDELAYCTRL) |
| 100 MHz `ui_addn_clk_1` | MIG | clk_wiz_vidout, clk_wiz_adc, 7-seg |
| 148.5 MHz | clk_wiz_vidout | VTC, vid_out, VDMA MM2S (1080p60) |
| 50 MHz | clk_wiz_adc | ADC sampling (AD9215-65 max 65 MSPS) |

## Register maps
**adc_capture** (`shared_ip/adc_capture/rtl/adc_capture.v`)
| Off | Name | Bits |
|---|---|---|
| 0x00 | CTRL | [0] START, [1] ABORT (write-only pulses) |
| 0x04 | FRAME_LEN | samples per frame (≥2), writable when idle |
| 0x08 | STATUS | [0] BUSY, [1] OVERFLOW (W1C), [2] ADC_OR seen (W1C) |
| 0x0C | LAST | last streamed sample |
| 0x10 | ID | `0xADC00001` |

Sample word: `{or, 5'b0, data[9:0]}`. Software: arm DMA S2MM for `FRAME_LEN*2` bytes, then START.

**afe_ctl** (`shared_ip/afe_ctl/rtl/afe_ctl.v`)
| Off | Name | Bits |
|---|---|---|
| 0x00 | RELAY | [1:0] GAIN_CTL, [3:2] K1K0, [4] K_50OHM, [5] K_ACCPL_N |
| 0x04 | ID | `0xAFE00001` |

## TODO
- ADC sample-clock pin (`adc_clk_out`) from the schematic; input delays in `timing.xdc`.
- Safe relay reset state (`afe_ctl` `RESET_RELAY`), auto-ranging, relay settle time.
- Hardware trigger + pre-trigger in `adc_capture`.
- DDR3 bandwidth: 1080p24 scanout (~445 MB/s) + capture on a 16-bit 700 MT/s bus. Consider 720p.
