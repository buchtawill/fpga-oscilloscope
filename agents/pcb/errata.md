---
title: Errata & Lessons Learned (rev A)
area: pcb
updated: 2026-11-27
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
| General | process | Verify all footprints before fab |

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
