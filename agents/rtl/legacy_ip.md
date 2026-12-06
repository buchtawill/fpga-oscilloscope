---
title: Legacy IP and bring-up RTL
area: rtl
updated: 2026-11-29
sources: [fpga/archive/adc_bringup/src/hdl/, fpga/archive/adc_bringup/src/sim/, fpga/archive/adc_bringup/verification/, fpga/archive/ip_repo/, fpga/shared_ip/adc_capture/, fpga/shared_ip/afe_ctl/]
---
# Legacy IP and bring-up RTL (reference only)

None of this is in the `oscope_main` block design. Current IP: [Custom IP](custom_ip.md);
the capture core that replaced all of it: [ad9215_capture](ad9215_capture_arch.md).

## `fpga/shared_ip/adc_capture`, `afe_ctl` (2026-11, superseded)
- `adc_capture`: AD9215 → async FIFO → AXIS frames (16 b) for AXI DMA, ODDR clock forward;
  `tb_adc_capture.sv` (`make sim` PASS 2026-11-27). Register map in `fpga/oscope_main/README.md`.
- `afe_ctl`: manual relay / gain register, no tests.
- Both are still added to the project by `oscope_top_project.tcl` but not instantiated.

## `fpga/archive/ip_repo/` (2023 packaged IP)
`AD9215_stream_1_0` (M00_AXIS still the Vivado template), `adc_ctl_1_0/2_0`,
`axi_seven_seg_1_0`, `seven_seg_8segs_1_0`. Used only by the archived projects and the legacy
`software/oscope_*` apps (e.g. `oscope_mblaze_adctest` pokes `XPAR_ADC_CTL_V2_0_BASEADDR`).

## `fpga/archive/adc_bringup` (May 2023 ADC math)
Top `adc_math_twos_comp` (sim top `tb_adcMathTwosComp`).

| Module | Role |
|---|---|
| `adc_fsm.v` | sample-capture state machine |
| `attenuation_mux.v` / `attenuation_mux_twosComp.v` | hardware auto-attenuation: watches 10 data bits + OR, drives relays (`k1k0`, `gain`). Retired: relays settle in ms, range is now chosen by SW between records |
| `adc_math_ctl_fixed5.v` | test: 128 samples at fixed attenuation 5 → `voltagef[31:0]` |
| `layer_2_math_ctl.v` | math control layer (recovered from 5/12/2023 backup) |
| `adc_to_float_voltage.v` | 3-stage pipeline: `voltage = ((adc - 512)/512) * attenuation` |
| `bin_to_float.v` | 10-bit → IEEE-754 single |
| `twos_comp_to_floatDiv512.v`, `calc_voltage_2scomp.v`, `adc_math_twos_comp.v` | two's-complement variant |
| `third_party_fp_alu/` | Floating-Point-ALU-in-Verilog (add/sub, mul); check license |

Verification: testbenches in `src/sim/`; golden vectors + Python checkers in `verification/`
(`verification_bin2float.py`, `verification_twosCompAndFloat.py`; `numsthatcauseerrors.txt`
lists failing inputs). Volts conversion now belongs to software (per-range calibration).

See [Datapath](datapath.md) history, [ADC](../pcb/adc_ad9215.md).
