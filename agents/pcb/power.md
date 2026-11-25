---
title: Power
area: pcb
updated: 2026-11-25
sources: [docs/power plan.xlsx, board/eagle/reva_artix.sch, board/analog-sim/Simulation/adp5052.asc]
---
# Power

- **ADP5052:** 4-buck + LDO PMIC, main rails (sim `adp5052.asc`).
- **LDOs:** ADP121 / ADP122-123 / ADP124-125 for low-noise analog and aux rails.
- **DDR3:** TPS54116-Q1 (VDDQ + VTT/VREF).
- **Negative/analog:** MAX1735, MAX889 present in datasheets (negative rail for op-amps, likely).
- Rail budget: `docs/power plan.xlsx`; Xilinx XPE estimate was used during design.

## Known issues
- PWRGD functionality wrong on rev A ([errata](errata.md)).
- Need a power slide switch.
- Untested: rail waveforms and typical currents per rail.

> [!unverified] Rail list and voltages (1.0 V VCCINT, 1.8 V VCCAUX, 1.5 V DDR, 3.3 V IO,
> analog ±V). Fill from the power plan.
