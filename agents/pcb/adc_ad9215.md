---
title: ADC (AD9215)
area: pcb
updated: 2026-11-25
sources: [board/eagle/lib/AD9215BRUZ-65.lbr, fpga/archive/adc_bringup/src/hdl/adc_fsm.v, fpga/archive/adc_bringup/src/hdl/attenuation_mux.v]
---
# AD9215 ADC

- Part: **AD9215BRUZ-65**: 10-bit, 65 MSPS, parallel CMOS output, plus an `OR` (overrange) bit.
- Driven differentially by the [analog front end](analog_front_end.md).
- RTL consumes `adcVal[9:0]` + `adc_or` ([ADC capture](../rtl/adc_capture.md)).
- Output format: both offset-binary (`(code-512)/512`) and two's-complement
  variants exist in RTL (`adc_to_float_voltage.v` vs `*_twosComp.v`), so the data
  format pin was likely changed during bring-up.

## Known issues
- ADC test points too close together ([errata](errata.md)).

> [!unverified] Sample clock source/frequency and which FPGA bank the data bus uses.
> Check `board/pinout/` and the ADC_bringup XDC.
