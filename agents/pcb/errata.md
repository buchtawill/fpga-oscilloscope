---
title: Errata & Lessons Learned (rev A)
area: pcb
updated: 2026-12-05 23:30 UTC
sources: [docs/lessons_learned.md]
---
# Errata & lessons learned: rev A

Canonical source: `docs/lessons_learned.md`. Mirror here with links to affected pages.

| Issue | Area | Fix for rev B |
|---|---|---|
| Inconsistent 0402 footprints (Eagle vs Adafruit) | BOM | Standardize footprints, shorter BOM |
| Mirrored silkscreen (C121, C122) | silk | Check text orientation before fab |
| PWRGD functionality wrong | [power](power.md) | Rework PWRGD chain |
| DAC-out BNC not flush | mech / [front end](analog_front_end.md) | Move to edge |
| No power switch | [power](power.md) | Add slide switch |
| BTN0/BTN1 swapped, too close | [pinout](fpga_pinout.md) | Swap and space |
| ADA4899 input bias too high | [front end](analog_front_end.md) | Pick lower-Ib op-amp / lower impedance |
| ADC test points too close | [ADC](adc_ad9215.md) | Space test points |
| USB mini-B falls out; poor seating breaks enumeration (2026-11-27) | connectors | Use USB-C / micro-B |
| **STM32F103 (U7) cannot be a USB host**: the J2 USB-A host port (`USB_HOST_DP/DN`) is wired to it, so it is unusable as built (STM32F103 is device-only) (as of 2026-12-05 23:30 UTC, user) | USB / MCU | STM32F105/107 (host-capable) or re-route J2 to a part that can host |
| **Uncompensated input attenuator** (no caps across R610-R617): amplitude rolls off above ~100 kHz on the /20 and /5 ranges (observed 2026-12-05 21:45 UTC; RC cause likely, not verified; user will simulate in LTspice) | [front end](analog_front_end.md) | Compensated attenuator (equal R*C per leg, trimmer) |
| **ADA4899 input bias vs divider source R**: +296 mV zero offset at the BNC on range 2 (/5), +30.3 codes; ~0.46 uA bias inferred (unverified model); floating input reads ~+224 codes (2026-12-05 23:45 UTC). Refines the "bias too high" item above | [front end](analog_front_end.md) | Lower-Ib / FET-input buffer ahead of or instead of the high-Z divider taps, or lower divider impedance |
| **ADC MODE strap does not match the schematic reading**: schematic strap (470R/1k, ~0.33 AVDD) reads as offset binary, the board outputs two's complement (2026-12-05 21:00 UTC); check resistor values / assembly | [ADC](adc_ad9215.md) | Verify R values; make the format selectable or documented |
| **Symbol vs fitted parts**: config flash U4 symbol says AT25SF128A, the fitted part is **S25FL128L** (user-confirmed 2026-12-05 22:20 UTC); ADC BOM/library say AD9215-65, the board carries -105 | BOM / library | Fix symbols and BOM |
| ADC `SENSE` R3/R4 marked OMIT (BOM conflict): VREF 1 V vs 0.5 V unverified | [ADC](adc_ad9215.md) | Measure VREF; fix BOM |
| General | process | Verify all footprints before fab |

Other facts about the rev A MCU (U7 STM32F103R6T7A, as of 2026-12-05 23:30 UTC, from the schematic and the user): rotary-encoder headers ROT1-3 (CLK/DAT/SW) are wired to the STM32, and there is an STM32 <-> FPGA SPI link plus 2 GPIO. Not used by any firmware yet.

## Bring-up notes
- **2026-11-27, FT2232H (FT1) USB/JTAG would not enumerate.** Cause: a **bad USB cable plus
  poor mini-B seating** on CN1. Symptoms: `usb3-port3: Cannot enable` (bad cable), then
  `device descriptor read/64, error -71` (marginal seating). Fix: known-good cable, plug fully
  seated. Afterwards: `0403:6010`, `/dev/ttyUSB0` (ch A, JTAG) + `/dev/ttyUSB1` (ch B, UART),
  hw_server sees cable "JWBUCHTA OSCOPE 000001A" and the xc7a50t (idcode 0362c093).
  Not a design fault: EEPROM, REF (12k), RESET#, D+/D- routing checked OK against the schematic.
  The RX LED (FT1 BCBUS3) flashing does not prove USB traffic; it also blinks on chip resets.
- > [!unverified] R105 (0R) ties USB VBUS (CN1) to the board +5V rail (also fed by the CON5V
  > jack), so with jack power the board back-drives the host's VBUS. Did not cause this failure;
  > consider an ideal-diode / no-stuff R105 on rev B.

## Outstanding tests
- Waveforms of each power rail
- Typical current per rail
- Waveforms through each analog front end stage
