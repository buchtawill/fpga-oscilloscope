---
title: ADC (AD9215)
area: pcb
updated: 2026-12-05 23:30 UTC
sources: [docs/ad9215.pdf, board/eagle/reva_artix.sch, board/eagle/lib/AD9215BRUZ-65.lbr, fpga/archive/adc_bringup/src/hdl/adc_fsm.v, fpga/archive/adc_bringup/src/hdl/attenuation_mux.v]
---
# AD9215 ADC

- Part **populated on the rev A board: AD9215BRUZ-105** (105 MSPS grade; user-confirmed 2026-11-30 04:59 UTC):
  10-bit, parallel CMOS output, plus an `OR` (overrange) bit. Currently clocked at 50 MSPS
  (`clk_wiz_adc`); the -105 grade allows up to 105 MSPS.
> [!conflict] The BOM (`board/fab/reva/reva_artix_bom.csv` line 62) and the Eagle library
> (`AD9215BRUZ-65.lbr`) say **AD9215BRUZ-65**; the board actually carries the **-105** (user,
> 2026-11-30 04:59 UTC). Same package/pinout across speed grades; the BOM/library are the stale side.
- Driven differentially by the [analog front end](analog_front_end.md).
- RTL: top ports `adc_data[9:0]` + `adc_or` into `ad9215_capture` (`adc_d`), which also drives
  `adc_clk_out` and `adc_pdwn` ([ad9215_capture](../rtl/ad9215_capture_arch.md)). (2023 RTL called it `adcVal`.)
- **Output format on rev A: two's complement** (HW-verified 2026-12-05 21:00 UTC: an offset-binary decode read ~-507 codes at 0 V). `ADC_CTRL.OFFSET_BIN` reset is 0 (regress 25/25) and `APP_ADC_OFFSET_BIN` 0. Both decodes exist in the 2023 RTL (`adc_to_float_voltage.v` vs `*_twosComp.v`); the format pin was changed during bring-up then too. See the MODE row below.

## Measured on hardware (user, 2026-12-05)
- **Noise floor** (`oscope_adc_noise`, range 4 /1 x1, BNC shorted, 50 MS/s raw, 2.1 M samples, `logs/oscope_cal.log`, 2026-12-06 00:05 UTC log stamp): rms **0.48 codes (0.94 mV)**, pp 4 codes, ~77 % of samples in one code, **ENOB 9.3, -57.6 dBFS** (nf = 20 log10(rms / 362.04 codes), full-scale sine rms = 512/sqrt(2); ideal 10-bit = -61.96 dBFS, so 4.4 dB worse). Includes the AFE (ADA4899, AD8132), clock jitter and layout noise: which part dominates is not known.
- **Zero offsets** (chain, not the ADC alone): range 4 -6.981 codes, range 2 +30.329 codes, see [front end](analog_front_end.md). Zero-offset correction validated: corrected mean -0.12 codes.
- **Clock:** 50 MS/s from `clk_wiz_adc`; above ~70-80 MS/s the capture edge needs I/O constraints and a phase shift / IDELAY ([capture arch](../rtl/ad9215_capture_arch.md)); not constrained today (fine by margin at 50 MS/s).

## Known issues
- ADC test points too close together ([errata](errata.md)).

## Board connections (traced from `board/eagle/reva_artix.sch`)
| Signal | FPGA pin | Notes |
|---|---|---|
| `ADC0_CLK` | B4 (`IO_L4P_T0_35`) | FPGA **drives** the sample clock, 24.9 ohm series R316. XDC `adc_clk_out` (oscope_main.xdc, 2026-11-27; schematic + Vivado PIN_FUNC checked). |
| `ADC0_PDWN` | A4 (`IO_L3N_T0_DQS_AD5N_35`) | 15k **pull-up to +3V3** (R650): the ADC stays in standby unless the FPGA drives PDWN low. XDC `adc_pdwn` (oscope_main.xdc, 2026-11-27). |
| `ADC0_D[9:0]`, `ADC0_OR` | see `fpga/oscope_main/src/constraints/oscope_main.xdc` | bank 35 |
| `MODE` | strapped | 470 ohm to GND / 1k to AVDD gives about 0.33 AVDD, so **offset binary, DCS enabled** (datasheet Table 9). **HW (2026-12-05 21:00 UTC): the ADC actually outputs two's complement** (offset-binary decode read ~-507 codes at 0 V; `ADC_CTRL.OFFSET_BIN=0` fixed it). The strap as assembled differs from this reading (resistors swapped or MODE ~2/3 AVDD): check the board. SW sets OFFSET_BIN=0 (`APP_ADC_OFFSET_BIN`). |
| `DRVDD` | +3V3 | |

`LTC2630` (U5) drives `DACOUT` (the DAC-out BNC via IC600), not an AFE offset ([DAC output](dac_ltc2630.md)). There is no
FPGA-controlled input offset.

## Datasheet numbers (`docs/ad9215.pdf`; recorded from the -65 grade column)
> [!unverified] The populated part is the -105 grade (2026-11-30 04:59 UTC); re-read its column for the
> sample-rate range, tOD and timing before running above 50 MSPS.
- Output delay tOD 2.5 / 4.8 / 6.5 ns (min/typ/max), pipeline latency 5 cycles.
- Clock 5 to 65 MSPS (-65 grade; the -105 grade goes to 105 MSPS). Aperture jitter 0.5 ps rms.
- Wake-up from PDWN about 7 ms. Out-of-range recovery 1 cycle.
- Offset binary: code 512 = 0 V differential. Full scale is 2 V p-p (VREF = 1 V).
  Two's complement is offset binary with the MSB inverted.
- Gain/reference error up to about +/-35 mV on VREF, so each board needs volts calibration.
> [!conflict] `SENSE` (pin 3) connects only to R3 (to VREF) and R4 (to GND): the schematic value and `board/fab/reva/bom-041123.xlsx` say both are OMIT (SENSE floats), `reva_artix_bom.csv` says 15k each (which would make VREF = 1 V). VREF = 1 V (2 Vpp) is assumed everywhere; 0.5 V (1 Vpp) would halve every full scale in the [front end table](analog_front_end.md). Measure the VREF pin (checked 2026-12-05 20:35 UTC).

## Open questions
> [!unverified] SNR above a few MHz input is probably limited by FPGA clock jitter (MMCM + bank
> IO noise), not by the ADC's 0.5 ps. Measure it. Rev B could add a dedicated oscillator.
