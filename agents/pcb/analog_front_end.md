---
title: Analog Front End
area: pcb
updated: 2026-11-25
sources: [board/analog-sim/Simulation/front_end.asc, board/analog-sim/Simulation/attenuator.asc, board/analog-sim/Simulation/single-to-dif.asc, board/analog-sim/Attenuator.xlsx, fpga/archive/adc_bringup/src/hdl/attenuation_mux.v]
---
# Analog front end

BNC input → switchable attenuator (relays) → buffer/gain (ADA4899-1) →
single-ended to differential driver → [AD9215](adc_ad9215.md) differential input.

## Blocks
- **Attenuator:** relay-switched divider, values in `board/analog-sim/Attenuator.xlsx`.
  Relays are driven by the FPGA (`attenuation_mux.v` outputs `k1k0`, `gain[1:0]`);
  the FPGA picks the range from the ADC code and the overrange (`OR`) bit. See
  [ADC capture](../rtl/adc_capture.md).
- **Op-amp:** ADA4899-1 (`board/eagle/lib`, datasheet in sources).
- **Single-to-diff:** AD8132 (library `AD8132ARZ.lbr`), sim `single-to-dif.asc`.
- **Offset/level DAC:** AD7392 / LTC2630 present in libraries.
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
