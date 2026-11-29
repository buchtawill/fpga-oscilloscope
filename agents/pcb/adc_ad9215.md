---
title: ADC (AD9215)
area: pcb
updated: 2026-11-29
sources: [docs/ad9215.pdf, board/eagle/reva_artix.sch, board/eagle/lib/AD9215BRUZ-65.lbr, fpga/archive/adc_bringup/src/hdl/adc_fsm.v, fpga/archive/adc_bringup/src/hdl/attenuation_mux.v]
---
# AD9215 ADC

- Part: **AD9215BRUZ-65**: 10-bit, 65 MSPS, parallel CMOS output, plus an `OR` (overrange) bit.
- Driven differentially by the [analog front end](analog_front_end.md).
- RTL: top ports `adc_data[9:0]` + `adc_or` into `ad9215_capture` (`adc_d`), which also drives
  `adc_clk_out` and `adc_pdwn` ([ad9215_capture](../rtl/ad9215_capture_arch.md)). (2023 RTL called it `adcVal`.)
- Output format: both offset-binary (`(code-512)/512`) and two's-complement
  variants exist in RTL (`adc_to_float_voltage.v` vs `*_twosComp.v`), so the data
  format pin was likely changed during bring-up.

## Known issues
- ADC test points too close together ([errata](errata.md)).

## Board connections (traced from `board/eagle/reva_artix.sch`)
| Signal | FPGA pin | Notes |
|---|---|---|
| `ADC0_CLK` | B4 (`IO_L4P_T0_35`) | FPGA **drives** the sample clock, 24.9 ohm series R316. XDC `adc_clk_out` (oscope_main.xdc, 2026-11-27; schematic + Vivado PIN_FUNC checked). |
| `ADC0_PDWN` | A4 (`IO_L3N_T0_DQS_AD5N_35`) | 15k **pull-up to +3V3** (R650): the ADC stays in standby unless the FPGA drives PDWN low. XDC `adc_pdwn` (oscope_main.xdc, 2026-11-27). |
| `ADC0_D[9:0]`, `ADC0_OR` | see `fpga/oscope_main/src/constraints/oscope_main.xdc` | bank 35 |
| `MODE` | strapped | 470 ohm to GND / 1k to AVDD gives about 0.33 AVDD, so **offset binary, DCS enabled** (datasheet Table 9) |
| `DRVDD` | +3V3 | |

`LTC2630` (U5) drives `DACOUT` (the DAC-out BNC via IC600), not an AFE offset. There is no
FPGA-controlled input offset.

## Datasheet numbers (`docs/ad9215.pdf`, -65 grade)
- Output delay tOD 2.5 / 4.8 / 6.5 ns (min/typ/max), pipeline latency 5 cycles.
- Clock 5 to 65 MSPS. Aperture jitter 0.5 ps rms.
- Wake-up from PDWN about 7 ms. Out-of-range recovery 1 cycle.
- Offset binary: code 512 = 0 V differential. Full scale is 2 V p-p (VREF = 1 V).
  Two's complement is offset binary with the MSB inverted.
- Gain/reference error up to about +/-35 mV on VREF, so each board needs volts calibration.

## Open questions
> [!unverified] SNR above a few MHz input is probably limited by FPGA clock jitter (MMCM + bank
> IO noise), not by the ADC's 0.5 ps. Measure it. Rev B could add a dedicated oscillator.
