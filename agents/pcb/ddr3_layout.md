---
title: DDR3 Layout
area: pcb
updated: 2026-11-25
sources: [fpga/oscope_main/src/bd/mig_b.prj, fpga/archive/oscope_mblaze_adcstream/src/bd/design_1/ip/design_1_mig_7series_0_1/mig_a.prj, board/pinout/artix ddr/, board/pinout/Spartan 7/MIG_generated_cons.xdc]
---
# DDR3

## Device & controller (from `mig_a.prj`)
| Setting | Value |
|---|---|
| Memory | MT41J128M16XX-125 (DDR3, x16, 2 Gb = **256 MB**), single component |
| Data width | 16 |
| Clock period | 2857 ps (≈350 MHz, 700 MT/s) |
| PHY ratio | 4:1 |
| Input clock | 100 MHz (`clk100`) |
| UI clock | ≈87.5 MHz (`rst_mig_7series_0_87M` in BD) |
| Target | xc7a50t-ftg256 -1 |

## Pinout
- DDR3 data/address/control are in **bank 15** (e.g. G12, D11, E11 in `mig_b.prj`).
  `board/pinout/artix ddr/` holds two candidate MIG pinouts (`bank15/`, `bank34/`);
  bank 15 is the one built.
- MIG `sys_clk_i` = N14 (bank 14, the 100 MHz oscillator), `sys_rst` = R3 (bank 34).
- MIG prj files must stay with the BD (`src/bd/design_1/ip/*mig*/mig_a.prj`, `mig_b.prj`).
  See [build flow](../rtl/build_flow.md).

Resolved 2026-11-25: bank 34 is 3.3 V I/O (reset, 7-seg, etc.); it only carries `sys_rst`, not DDR3.

## Layout notes
- References: `tn4611` DDR app note and `ddrtips.pdf` were used (originals in FPGA_PCB).
- DDR termination regulator: TPS54116-Q1, see [power](power.md).
- Stackup: [board stackup](board_stackup.md).

> [!unverified] Length matching, fly-by vs T topology (single device, so point-to-point),
> VTT/VREF approach.
