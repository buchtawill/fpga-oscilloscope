---
title: DAC output (LTC2630 + ADA4899)
area: pcb
updated: 2026-12-05 19:34 UTC
sources: [board/eagle/reva_artix.sch, board/pinout/xc7a50tftg256pkg.csv]
---
# DAC output: LTC2630 (U5) → ADA4899 (IC600) → AOUT BNC

The analog output used by the planned waveform generator. Architecture: [DAC AWG](../rtl/dac_awg_arch.md).
Not the AFE offset: the AFE has no FPGA-controlled offset ([ADC](adc_ad9215.md), [AFE](analog_front_end.md)).

## Circuit (from `board/eagle/reva_artix.sch`, checked 2026-12-05 19:34 UTC)
| Item | Value / connection |
|---|---|
| U5 | **LTC2630ACSC6-LZ12**: 12-bit, SC70-6, "L" = 2.5 V internal ref (full scale 2.5 V), "Z" = power-on reset to **zero scale** |
| U5 VCC | `DAC_VDD` = `+3V3A` through FB611 (MPZ1608S121); C600 4u7, C601/C633 100n |
| SPI (write-only, no SDO) | `DAC_LD` (CS/LD) **G1** `IO_L17N_T2_35`, `DAC_SCK` **G2** `IO_L17P_T2_35`, `DAC_SDI` **F4** `IO_L14P_T2_SRCC_35`; 24.9 Ω series R646/R647/R648; bank 35 LVCMOS33 |
| CS/LD pull-up | R651 15k to `DAC_VDD` (DAC deselected while FPGA unconfigured) |
| SV1 (FE05-1 header) | pin 1 GND, 2 CS/LD, 3 SCK, 4 SDI (DAC side of the series Rs): logic-analyzer tap |
| IC600 | ADA4899-1 on ±4.5 V (`+4V5A`/`-4V5A` via FB610/FB609). `+IN` = DAC VOUT; R601 100 Ω FB→`-IN`; **R600 100 Ω `-IN`→`DAC_VDD`** |
| `!DIS` | R649 15k to `+4V5A`: always enabled, no FPGA control |
| Output | R602 49R9 series → `BNCOUT` → AOUT (BN35N61) |

## Transfer function (derived from the schematic)
`V_amp = 2·V_dac − V(DAC_VDD) ≈ 2·V_dac − 3.3 V`, `V_dac = code/4096 · 2.5 V`.
- Range at the amp: **−3.3 V … +1.7 V** (5 Vpp, centred −0.8 V). Into a 50 Ω load: half (−1.65 … +0.85 V).
- 0 V out at code ≈ 2703. 1 LSB ≈ 1.22 mV at the amp.
- **Power-on: zero scale → −3.3 V on the BNC** until the FPGA writes a code.
- Offset tracks `+3V3A` (not a reference) and R600/R601 tolerance: calibrate gain/offset, e.g. loop
  AOUT → AIN and measure with the scope's own ADC.
- R600 sinks (3.3 − V_dac)/100 Ω = 8–33 mA from `DAC_VDD`, code-dependent, through the same bead that
  feeds U5. Probably harmless (bead DCR is small) but it is a code-dependent load on the DAC's supply.

> [!unverified] LTC2630 numbers from memory, no datasheet in `docs/` (2026-12-05 19:34 UTC): SCK ≤ 50 MHz,
> 24-bit frame `C3..C0 A3..A0 D11..D0 xxxx`, command 0011 = write and update, settling ~4 µs
> (full-scale step to 12 bits), slew ~1 V/µs, INL ±1 LSB (A grade). Add the datasheet and confirm.

## Known issues / errata
- Asymmetric output (−3.3…+1.7 V) set by tying R600 to `DAC_VDD`. For rev B consider a mid-scale reference
  (e.g. 1.25 V) on R600 to get a symmetric ±2.5 V range. Not yet in [errata](errata.md).
- No reconstruction filter between the DAC and the BNC (zero-order-hold images reach the output).
