---
title: Project status
area: overview
updated: 2026-12-06 00:30 UTC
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
| **1080p60 VGA output**: VDMA -> vid_out locked, 1920x1080, colour bars correct (24 bpp, memory B,G,R) | 2026-11-29 18:55 UTC | `color_bars` debug log; user confirmed. [Video pipeline](rtl/video_pipeline.md) |
| Cleanup + MDM-debug-memory hardware (VDMA burst 8 / 64-bit / LB 512 on 148.5 MHz): `color_bars` locks and shows bars | 2026-11-30 05:08 UTC | user-confirmed |
| Capture datapath with the test source: ad9215_capture -> decim -> trigger -> record -> axi_dma_adc S2MM -> DDR -> CPU parse/measure: ~100-112 wfm/s, 2.000 Vpp, 10000.0 Hz, 0 errors | 2026-11-30 05:05 UTC | `oscope_main_app` UART report (user run) |
| `oscope_main_app_no_draw` (no CPU framebuffer writes): 910 wfm/s, `vlock lost=0`; capture/DMA traffic coexists with 1080p scanout | 2026-12-05 (time not recorded) | user run log |
| **VGA lock loss under CPU drawing: root cause found and fixed.** The CPU's load/store traffic on its own data in DDR (rasterize span tables) starved the VDMA; hot data + stack in the 64 KB LMB holds lock. `draw_slow_probe` / `_nofb` lost lock inside `rasterize()`, `_lmb` held; DDR stress (32-bit/byte/halfword, column order, up to 7.6 M stores/s) never lost lock. Details: [Video pipeline](rtl/video_pipeline.md) *CPU-traffic lock loss* | 2026-12-05 19:44 UTC (diagnosis); fix validated 2026-12-05 (time not recorded) | `logs/slow_{probe,nofb,lmb}.log`, `logs/ddr_stress.log`; user |
| **Self test end to end** (test source -> capture -> DMA -> DDR -> scope screen, video locked) | 2026-12-05 (time not recorded) | git 7640e87 "End2end self test validated" (user) |
| **Real ADC data** (`MODE=real`), and **AWG -> ADC -> DDR -> VGA** loopback (AOUT cabled to AIN) | 2026-12-05 (time not recorded) | git a95814c "Validate Real ADC data", 91d76cb "Validated end to end AWG->ADC->DRAM->VGA" (user) |
| AD9215 output format on rev A is **two's complement** (`ADC_CTRL.OFFSET_BIN` reset now 0) | 2026-12-05 21:05 UTC | offset-binary decode read ~-507 codes at 0 V; [ADC](pcb/adc_ad9215.md) |
| `dac_awg` core + `dac_awg_demo` on AOUT; DAC 0 V code = **2063** (nominal 2048, +15 codes ~ +24 mV) | 2026-12-05 23:00 UTC | user, `awg_zero_output` + Agilent 54622; [DAC output](pcb/dac_ltc2630.md) |
| ADC zero offsets (BNC shorted, HW average 1024): range 4 (/1 x1) **-6.981 codes** (-13.6 mV), range 2 (/5 x1) **+30.329 codes** (+296 mV at BNC; earlier run +30.404) | 2026-12-05 23:45 UTC | `oscope_adc_zero_avg`, `calib.h`; [front end](pcb/analog_front_end.md) |
| **QSPI boot**: `make flash` (bitstream + `qspi_boot` in LMB @0x0, slot 0 `oscope_main_app` real @0x400000, slot 1 `color_bars` @0x500000); power-on boots slot 0, BTN0 held boots slot 1; JP1 = Master SPI. Flash use 1.69 MiB of 16 MB. BD has `axi_qspi_flash` @ 0x44A3_0000 + `axi_gpio_btn` @ 0x4001_0000 | 2026-12-06 (time not recorded) | user; [QSPI boot](sw/qspi_boot.md) |
| `oscope_main_app` zero cal applied (trace, measured volts, trigger text; HW trigger level shifted by the rounded offset), panel Min/Max and HW trl in volts, panel duplicate-row bug fixed (blank/trailing rows cleared); defaults real mode, range 2, 500 us/div, DAC sweep 100 Hz-10 kHz | 2026-12-06 (time not recorded; code checked 2026-12-06 00:30 UTC) | user; [oscope_main_app](sw/oscope_main_app.md) |
| ADC noise floor, range 4, shorted, 50 MS/s raw: 0.48 codes rms (0.94 mV), pp 4 codes, ENOB 9.3, **-57.6 dBFS** (ideal 10-bit -62.0); zero cal validated (corrected mean -0.12 codes); 115 wfm/s, tmo=0, `vlock lost=0` | 2026-12-06 00:05 UTC (log stamp) | `oscope_adc_noise`, `logs/oscope_cal.log`; [ADC](pcb/adc_ad9215.md) |

## Built, simulated or synthesized, not yet on hardware
- `ad9215_capture` waveform generator patterns 8 (square+duty) / 9 (triangle): regress 25/25 (as of 2026-12-05 21:05 UTC); the self_test mode cycles sine/square/triangle and was validated end to end by the user (see table), but square/triangle were not individually logged.
  See [architecture](rtl/ad9215_capture_arch.md), [verification](rtl/ad9215_capture_verif.md).
- AFE relays: ranges 2 and 4 are exercised by the zero-offset runs; ranges 0, 1, 3, 5, the 50 ohm relay and the AC-coupling relay have no measurement yet (as of 2026-12-05 23:30 UTC). Gain per range is still the schematic-derived table (uncalibrated).
- `color_bar_image` JTAG loader: built, logic tested with a mocked xsdb only; **pending user HW test** (as of 2026-11-30 04:27 UTC). Open: does running-hart DDR access via the MDM work in xsdb, and the JTAG write rate. See [Vitis flow](sw/vitis_flow.md) *JTAG image loader*.
- Diagnostic app variants (`draw_only`, `no_draw`, `draw_slow*`, `ddr_stress`): built; used for the lock-loss investigation (resolved), kept for reference.
- Bitstream of 2026-12-05 21:33 UTC (WNS +0.257 ns, 22,668 LUT, 51 BRAM tiles): LMB 64 KB + `dac_awg_0` @ 0x44A2_0000 (irq/sync unconnected, stream tied off). Superseded by the 2026-12-06 build with `axi_qspi_flash` + `axi_gpio_btn` (HW-validated via QSPI boot; its timing / utilisation not recorded in the wiki, see [MicroBlaze system](rtl/microblaze_system.md)).

## Open issues
- **Input bandwidth roll-off above ~100 kHz** on the /20 and /5 ranges (as of 2026-12-05 21:45 UTC): uncompensated 1 Mohm divider RC (likely cause, not verified). User will simulate in LTspice (`attenuator.asc`). Fix = compensated attenuator on rev B. [front end](pcb/analog_front_end.md)
- **Large zero offset on /5** (+30.3 codes = +296 mV at BNC on range 2; floating BNC reads ~+224 codes): ~0.46 uA ADA4899 bias through the divider source R is the working model (unverified); the floating-input magnitude is not explained. [errata](pcb/errata.md)
- Noise floor 4.4 dB worse than an ideal 10-bit ADC at range 4 (as of 2026-12-06 00:05 UTC); cause not investigated (clock jitter, AFE noise, layout).
- Relay contact polarity (K0/K1/K3/K4) and the ADC SENSE strap (R3/R4 omitted: VREF 1 V or 0.5 V?) still need a hardware check, see [front end](pcb/analog_front_end.md). `K_50OHM_ON = 1` matches the schematic logic (derived 2026-12-05 20:35 UTC).
- ADC MODE strap as assembled does not match the schematic reading (board outputs two's complement); symbol-vs-fitted flash part (U4) and ADC speed grade (BOM -65, board -105) disagree with the schematic/BOM: [errata](pcb/errata.md).
- STM32F103 (U7) cannot be a USB host, so the J2 USB-A host port wired to it is unusable as built: [errata](pcb/errata.md).
- `report_cdc` not reviewed for the adc_clk crossings in the full design (as of 2026-11-29 17:34 UTC).
- ADC/AFE I/O timing unconstrained: fine at 50 MS/s; above ~70-80 MS/s the capture edge needs I/O constraints + phase shift / IDELAY ([ADC](pcb/adc_ad9215.md), [capture arch](rtl/ad9215_capture_arch.md)).

## Next steps
1. **Calibrate the AFE** (user, HW): measure zero offsets for the remaining ranges (0, 1, 3, 5), per-range gain with a known DC / generator, the VREF pin (1.0 V expected), relay clicks / polarity; replace the derived table and zero offsets in `calib.h`. Apps: `oscope_adc_zero_avg`, `oscope_adc_noise`, `oscope_main_app` ([app page](sw/oscope_main_app.md)).
2. Simulate the attenuator RC in LTspice (user) and decide the rev B compensation.
3. **QSPI boot follow-ups** ([page](sw/qspi_boot.md); boot itself is validated, see table): exercise `make flash-app`, slots 2/3 unused, quad read / MultiBoot later (as of 2026-12-06 00:30 UTC).
4. DAC AWG follow-ups ([architecture](rtl/dac_awg_arch.md)): DMA/stream source, irq routing, DDS interpolation.
5. Decide: retire legacy test patterns 4-6? delete `fpga/archive` (+ legacy `software/oscope_*`)?

## Pending decisions (owner: user, as of 2026-12-05 23:30 UTC)
- Legacy test patterns 4-6 (redundant with 8-10; ~100 LUT).
- DAC AWG ([architecture](rtl/dac_awg_arch.md)): DMA reuse vs a new DMA, irq routing (`axi_intc`?), DDS interpolation, RTL synth for music. Decided (user, 2026-12-05 20:40 UTC): VCC reference (+-3.3 V at AOUT) is the intended design and the reset default.
- Rev B: STM32F105/107 (USB host) or re-route J2; compensated attenuator; lower-Ib buffer or lower divider impedance ([errata](pcb/errata.md)).
- Deleting `fpga/archive` and the legacy software apps (all in git; tag before deleting).
