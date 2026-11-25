---
title: Board Stackup
area: pcb
updated: 2026-11-25
sources: [board/fab/reva/ImpedanceControl_stackup.pdf, board/fab/reva/GerberFiles/]
---
# Board stackup

- **8 copper layers** (`copper_l1.gbr` … `copper_l8.gbr`).
- Impedance-controlled; fab stackup in `board/fab/reva/ImpedanceControl_stackup.pdf`.
- Fab: PCBWay (per original receipts, not in repo). Gerbers dated 2023-04-26.
- Single drill file `drill_1_16.xln` → through-hole vias only (layers 1–16 naming).

Relevant to [DDR3 layout](ddr3_layout.md) (controlled impedance, reference planes) and
the [analog front end](analog_front_end.md) (ground return).

> [!unverified] Layer assignment (signal/plane order), dielectric thicknesses, and target
> impedances (likely 50 Ω SE / 100 Ω diff for DDR3): read from the stackup PDF.
