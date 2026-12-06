---
title: DAC output (LTC2630 + ADA4899)
area: pcb
updated: 2026-12-05 23:30 UTC
sources: [board/eagle/reva_artix.sch, board/pinout/xc7a50tftg256pkg.csv, docs/ltc2630fg_dac.pdf]
---
# DAC output: LTC2630 (U5) → ADA4899 (IC600) → AOUT BNC

The analog output driven by the waveform generator `dac_awg` (`dac_awg_0` in the BD @ 0x44A2_0000; **core and `dac_awg_demo` validated on hardware by the user, 2026-12-05**, as is the AOUT -> AIN loopback). Architecture: [DAC AWG](../rtl/dac_awg_arch.md).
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
`V_amp = 2·V_dac − V(DAC_VDD)` (R600/R601 100 Ω, R600 to `DAC_VDD` ≈ 3.3 V).
- **Intended design (user, 2026-12-05 20:40 UTC): the DAC uses VCC (`DAC_VDD`) as its reference** (command 0111), so
  `V_dac = code/4096 · DAC_VDD` and **`V_amp = DAC_VDD · (2·code/4096 − 1)` = −3.3 … +3.3 V, 0 V at code 2048**,
  1 LSB ≈ 1.61 mV. 0 V does not depend on the exact +3V3A value (it is ratiometric). The gain does depend on it, and
  +3V3A noise reaches the output. `dac_awg` selects this mode right after reset.
- With the LTC2630's own internal 2.5 V reference (its power-on default, command 0110): `V_dac = code/4096 · 2.5 V`,
  range −3.3 … +1.7 V, 0 V at code ≈ 2703.
- Into a 50 Ω load: half of these values (R602 49R9 series).
- **Power-on: zero scale → −3.3 V on the BNC** until the FPGA configures and sends 0111 + code 2048 (sim: < 150
  aclk cycles after reset). This happens in both reference modes.
- Calibrate gain/offset with R600/R601 tolerance in mind, e.g. loop AOUT → AIN and measure with the scope's own ADC.
- R600 sinks (3.3 − V_dac)/100 Ω = 8–33 mA from `DAC_VDD`, code-dependent, through the same bead that
  feeds U5. Probably harmless (bead DCR is small) but it is a code-dependent load on the DAC's supply.

## LTC2630 datasheet facts (`docs/ltc2630fg_dac.pdf`, rev FG, checked 2026-12-05 20:24 UTC)
All the numbers formerly marked unverified here are confirmed (they are in bold). Settling is 4.4 µs to 12 bits (was "~4 µs").
| Item | Value (VFS = 2.5 V "L" parts, VCC 2.7-5.5 V) |
|---|---|
| Word | 24 bits, MSB first: `C3..C0`, 4 don't-care, `D11..D0`, 4 don't-care. A 32-bit word (8 leading don't-care bits) is also accepted. SDI is latched on the **SCK rising edge**; CS/LD is level-triggered, and the **CS/LD rising edge executes** the command. SCK may be high or low when CS/LD falls (mode 0 used) |
| Commands | 0000 write input reg, 0001 update DAC reg (powers up), **0011 write + update (powers up)**, 0100 power down, 0110 internal reference (POR default), 0111 VCC as reference; other codes reserved |
| Timing minimums (p. 5) | t1 SDI setup 4 ns, t2 SDI hold 4 ns, t3 SCK high 9 ns, t4 SCK low 9 ns, t5 CS/LD high pulse 10 ns, t6 SCK rise→CS/LD rise 7 ns, t7 CS/LD fall→SCK rise 7 ns, t10 CS/LD rise→SCK rise 7 ns; **SCK ≤ 50 MHz** (50 % duty) |
| Settling (VCC 3 V, 1/4↔3/4-scale step, 2k‖100 pF) | 3.2 µs to 8 bits, 3.9 µs to 10 bits, **4.4 µs to 12 bits** (typ) |
| Slew | **1.0 V/µs** typ; drives up to 500 pF; glitch 2 nV·s at the mid-scale transition |
| DC (A grade, 12 bit) | **INL ±1 LSB max** (±0.5 typ), DNL ±1 LSB; zero-scale error ≤ 5 mV; offset ±5 mV max; full-scale error ±0.8 %FSR max; linearity is specified from code 26 (codes < 26 may limit near 0 V) |
| Noise | 160 nV/√Hz at 1 kHz; 700 µVp-p 0.1 Hz-200 kHz (internal reference) |
| Power-down (0100) | 1.8 µA max; **VOUT goes high-Z and is pulled to GND through 200 kΩ**; registers are kept; any update powers up again, **18 µs** to settle to 12 bits |
| Output | rail-to-rail, ~50 Ω channel resistance at the rails, 0.1 Ω DC output impedance; load regulation specified to ±5 mA at 3 V |
| Power-on | Z option: zero scale and internal reference; the POR glitch is < 5 mV for a ≥ 1 ms supply ramp |

What this means on the board:
- **Max update rate** with SCK = ui_clk/2 = 43.75 MHz: 24 bits plus CS overhead = 51 aclk cycles = 583 ns, so **~1.72 MS/s**
  (`dac_awg` defaults; see [DAC AWG](../rtl/dac_awg_arch.md)). Settling and slew limit the useful bandwidth to ~100 kHz.
- **Power-down puts −3.3 V on AOUT**: with the DAC pulled to 0 V, `V_amp = 0 − 3.3 V`. It does not give 0 V out.
- VCC-reference mode (the intended design, above): the DAC output must reach `DAC_VDD` at code 4095. It is
  rail-to-rail and its load is the amp's high-Z +IN, so headroom is fine. Full-scale error can make the top codes
  limit at VCC (datasheet p. 16).
  > [!unverified] Whether the ADA4899-1 on ±4.5 V swings to ±3.3 V (its output swing vs rails is not in
  > `docs/`) (2026-12-05 20:40 UTC). The full ±3.3 V range depends on it: check its datasheet or measure.

## Measured 0 V code on this board: 2063 (user, 2026-12-05 23:00 UTC)
Measured with `awg_zero_output` and an Agilent 54622 in averaging mode (VCC reference, unloaded): **code 2063** gives the closest 0 V at AOUT, i.e. **+15 codes (~+24 mV at 1.611 mV/code) vs the nominal 2048**. Applied in `dac_awg_demo` (`OFFSET_0V`), `oscope_main_app` `dac_seq.c` and `awg_zero_output` (starts at 2063; key `0` = nominal 2048). The RDL reset (`OFFSET.CODE` 2048) is unchanged: the value is board-specific and set by software. Gain (V_h / V_l at codes 4095 / 0) not recorded yet.

## Calibrating the output with a multimeter (`awg_zero_output`, HW-run 2026-12-05)
`make run APP=awg_zero_output` ([Vitis flow](../sw/vitis_flow.md)): dac_awg left disabled, so the core holds the idle code
`OFFSET.CODE` (VCC reference, reset default 2048) = a DC level on AOUT, nominal `V = 3.3 V * (2 code / 4096 - 1)`, 1 code = 1.611 mV.
Open UART (115200), DMM in DC volts on the AOUT BNC, unloaded.
1. Offset: at code 2048 read V0. The zero code is `2048 - V0 / 1.611 mV`: trim with `+ -` (1 code) and `> <` (16 codes) until the DMM reads ~0 V
   (resolution of the DAC is 1.6 mV, so +-0.8 mV is the best possible), then `Z` stores it (`z` returns to it, `0` goes to 2048).
2. Gain: `h` (code 4095, nominal +3.2984 V) and `l` (code 0, nominal -3.3000 V); span error = (V_h - V_l) / 6.5984 V - 1 (datasheet:
   full-scale error up to +-0.8 %FSR, zero-scale / offset up to 5 mV; code < 26 may limit near 0 V; also the ADA4899 stage and the
   +-3.3 V swing above are unverified).
3. Each change prints code, nominal V and `LAST_FRAME` / `FRAME_COUNT` from the core (frame went out); the 7-seg shows the code in hex.
The zero code is recorded above; record V_h / V_l here when measured.

## Known issues / errata
- No reconstruction filter between the DAC and the BNC (zero-order-hold images reach the output).
