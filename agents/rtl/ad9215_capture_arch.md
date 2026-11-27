---
title: ad9215_capture architecture
area: rtl
updated: 2026-11-26
sources: [fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl, fpga/shared_ip/ad9215_capture/rtl/ad9215_capture_pkg.sv]
---
# ad9215_capture architecture

**Status (2026-11-26):** RTL implemented, compiles/elaborates clean (xsim 2024.1), OOC impl meets
timing at aclk 87.5 / adc_clk 100 MHz. No real testbenches yet (BFM self-test passes).

Front end controller for the [AD9215](../pcb/adc_ad9215.md) and the
[analog front end](../pcb/analog_front_end.md). Test plan: [verification](ad9215_capture_verif.md).
Replaces the legacy `adc_capture` ([custom IP](custom_ip.md)).

## Datapath
Diagram: [`docs/ad9215_capture_datapath.md`](../../docs/ad9215_capture_datapath.md) (Mermaid).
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
| 0x18 | ADC_CTRL | PDWN, OFFSET_BIN |
| 0x1C | WAKE_CYCLES.ACLK_CYCLES | default 700,000 (8.0 ms at 87.5 MHz aclk) |
| 0x20 | AFE | GAIN[1:0], ATTEN[1:0], K_50OHM, K_ACCPL_N |
| 0x24 | SETTLE_CYCLES.ACLK_CYCLES | default 500,000; started by any AFE write or the low-Z clamp |
| 0x28 | DECIM | DECIM_MODE (sample/avg/peak), AVG_COUNT_LOG2 (avg: 2^n samples), DECIM_FACTOR (sample/peak: per N samples) |
| 0x2C | TRIG_CFG | SOURCE (level/ext/sw), SLOPE (rise/fall/either), AUTO |
| 0x30 | TRIG_LEVEL | LEVEL_Q15, HYSTERESIS_Q15 |
| 0x34-0x40 | PRE_LEN, POST_LEN, HOLDOFF, AUTO_TIMEOUT (field NUM_SAMPLES) | defaults 2048, 2048, 0, 100,000 |
| 0x44 | ERR_STATUS | sticky W1C: CFG, DECIM_CFG, ARM_BUSY, AFE_WRITE, LOWZ_CLAMP |
| 0x48 | LOWZ_CLAMP_OR_COUNT.NUM_OR_SAMPLES | consecutive full-rate OR samples to fire the clamp, default 64 |
| 0x80 | TEST_CTRL.PATTERN_SELECT[3:0] | 0 ADC, 1 const, 2 ramp, 3 saw, 4 square, 5 triangle, 6 sine, 7 PRBS-15, 8-15 = ADC |
| 0x84 | TEST_PHASE_INC | DDS increment: f = inc x f_adc / 2^32 |
| 0x88 | TEST_AMPLITUDE.PEAK_AMPLITUDE_CODES | default 256 |
| 0x8C | TEST_DC | OFFSET_CODES (signed), CONSTANT_CODE (signed 10 bit) |
| 0x50-0x68 | REC_* | last complete record (header + trailer values), updated with REC_DONE; REC_COUNT.NUM_RECORDS (debug) |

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
- Test source adds 5 cycles latency in every pattern; its OR does not fire the clamp.
- OOC (xc7a50tftg256-1, `make synth`): 2,063 LUT, 3,369 FF, 16 RAMB36, 1 DSP; WNS +1.215 ns
  (adc_clk 100 MHz), +1.974 ns (aclk); report_cdc only Info + 1 expected warning (async trig_in).
  `scripts/ooc_synth.tcl` needs `auto_detect_xpm` or XPM CDC constraints are not applied.
> [!unverified] `K_50OHM_ON` polarity vs schematic. ADC/AFE I/O timing not constrained yet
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
