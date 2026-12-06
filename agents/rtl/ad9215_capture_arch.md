---
title: ad9215_capture architecture
area: rtl
updated: 2026-12-05 21:05 UTC
sources: [fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl, fpga/shared_ip/ad9215_capture/rtl/ad9215_capture_pkg.sv, fpga/shared_ip/ad9215_capture/rtl/ad9215_test_src.sv, fpga/shared_ip/ad9215_capture/rtl/ad9215_sine_lut.sv, fpga/shared_ip/ad9215_capture/scripts/gen_sine_lut.py]
---
# ad9215_capture architecture

**Status (2026-11-27):** RTL implemented and verified ([verification](ad9215_capture_verif.md)),
OOC impl meets timing at aclk 87.5 / adc_clk 100 MHz. Waveform generator (test patterns 8-10)
added 2026-11-27.

Front end controller for the [AD9215](../pcb/adc_ad9215.md) and the
[analog front end](../pcb/analog_front_end.md). Test plan: [verification](ad9215_capture_verif.md).
Replaces the legacy `adc_capture` ([legacy IP](legacy_ip.md)).

## Datapath
Diagram: [`docs/ad9215_capture_datapath.md`](../../docs/ad9215_capture_datapath.md) (Mermaid).
Block diagram (draw.io, 2 pages: datapath/clock domains, control/registers): [`ad9215_capture.drawio`](../../fpga/shared_ip/ad9215_capture/ad9215_capture.drawio) (generated 2026-12-05 18:07 UTC from rtl/ at 3007c1b).
`ad9215_adc_if` (50 MSPS, adc_clk) → offset binary to signed → `ad9215_test_src` → decimation → trigger → BRAM ring
(32K x 16, `DEPTH_LOG2`) → readout FSM → AXIS (header + samples, TLAST) → AXI DMA S2MM
(validated IP, out of TB scope). Registers: PeakRDL AXI4-Lite regblock on aclk; config is
snapshotted at ARM and sent to adc_clk over one `xpm_cdc_handshake`.

## HW / SW split
| Hardware | Software |
|---|---|
| Drive relays/gain from `AFE`; ARM waits for relay settle and ADC wake | Range choice (user V/div or Autoset between records) |
| AFE setting latched per record (one tag per record, not per sample) | Codes to volts with per-range calibration (VREF error up to ±35 mV) |
| Per-sample OR bit; per-record min/max/sum/OR count | Clipping display, invalid-measurement flags, average = sum / n |
| PDWN + wake timer | FFT etc. (CPU with FPU first; FFT IP later if needed) |

Legacy hardware auto-attenuation (`attenuation_mux.v`) is retired: relays settle in ms, so
gain cannot change within a record.

## Acquisition FSM (ring buffer)
1. **FILL**: write `PRE_LEN` samples, triggers ignored.
2. **WAIT_FOR_TRIGGER**: keep writing (wrap); triggers accepted after `HOLDOFF`.
3. **Trigger** at write address T: latch `start = (T - PRE_LEN) mod depth`, timestamp, flags.
4. **POST**: write `POST_LEN` samples (includes the trigger sample).
5. **DONE**: writes stop; readout sends header, then `PRE_LEN + POST_LEN` words from `start`.
   After TLAST the ring is released automatically (no SW action): back to IDLE, or FILL if
   `CONTINUOUS`.
ARM rejected (`ERR_STATUS.CFG`) if `PRE_LEN + POST_LEN > depth` or `POST_LEN = 0`.

Trigger: `in_wait_for_trigger & (force | src==LEVEL & level_edge | src==EXT & ext_edge | auto_en & timeout)`.
Level edge uses hysteresis (re-arm only past `level - HYST`). Runs on the decimated stream.

## Sample word (16 bit)
`[15:1]` signed, left-justified (10-bit code in `[15:6]`, averaging fills lower bits), `[0]` OR.

## Record packet (16-bit AXIS words, little-endian): header, samples, trailer
TLAST is always on the last trailer word, including on abort. Trailer offset = 32 + 2 x samples sent.

**Header, 32 bytes** (known at start of readout)
| Bytes | Field |
|---|---|
| 0-1 | flags: [5:0] AFE (actual pin state, incl. clamp), [7:6] DECIM_MODE, [8] AUTO_TRIG, [9] FORCED |
| 2-3 | seq |
| 4-7 | n_samples requested (PRE_LEN + POST_LEN) |
| 8-11 | pre_len (trigger sample index; default = half the record) |
| 12-19 | timestamp (adc_clk cycle of the trigger) |
| 20-21 | DECIM_FACTOR used |
| 22 | AVG_COUNT_LOG2 used |
| 23-31 | reserved (0) |

**Trailer, 24 bytes** (computed on accepted sample beats as they stream out; no second pass)
| Bytes | Field |
|---|---|
| 0-1 / 2-3 | min / max (OR bit masked). 0 samples sent: min 0x7FFE > max 0x8000 |
| 4-7 | overrange sample count |
| 8-15 | sum (signed 64-bit) |
| 16-19 | samples actually sent |
| 20-21 | status: [0] COMPLETE, [1] ABORTED, [2] ANY_OR |
| 22-23 | reserved |

Abort during samples: a presented beat is still sent, then the trailer (ABORTED, real count).
Abort during header: header finishes, 0 samples, trailer ABORTED. Abort during trailer: trailer
unchanged (COMPLETE). Any abort: no REC_DONE, REC_COUNT/seq/REC_* unchanged.

## Registers (`rdl/ad9215_capture.rdl`)
| Offset | Register | Contents |
|---|---|---|
| 0x00 | ID | 0xAD921501 |
| 0x04 | PARAMS | DEPTH_LOG2 |
| 0x08 | CTRL | ARM, ABORT, FORCE_TRIG (pulses), CONTINUOUS, OHSHIT_LOWZ_CLAMP (default 0) |
| 0x0C | STATUS | ACQ_STATE, ADC_READY, AFE_SETTLING, ARM_PENDING, BUSY |
| 0x10 / 0x14 | IRQ_STATUS / IRQ_ENABLE | REC_DONE, TRIG, OVR (W1C); ERR = OR of ERR_STATUS (read-only) |
| 0x18 | ADC_CTRL | PDWN, OFFSET_BIN (reset **0** = two's complement since 2026-12-05 21:05 UTC: the rev A board's AD9215 outputs two's complement, HW-verified) |
| 0x1C | WAKE_CYCLES.ACLK_CYCLES | default 700,000 (8.0 ms at 87.5 MHz aclk) |
| 0x20 | AFE | GAIN[1:0], ATTEN[1:0], K_50OHM, K_ACCPL_N |
| 0x24 | SETTLE_CYCLES.ACLK_CYCLES | default 500,000; started by any AFE write or the low-Z clamp |
| 0x28 | DECIM | DECIM_MODE (sample/avg/peak), AVG_COUNT_LOG2 (avg: 2^n samples), DECIM_FACTOR (sample/peak: per N samples) |
| 0x2C | TRIG_CFG | SOURCE (level/ext/sw), SLOPE (rise/fall/either), AUTO |
| 0x30 | TRIG_LEVEL | LEVEL_Q15, HYSTERESIS_Q15 |
| 0x34-0x40 | PRE_LEN, POST_LEN, HOLDOFF, AUTO_TIMEOUT (field NUM_SAMPLES) | defaults 2048, 2048, 0, 100,000 |
| 0x44 | ERR_STATUS | sticky W1C: CFG, DECIM_CFG, ARM_BUSY, AFE_WRITE, LOWZ_CLAMP |
| 0x48 | LOWZ_CLAMP_OR_COUNT.NUM_OR_SAMPLES | consecutive full-rate OR samples to fire the clamp, default 64 |
| 0x80 | TEST_CTRL.PATTERN_SELECT[3:0] | 0 ADC, 1 const, 2 ramp, 3 saw, 4 square, 5 triangle, 6 sine (ROM), 7 PRBS-15, 8 square (duty), 9 triangle (p2p), 10 sine (table), 11-15 = ADC |
| 0x84 | TEST_PHASE_INC | DDS increment, shared by 3-6 and 8-10: f = inc x f_adc / 2^32 |
| 0x88 | TEST_AMPLITUDE.PEAK_AMPLITUDE_CODES | patterns 3-6 only, default 256 |
| 0x8C | TEST_DC | OFFSET_CODES (signed 12 bit, patterns 3-6 and 8-10), CONSTANT_CODE (signed 10 bit) |
| 0x90 | TEST_P2P.PEAK_TO_PEAK_CODES[10:0] | patterns 8-10, default 512 |
| 0x94 | TEST_DUTY.HIGH_FRACTION_Q16[16:0] | pattern 8: high while phase[31:16] < value; 0 = always low, >= 65536 = always high; default 32768 |
| 0x50-0x68 | REC_* | last complete record (header + trailer values), updated with REC_DONE; REC_COUNT.NUM_RECORDS (debug) |

## Test waveform generator (patterns 8-10, added 2026-11-27)
Square with duty, triangle and table sine, configured in peak-to-peak codes. The legacy
patterns 3-6 (peak amplitude, ROM sine) are kept bit-exact for compatibility; 8-10 are the
recommended ones (3-6 could be retired later, the ROM sine costs ~100 LUT).
- **Frequency:** the one shared 32-bit phase accumulator (only one pattern is active, so
  per-generator accumulators buy nothing). f_out = TEST_PHASE_INC x f_adc / 2^32.
  Resolution f_adc / 2^32 = 11.6 mHz at 50 MHz (23.3 mHz at 100 MHz). Useful range
  0 (inc 0: DC, frozen phase) .. f_adc / 2 (inc 2^31: Nyquist, square/triangle alternate);
  inc > 2^31 aliases to f_adc - f (time-reversed waveform). Frequency changes are
  phase-continuous (accumulator never reset except by adc_clk reset).
- **Wave:** w in signed Q2.16 (18 bit, +1.0 = 65536), phase 0 = start of period:
  square `+1 while phase[31:16] < HIGH_FRACTION_Q16 else -1`; triangle `-1` at phase 0,
  `+1` at phase 1/2 (17 phase bits: q = {phase[30:15],0}, rising `q - 65536`, falling `65536 - q`);
  sine `sin(2 pi phase / 2^32)` from the quarter-wave table.
- **Scaling (1 DSP48, shared with patterns 3-6):** `v = OFFSET_CODES + floor(P2P x w / 2^17 + 1/2)`
  (round half up), computed 15 bit wide, then saturated to -512..511. Square/triangle extremes
  are exactly `offset + ceil(p2p/2)` and `offset - floor(p2p/2)`, so high - low = P2P. Code
  space is -512..511, so full scale without clipping is P2P 1023 with OFFSET -1. Legacy 3-6
  use the same multiplier: `amp x (w15 << 2)`, identical result.
- **OR / saturation:** per sample, OR = 1 exactly when that sample was clamped (like the ADC
  OR pin), any mix of offset and P2P; offset alone out of range (P2P 0, |offset| > 511) gives
  OR on every sample. The trailer OR count / ANY_OR / IRQ OVR follow. Test-source OR does
  not fire the low-Z clamp (unchanged).
- **Sine table (`rtl/ad9215_sine_lut.sv`, replaced the CORDIC 2026-11-27):** quarter-wave
  ROM, 1024 x 17 bit in one RAMB18, indexed by phase[29:20] (12 phase bits with the quadrant
  phase[31:30]). `ROM[i] = round(65536 sin((2i+1) pi / 4096))`: centred on the bins, so the
  mirrored index (quadrants 1, 3) is `~i`, no 1025th entry; values 50..65536, never exactly 0.
  Negated for phase[31] = 1. Latency 3 adc_clk (BRAM read, BRAM output register, unfold).
  Error vs sin: half a bin in phase (pi/4096 = 7.7e-4) + table rounding, so after scaling
  |code - (offs + p2p/2 sin)| <= 1/2 + p2p/2 (pi/4096 + 1/65536), i.e. +-1 code (P2P <= 1023).
  Contents: `rtl/ad9215_sine_lut.mem` ($readmemh, committed), generated by
  `scripts/gen_sine_lut.py` (no $sin in synthesis). The .mem is opened by name: OOC synth uses
  `read_mem`, the Makefile copies it into every xsim run dir; a missing / short file gives a
  sim `$error` (ROM[1023] != 0x10000).
  Why not the CORDIC: for a 10-bit output the 16-stage pipelined CORDIC (957 LUT / 889 FF)
  bought nothing visible; LUTs are the scarce resource (oscope_main at 60 %), BRAM is not
  (28.5 / 75), and the table costs 44 LUT / 18 FF + 1 RAMB18.
- **Alignment:** square/triangle use phase[31:15] delayed 3 clk (= table latency) so all three
  generators see the same phase: switching 8/9/10 is phase-coherent (a sine rising zero
  crossing lines up with the square rising edge). Table and delay run free (no enable), so a
  pattern switch has no warm-up.
- **Pipeline / latency:** pattern mux at s2 as before, so a PATTERN_SELECT change takes effect
  3 adc_clk after it reaches adc_clk; ADC passthrough latency stays 5 clk (trigger/timestamp
  alignment unchanged). The output sample of 8-10 uses the accumulator value 6 clk old
  (3-6: 4 clk); no observable effect besides a constant phase offset.
- **Config / CDC:** TEST_P2P and TEST_DUTY join `live_cfg_t` on the existing live
  `ad9215_cdc_hs` channel (re-sent continuously, the whole struct lands in one adc_clk cycle),
  so each register value changes atomically and glitch-free; values written in separate AXI
  writes may land in different handshake words (a few adc_clk of the intermediate mix).
  Reset values in the adc_clk `live_q` copy match the RDL defaults.
- **Reset:** adc_clk reset clears the phase accumulator and pipeline; no other enable.

## Implementation (fpga/shared_ip/ad9215_capture/rtl)
Register RTL + C header are build products: `make regs` generates them into `rdl/out/` (gitignored,
removed by `make clean`; sim/elab/synth regenerate on .rdl change). Needs PeakRDL from the repo
`.venv` (`requirements.txt`).
```
ad9215_capture_wrapper.v -> ad9215_capture
  aclk:    ad9215_capture_regs, ad9215_ctrl, ad9215_readout
  adc_clk: ad9215_adc_if -> ad9215_test_src -> ad9215_decim -> ad9215_trigger -> ad9215_acq; ad9215_lowz_det
  ring:    xpm_memory_sdpram (write adc_clk, read aclk, read latency 2)
  CDC:     ad9215_cdc_hs (xpm_cdc_handshake) x4: cmd+ARM snapshot, live cfg, ACQ_STATE, events;
           xpm_cdc_pulse (clamp), xpm_cdc_single (trig_in), xpm_cdc_async_rst
```
- Readout is one pass: header, samples, trailer. Stats are tallied on accepted beats (a
  running tally over the ring can't undo min/max, so they are not kept on adc_clk). BRAM reads
  start during the header, so samples follow without a gap.
- Release is internal: readout sends `CMD_RELEASE` after TLAST; continuous mode re-queues ARM
  with a fresh snapshot. ABORT during readout ends the packet with TLAST, no REC_DONE.
- Live config (OFFSET_BIN, test source, low-Z enable/count) crosses on its own handshake.
- Low-Z clamp: 32-sample cooldown between fires; k_50ohm forced to parameter `K_50OHM_ON`
  (default 1) while ERR_STATUS.LOWZ_CLAMP is set; header AFE field shows the actual pin state.
- Test source adds 5 cycles latency in every pattern (sample in to sample out); its OR does
  not fire the clamp.
- OOC (xc7a50tftg256-1, `make synth`, 2026-11-27, waveform generator with the sine table):
  2,176 LUT, 3,560 FF, 16.5 BRAM tiles (16 RAMB36 + 1 RAMB18), 1 DSP; WNS +1.050 ns (adc_clk
  100 MHz), +1.418 ns (aclk), WHS +0.100. Baseline HEAD b2a93e5: 2,065 LUT, 3,369 FF, 16
  RAMB36, 1 DSP, WNS +1.394 / +2.673 (delta +111 LUT / +191 FF / +1 RAMB18 / 0 DSP). The
  interim CORDIC version was 3,105 LUT / 4,421 FF / 16 RAMB36, WNS +1.026 / +1.649. Worst paths
  are pre-existing (adc_clk: acq cfg -> decim out_word; aclk: regblock readback), WNS moves
  are placement variance. report_cdc only Info + 1 expected warning (async trig_in).
- Integration (fpga/oscope_main): **done 2026-11-27** (`oscope_top_project.tcl` globs `rtl/*.mem`;
  existing project got both files; full bitstream built, synth log `Synth 8-3876 ... read
  successfully`, +103 LUT / +0.5 BRAM tile in the routed design, WNS +0.190). Original note:
  `ad9215_sine_lut.sv` is picked up by the
  `rtl/*.sv` glob of `oscope_top_project.tcl` on re-create, but **`rtl/ad9215_sine_lut.mem`
  must be added to the project too** (glob `rtl/*.mem` into `add_files`), else Vivado can't
  open it, the ROM is all zero and pattern 10 is DC at the offset (only a synth $readmem warning).
  An existing `oscope_main_proj` needs both files added. No port / BD change.
  `scripts/ooc_synth.tcl` needs `auto_detect_xpm` or XPM CDC constraints are not applied.
> `K_50OHM_ON = 1` agrees with the schematic (NPN2 non-inverting, K3 reed normally open as drawn; derived 2026-12-05 20:35 UTC, contact form not checked on hardware, see [front end](../pcb/analog_front_end.md)). The AFE reset value (GAIN = 0) disables both ADA4899 buffers: write GAIN = 1 or 2.
> [!unverified] ADC/AFE I/O timing not constrained yet
> (fine by margin at 50 MSPS; 100 MSPS needs input delays / phase-shifted clock or IDELAY).

## Decisions (2026-11-26)
- Ring release is automatic at end of readout; `CMD_RELEASE` removed from the package.
- ERR interrupt + `ERR_STATUS` added; `STATUS.CFG_ERR` moved to `ERR_STATUS.CFG`.
- `GAIN[1:0]` drives logic-level inputs (near-zero current). The settle timer restarts on any
  write to `AFE` (GAIN, ATTEN/k1k0, K_50OHM, K_ACCPL_N) and when the low-Z clamp closes the relay.
- Low-Z clamp: `CTRL.OHSHIT_LOWZ_CLAMP` (default off) lets HW close the 50 ohm relay after
  `LOWZ_CLAMP_OR_COUNT` consecutive OR samples; sets `ERR_STATUS.LOWZ_CLAMP`, relay stays
  forced until SW clears it.

## Future enhancements
- Two-stage DECIM (average 2^AVG_COUNT_LOG2, then sample/peak over DECIM_FACTOR) for long timebases.

## Open questions
- Trigger on full-rate stream with sub-window offset (better timing at high decimation).
- 50 ohm resistor power rating vs. the clamp (it absorbs the overvoltage while closed).
