---
title: Analog Front End
area: pcb
updated: 2026-12-05 19:34 UTC
sources: [board/analog-sim/Simulation/front_end.asc, board/analog-sim/Simulation/attenuator.asc, board/analog-sim/Simulation/single-to-dif.asc, board/analog-sim/Attenuator.xlsx, fpga/archive/adc_bringup/src/hdl/attenuation_mux.v]
---
# Analog front end

BNC input → switchable attenuator (relays) → buffer/gain (ADA4899-1) →
single-ended to differential driver → [AD9215](adc_ad9215.md) differential input.

## Blocks
- **Attenuator:** relay-switched divider, values in `board/analog-sim/Attenuator.xlsx`.
  Relays/gain are driven by the FPGA (`k1k0`, `gain_ctl[1:0]`, `k_50ohm`, `k_acCplBar` from
  `ad9215_capture`'s `AFE` register). Software picks the range between records; the 2023
  hardware auto-attenuation (`attenuation_mux.v`) is retired ([legacy IP](../rtl/legacy_ip.md)).
  Optional HW low-Z clamp closes the 50 ohm relay on sustained OR. See
  [ad9215_capture](../rtl/ad9215_capture_arch.md).
- **Op-amp:** ADA4899-1 (`board/eagle/lib`, datasheet in sources).
- **Single-to-diff:** AD8132 (library `AD8132ARZ.lbr`), sim `single-to-dif.asc`.
- **No offset DAC:** the LTC2630 (U5) drives the AOUT BNC, see [DAC output](dac_ltc2630.md).
- **Reference:** AD1580 shunt reference.
- **Summing / offset:** `Voltage_summing.asc`.

## Simulations (`board/analog-sim/`)
| File | Covers |
|---|---|
| `Simulation/front_end.asc` (+ `.plt`) | full chain |
| `Simulation/attenuator.asc` | divider network |
| `Simulation/single-to-dif.asc` | diff driver |
| `Simulation/ferrite bead.asc` | supply filtering |
| `DAC sim/DAC1.asc` | DAC output |

## Known issues
- ADA4899 input bias current too high for the attenuator impedance ([errata](errata.md)).
- DAC-out BNC not flush with board edge.

## Open questions
> [!unverified] Exact attenuation ratios, relay part numbers, and bandwidth: fill from
> schematic and writeup.
