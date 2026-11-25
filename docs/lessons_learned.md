# FPGA board design: lessons learned
- Verify all footprints before fabricating.
- Make sure to use consistent footprints, such as the Eagle 0402 vs Adafruit 0402
  - To keep the BOM shorter (dumbass)
- Make sure text isn’t mirrored
- C122, C121 text backwards
- PWRGD functionality wrong
- DAC out bnc not flush with board
- Add slide switch for power supply
- Switch BTN1 and BTN0 physical location
  - Place buttons further apart
- ADA4899 input bias too high
- Test points on ADC are too close together
- Don’t use USB mini B – plug falls out too much

## Tests to complete
- Waveforms of each power rail
- Typical currents for each power rail
- Waveform stages through the analog front end
