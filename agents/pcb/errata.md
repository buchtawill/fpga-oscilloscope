---
title: Errata & Lessons Learned (rev A)
area: pcb
updated: 2026-11-25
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
| USB mini-B falls out | connectors | Use USB-C / micro-B |
| General | process | Verify all footprints before fab |

## Outstanding tests
- Waveforms of each power rail
- Typical current per rail
- Waveforms through each analog front end stage
