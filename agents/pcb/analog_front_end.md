---
title: Analog Front End
area: pcb
updated: 2026-12-05 23:30 UTC
sources: [board/eagle/reva_artix.sch, board/analog-sim/Attenuator.xlsx, board/analog-sim/Simulation/front_end.asc, board/analog-sim/Simulation/attenuator.asc, board/analog-sim/Simulation/single-to-dif.asc, board/fab/reva/bom-041123.xlsx, docs/ad9215.pdf, fpga/oscope_main/src/constraints/oscope_main.xdc, fpga/shared_ip/ad9215_capture/rtl/ad9215_ctrl.sv, fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl]
---
# Analog front end

BNC input (AIN) -> AC-coupling relay K4 -> 50 ohm relay K3 -> relay divider K1/K0 -> ADA4899 buffer
(IC601 x1 or IC602 x2, one enabled) -> AD8132 (IC605) single-to-differential -> 24.9 ohm -> [AD9215](adc_ad9215.md).
Traced from `board/eagle/reva_artix.sch` (Eagle XML, parsed 2026-12-05 20:35 UTC). Labels below:
**[S]** = read from the schematic (checked 2026-12-05 20:35 UTC), **[D]** = derived from [S] by
calculation, **[U]** = unverified (needs a datasheet we do not have in the repo, or hardware).

## Signal path (nets / parts) [S]
| Stage | Parts / nets |
|---|---|
| Input | `BNC_IN` = AIN pin 1, C606 4.7 uF + C607 47 uF (to `TOP_ATTEN`), K4 pin 5. **No clamp diodes / series resistor** on the input. |
| AC coupling | **K4** (Coto 9814-05-00TR reed, symbol drawn normally-open, pins 5-6) shorts the C606/C607 caps: `BNC_IN` -> `TOP_ATTEN`. Coil: NPN1 (base R603 2k2, pull-down R642 15k) from `!AC_CPL`; D601 flyback; coil +5 V. |
| 50 ohm | **K3** (same reed, NO, pins 5/6) + **R606 49.9 ohm** (0805): `TOP_ATTEN` -> R606 -> K3 -> GND. Coil: NPN2 (R609 2k2, R643 15k) from `50R_EN`; D602. |
| Divider string | `TOP_ATTEN` -> R610..R613 (4 x 200k = 800k) -> `5_ATTEN` -> R614 150k -> `20_ATTEN` -> R615..R617 (3 x 150k in parallel = 50k) -> GND. Total 1.000 Mohm. **No compensation capacitors** anywhere on the string. |
| Range relays | **K1, K0** = TE 1462051-2 (two identical single-pole changeover relays; 16 of the 22 pins used). Both: pin 6 common, pin 14 "NO", pin 20 "NC" per the library symbol. K1: pin 14 = `TOP_ATTEN`, pin 20 = `5_ATTEN`, pin 6 -> K0 pin 14. K0: pin 14 = K1 output, pin 20 = `20_ATTEN`, pin 6 = `ATTEN_OUT`. Coils +5 V, low side NPN3 (K1, base R607 2k2, pull-down R644 15k, D604) and NPN4 (K0, R608, R645, D603). |
| Buffer select | `GAIN_CTL0/1` (pull-downs R605/R604 15k) -> IC603 74HC04 (inverters) + IC604 74HC08 (AND), supply +4V5A. `UNITY_EN = GAIN_CTL0 & ~GAIN_CTL1` (IC604 A), `X2_EN = ~GAIN_CTL0 & GAIN_CTL1` (IC604 B). The two enables go to the **!DIS pins of the two ADA4899s** (no relays, no analog switch). |
| Buffers | `ATTEN_OUT` -> **R620 24.9 ohm** -> both `+IN`. **IC601** = unity follower (`-IN` tied to `FB`). **IC602** = non-inverting x2: R619 100 ohm `FB`->`-IN`, R618 100 ohm `-IN`->GND. Supplies +4V5A / -4V5A (FB601..604). Outputs through solder jumpers SJ4 / SJ3 (library part `SJ`, drawn as a plain 2-pad jumper) into `DIFF_IN`. |
| Differential driver | **IC605 = AD8132ARZ** (symbol named THS413X), supplies `+3V3A` / GND. `DIFF_IN` -> R622 470 -> `+IN`; R624 470 `-OUT`->`+IN`; R621 470 `-IN`->GND; R627 470 `+OUT`->`-IN`. `VOCM` = R641 1k (to +3V3A) / R623 1k (to GND) = 1.65 V. Outputs -> R626 / R625 24.9 ohm -> `ADCIN+` / `ADCIN-` = AD9215 VIN+ / VIN-. |
| ADC | AD9215, AVDD = +3V3A, VREF net with C623/C624; `SENSE` net connects only to R3 (to VREF) and R4 (to GND), **both marked OMIT in the schematic**, see *Uncertain*. |

## FPGA signal -> relay / switch states
Pins from `oscope_main.xdc` lines 69-74 and the schematic (IC2 pad), checked 2026-12-05 20:35 UTC; the
`ad9215_capture` AFE register fields drive the pins directly (`ad9215_ctrl.sv` lines 89-99).

| AFE field / port | FPGA pin | Net | Driver | 1 means | 0 means |
|---|---|---|---|---|---|
| `K_ACCPL_N` (`k_acCplBar`) | B7 | `!AC_CPL` | NPN1 -> K4 | K4 energised: caps bypassed, **DC coupled** [D] | K4 released: **AC coupled** (C606 || C607 = 51.7 uF, f-3dB ~ 3 mHz at 1 Mohm) [D] |
| `K_50OHM` (`k_50ohm`) | B6 | `50R_EN` | NPN2 -> K3 | K3 energised: 49.9 ohm to GND, **termination ON** [D] (so `K_50OHM_ON = 1` is right) | 1 Mohm only |
| `ATTEN[1]` (`k1k0[1]`) | A7 | `K1` | NPN3 -> K1 | K1 energised: common (pin 6) = pin 14 = `TOP_ATTEN` (divider bypassed) | K1 released: common = pin 20 = `5_ATTEN` (/5) |
| `ATTEN[0]` (`k1k0[0]`) | C7 | `K0` | NPN4 -> K0 | K0 energised: `ATTEN_OUT` = K1 output | K0 released: `ATTEN_OUT` = `20_ATTEN` (/20) |
| `GAIN[0]` (`gain_ctl[0]`) | A5 | `GAIN_CTL0` | HC logic | with GAIN[1] = 0: **unity** buffer enabled | |
| `GAIN[1]` (`gain_ctl[1]`) | C6 | `GAIN_CTL1` | HC logic | with GAIN[0] = 0: **x2** buffer enabled | |

All NPNs are common-emitter, so a high FPGA pin energises the coil (no inversion). Reset / unconfigured
pins are pulled low (15k): **everything released = AC coupled, 1 Mohm, /20, and both buffers disabled**.
`GAIN = 0` and `GAIN = 3` disable **both** ADA4899s, so nothing drives the AD8132 (no signal): the
`AFE` reset value 0 is not a usable setting, software must write GAIN = 1 or 2.

| `k1k0` (K1 K0) | /N | |
|---|---|---|
| `00` | /20 | default (all relays released): the safest state for an unknown input |
| `01` | /5 | |
| `10` | /20 | K0 released selects the /20 tap whatever K1 does: same as `00` |
| `11` | /1 (bypass) | |

## Full-scale input ranges (1 Mohm, DC) [D]
Chain gain from the BNC to the ADC differential input = (1/N) x G_buf x G_AD8132, with G_AD8132 = 1
(R621/R622/R624/R627 all 470 ohm: single-ended in, Vdiff = Vin x Rf/Rg = 1; checked with the ideal-amp node
equations, independent of VOCM) and the AD9215 span = 2 Vpp differential (VREF 1 V) = 1024 codes,
1 LSB = 1.953 mV differential. Positive input -> VIN+ above VIN- -> code above 512 (non-inverting).

| Range | `k1k0` | `GAIN` | /N | Buffer | BNC -> ADC gain | **Full scale at BNC** | +- peak | V/code | V/div (FS / 8) | 1-2-5 alternative (V/div, FS shown) |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | `00` | 1 | 20 | x1 | 0.05 | **40 Vpp** | +-20 V | 39.06 mV | 5 | 5 V (exact: full) |
| 1 | `00` | 2 | 20 | x2 | 0.10 | **20 Vpp** | +-10 V | 19.53 mV | 2.5 | 2 V (16 Vpp of 20) |
| 2 | `01` | 1 | 5 | x1 | 0.20 | **10 Vpp** | +-5 V | 9.766 mV | 1.25 | 1 V (8 Vpp of 10) |
| 3 | `01` | 2 | 5 | x2 | 0.40 | **5 Vpp** | +-2.5 V | 4.883 mV | 0.625 | 0.5 V (4 Vpp of 5) |
| 4 | `11` | 1 | 1 | x1 | 1.00 | **2 Vpp** | +-1 V | 1.953 mV | 0.25 | 0.2 V (1.6 Vpp of 2) |
| 5 | `11` | 2 | 1 | x2 | 2.00 | **1 Vpp** | +-0.5 V | 0.977 mV | 0.125 | 0.1 V (0.8 Vpp of 1) |

V/div "FS / 8" makes the whole 10-bit range fill the 8 vertical divisions (0.977 px per code on the 125 px/div
screen); the odd values 1.25 / 0.625 / 0.125 are the price. The 1-2-5 column loses range (the display clips
before the ADC does) and is only a suggestion for a future knob. `oscope_main_app` uses the FS / 8 column
([sw page](../sw/oscope_main_app.md)); the current 1 V/div x 8 = 8 V screen with 2 Vpp shown over 4 divisions was the test-source choice.
The +-35 mV VREF error (AD9215 datasheet), resistor tolerance and offsets are not in the table: expect
a few percent absolute error until calibrated.

### Effects not in the table
- **50 ohm relay** (K3 + R606 49.9 ohm, 0805 so likely 0.125 W: ~2.5 Vrms, ~3.5 V peak max [U], the part
  rating is not in the repo): input impedance 49.9 ohm. A 50 ohm source (function generator) is divided by 2:
  the BNC sees half the generator's open-circuit EMF (a generator set to "High-Z" shows twice what the
  scope measures). The full-scale column above is the voltage **at the BNC**, unchanged by K3. Use it only on
  ranges 3-5 (+-2.5 V and below); on ranges 0-2 a full-scale signal (>= +-5 V) would burn R606 / the reed
  contact. This is also why the low-Z clamp (see [capture arch](../rtl/ad9215_capture_arch.md)) closes K3 only
  as a last resort: the resistor absorbs the overvoltage.
- **Source impedance seen by the buffer** (Thevenin of the string): /1 ~0 ohm, /5 160 kohm, /20 47.5 kohm,
  plus 24.9 ohm. The ADA4899 bias current (errata: "too high") drops volts-scale offsets across 160 kohm:
  **measured +296 mV at the BNC on range 2 (/5), see *Measured on hardware*.**
- **Bandwidth:** with no compensation caps, the source R into the ADA4899 + relay + trace capacitance is a low-pass:
  /20 tap 47.5 kohm into ~10-30 pF gives fc ~110-335 kHz, /5 (160 kohm) is worse [D, rough, as of 2026-12-05 21:45 UTC];
  /1 is limited by the op-amp and AD8132 (tens of MHz). The divider is **not frequency-compensated**.
  **HW observation (user, 2026-12-05 21:45 UTC):** on range 0 (/20), 1 Mohm DC, the amplitude falls off strongly above ~100 kHz
  (not decimation: 50 MS/s, decim 1). Cause = uncompensated divider RC: likely, **not verified**. The user will simulate it in LTspice
  (`board/analog-sim/Simulation/attenuator.asc`). Check: range 4 (/1, bypasses the divider) with <= 2 Vpp at 1 MHz should keep amplitude.
  Fix for rev B / rework: compensated attenuator (equal R*C per leg, trimmer), or a buffer before the divider.
- **Common mode / offset:** `VOCM` = 3.3 V / 2 = 1.65 V [D] sets both ADC inputs' common mode, inside the
  AD9215's allowed VREF/2 .. (AVDD + VREF)/2 = 0.5 .. 2.15 V (datasheet) and equal to AVDD/2 (recommended).
  The ground-referenced bipolar input needs no offset: code 512 = 0 V input, **assuming** the buffers' offset
  and the AD8132 output offset are negligible (~mV level, not measured). The AD8132 inputs sit at
  0.825 V + Vin/4 [D], inside its input range on 3.3 V. There is no offset DAC ([DAC output](dac_ltc2630.md)).
  Full scale at the buffer output is +-1 V (x1 and x2 alike), far inside the +-4.5 V ADA4899 supplies.
- **Overload:** nothing limits the input before the ADA4899 (internal ESD only): >~ +-5 V at the BNC in the /1
  ranges 4-5 can damage it; the /20 and /5 taps reduce the voltage at the ADA4899 but the 0402 string and relay contacts have no
  voltage rating in the repo [U]. Treat the input as 0 to +-5 V unless the ratings are checked.

## Measured on hardware (user, 2026-12-05)
Zero offsets with the BNC shorted (`oscope_adc_zero_avg`, HW average 1024; stored in `calib.h` `cal_zero_offset_codes[]`):
| Range | Offset | At the BNC | At the ADA4899 input | As of |
|---|---|---|---|---|
| 4 (/1 x1, 2 Vpp, 1.953 mV/code) | **-6.981 codes** | -13.6 mV | -13.6 mV (chain offset, ~0 ohm source) | 2026-12-05 23:20 UTC |
| 2 (/5 x1, 10 Vpp, 9.766 mV/code) | **+30.329 codes** (earlier run +30.404, repeatability ~0.08 code) | +296 mV | +59.4 mV | 2026-12-05 23:45 UTC |
- **Interpretation (unverified):** the +73 mV difference across the /5 tap's 160 kohm source resistance implies ~**0.46 uA ADA4899 input bias current** (the known "bias too high" erratum, [errata](errata.md)). It predicts about +8 mV at the amp = ~+4 codes on range 0 (/20, 47.5 kohm), not measured. Ranges 0, 1, 3, 5 not measured.
- **Open question:** range 2 with the BNC **floating** reads ~+224 codes (vs +30.3 shorted); the simple ~0.46 uA model does not explain the magnitude (open-input resistance of the string is 1 Mohm to GND, floating pickup / leakage?).
- Noise floor, range 4, shorted: 0.48 codes rms, -57.6 dBFS, ENOB 9.3, see [ADC](adc_ad9215.md). Absolute gain per range, VREF and bandwidth per range are not measured yet.

## Uncertain / to verify
- **[U] Relay contact polarity.** K3 / K4 (9814) are drawn normally open and K1 / K0 (1462051-2) with pin 20 = NC,
  pin 14 = NO, pin 6 common (library symbol labels; no datasheets in the repo). The default (all released
  = /20, AC coupling, no termination) is exactly the safe state a designer would pick, which supports
  the reading. If K0/K1 were the other way round, ranges 0 / 4 and 2 would be mixed up (/20 vs /1 vs /5).
  `K_50OHM_ON = 1` in `ad9215_ctrl.sv` is consistent with NO + non-inverting NPN (confirmed by the schematic
  logic, not by a contact check). **Check on HW:** apply a known DC with the board powered and compare codes
  per range; or measure continuity across `TOP_ATTEN`/GND while toggling.
- **[U] ADC SENSE / VREF.** The schematic marks R3 and R4 (the 15k/15k SENSE divider that makes VREF = 0.5 x
  (1 + R3/R4) = 1 V) as OMIT, and `bom-041123.xlsx` lists "R3, R4, R117" as OMIT, but
  `reva_artix_bom.csv` lists R3/R4 as 15k. With them omitted, `SENSE` floats; the AD9215 datasheet defines
  only AGND-0.2 V (VREF = 1 V, 2 Vpp), VREF (0.5 V, 1 Vpp), a divider, or AVDD. If the part comes up in the 0.5 V
  mode, every full scale above **halves**. **Check:** measure the `VREF` pin (1.0 V expected).
- **[U] ADA4899 !DIS thresholds** vs the 74HC04/08 on +4.5 V with the amplifiers on +-4.5 V (datasheet not in the repo): are the
  disable levels referenced to the negative rail? A 0 V "low" could then still read as enabled
  (both buffers on, outputs fighting). Also the 3.3 V LVCMOS high into an HC input at Vcc = 4.5 V (VIH 3.15 V)
  has little margin. **Check:** scope `UNITY_EN` / `X2_EN` and the buffer outputs per gain setting.
- **[U] Divider accuracy** (the /5 offset measurement above suggests the source impedance matters more than the ratio error): 1 % resistors assumed (BOM tolerance not read) -> ~1 % ratio error per tap,
  plus the ADA4899 input resistance loading the /20 tap (47.5 kohm source; a few 0.1 %, datasheet value not in the repo). The /5 and /20 ratios are exact for the nominal
  values (200k/1M, 50k/1M); `Attenuator.xlsx` and `attenuator.asc` use the same 800k / 150k / 50k string
  (cross-checked 2026-12-05 20:35 UTC). The old `attenuation_mux.v` range table is not in the repo
  (`fpga/archive/` is absent), so no cross-check against it.
- **[U] Settle time:** `SETTLE_CYCLES` default 500,000 aclk = 5.7 ms at 87.5 MHz; reed + signal-relay
  datasheet operate/bounce times are not in the repo.

## Other blocks
- **No offset DAC:** the LTC2630 (U5) drives the AOUT BNC, see [DAC output](dac_ltc2630.md).
- **Reference:** AD1580 shunt reference.
- **Summing / offset:** `Voltage_summing.asc`.

## Simulations (`board/analog-sim/`)
| File | Covers |
|---|---|
| `Simulation/front_end.asc` (+ `.plt`) | full chain (800k/150k/50k string, ADA4899 x2 stage, AD8137 stand-in for the AD8132) |
| `Simulation/attenuator.asc` | divider network |
| `Simulation/single-to-dif.asc` | diff driver |
| `Simulation/ferrite bead.asc` | supply filtering |
| `DAC sim/DAC1.asc` | DAC output |

## Known issues
- ADA4899 input bias current too high for the attenuator impedance: **confirmed in effect, +296 mV at the BNC on /5** ([errata](errata.md)).
- DAC-out BNC not flush with board edge.
- No input protection, no compensation of the attenuator (bandwidth roll-off above ~100 kHz on /20 and /5, above), AFE reset state has both buffers disabled (all [S]/[D] above).

## Open questions
- Measure bandwidth, remaining zero offsets and absolute gain per range (needs hardware); replace the derived table in
  `software/oscope_main/apps/oscope_main_app/src/calib.h` with measured values (zero offsets of ranges 2 and 4 are in).
- What produces +224 codes on a floating input, and does the offset scale with the source impedance as modelled?
