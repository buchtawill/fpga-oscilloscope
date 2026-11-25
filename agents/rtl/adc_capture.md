---
title: ADC Capture & Math
area: rtl
updated: 2026-11-25
sources: [fpga/archive/adc_bringup/src/hdl/, fpga/archive/adc_bringup/src/sim/, fpga/archive/adc_bringup/verification/]
---
# ADC capture & math (`fpga/archive/adc_bringup`)

The new streaming capture core is `fpga/shared_ip/adc_capture`, see [Custom IP](custom_ip.md).
This page covers the original bring-up math.

Top: `adc_math_twos_comp` (sim top `tb_adcMathTwosComp`). Written May 2023.

| Module | Role |
|---|---|
| `adc_fsm.v` | sample-capture state machine |
| `attenuation_mux.v` / `attenuation_mux_twosComp.v` | "attenuation controller": watches 10 data bits + OR, drives relays (`k1k0`, `gain`) |
| `adc_math_ctl_fixed5.v` | test: 128 samples at fixed attenuation 5 → `voltagef[31:0]` |
| `layer_2_math_ctl.v` | math control layer (recovered from 5/12/2023 backup) |
| `adc_to_float_voltage.v` | 3-stage pipeline: `voltage = ((adc - 512)/512) * attenuation` |
| `bin_to_float.v` | 10-bit → IEEE-754 single |
| `twos_comp_to_floatDiv512.v`, `calc_voltage_2scomp.v`, `adc_math_twos_comp.v` | two's-complement variant |
| `third_party_fp_alu/` | Floating-Point-ALU-in-Verilog (add/sub, mul); check license |

## Verification
- Testbenches in `src/sim/`.
- Golden vectors + Python checkers in `verification/` (`verification_bin2float.py`,
  `verification_twosCompAndFloat.py`; `numsthatcauseerrors.txt` lists failing inputs).

Feeds [Datapath](datapath.md); hardware in [ADC](../pcb/adc_ad9215.md).
