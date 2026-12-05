---
title: DAC arbitrary waveform generator (architecture plan)
area: rtl
updated: 2026-12-05 19:34 UTC
sources: [board/eagle/reva_artix.sch, fpga/oscope_main/src/bd/system_bd.tcl, agents/rtl/microblaze_system.md]
---
# DAC AWG: architecture plan (not built, as of 2026-12-05 19:34 UTC)

Drives the [LTC2630 output](../pcb/dac_ltc2630.md). Proposed core `fpga/shared_ip/dac_awg`, in the
[MicroBlaze system](microblaze_system.md) on `ui_clk` (87.504375 MHz, the AXI clock: no CDC).

## Max update rate
| Limit | Rate | Notes |
|---|---|---|
| SPI, SCK = ui_clk/2 = 43.75 MHz | **~1.68 MS/s** | 24 bits × 2 cycles + ~4 cycles CS high/setup ≈ 52 cycles = 594 ns |
| SPI, 50 MHz SCK (datasheet max, needs a 100 MHz clock + CDC) | ~1.9–2 MS/s | 480 ns + CS overhead; not worth the CDC |
| DAC settling (~4 µs, full-scale step, 12-bit) | ~250 kS/s for full accuracy on large steps | small steps settle faster |
| DAC slew (~1 V/µs at U5, ×2 after the amp) | full-scale sine ≤ ~125 kHz | `f_max = SR / (π·Vpp)` |

So: run the SPI at ~1.68 MS/s max, but treat **~100 kHz** as the useful signal bandwidth. DAC numbers are
[unverified](../pcb/dac_ltc2630.md) until the datasheet is added. The ADA4899 is not a limit.

## HW/SW split
Rule: **the CPU never touches individual samples.** The MicroBlaze is already busy drawing (see
[status](../status.md), vid_out lock issue). It configures, computes tables and fills buffers. RTL does pacing,
waveform generation and the SPI.

```
                 AXI-Lite regs
 CPU ──────────────┬─────────────────────────────────────────┐
                   v                                         v
 [sample pacer: 32-bit NCO tick] ──> [source mux] ──> [gain/offset, clamp] ──> [SPI 24-bit] ──> U5
                                      ├─ 0 DC register
                                      ├─ 1 DDS: phase acc + BRAM wavetable (CPU-loaded)
                                      ├─ 2 AXIS stream in  <── FIFO <── AXI DMA MM2S <── DDR buffer
                                      └─ 3 (later) N-voice synth: time-multiplexed DDS + envelopes
                                      sync/trigger pulse ──> ad9215_capture trigger (optional)
```

- **Sample pacer:** fractional NCO, `fs = ui_clk · RATE_INC / 2^32` (0.02 Hz steps), capped at the SPI frame rate.
  Exact standard rates (48 kHz) to within the NCO jitter of ±1 ui_clk cycle.
- **DDS mode (the AWG):** 32-bit phase accumulator, `f_out = fs · PHASE_INC / 2^32`; wavetable 4096 × 16
  in BRAM (2 RAMB36; 30/75 used as of 2026-11-29 19:28 UTC). CPU writes any shape through AXI-Lite (FPU makes
  computing it easy), RTL plays it forever: **no DDR traffic, no CPU load**. Add one-shot/burst count
  and a sync output that can trigger the scope.
- **Stream mode:** for waveforms longer than BRAM or not periodic (recorded audio, long arbitrary
  records). DDR buffer → AXI DMA MM2S (enable the MM2S channel on `axi_dma_adc`, or a second DMA; SG in
  cyclic mode so it loops with no CPU help) → 1K FIFO → pacer pops one sample per tick. Underflow holds the
  last value and sets a sticky flag. Bandwidth ≤ 1.68 MS/s × 2 B ≈ 3.4 MB/s: tiny, but it adds a
  SmartConnect master next to the VDMA, so re-check video lock.
- **SPI:** command 0011 (write and update) each sample. Power-up: write code 2703 (≈ 0 V) right after reset.
- **Gain/offset:** one DSP multiply-add per sample, using calibration so software works in volts.

## Music
| Option | CPU | RTL | Use |
|---|---|---|---|
| PCM playback (stream mode) | load audio into DDR (JTAG loader / UART), start DMA | stream mode | samples, recorded music; 256 MB ≈ 45 min mono 16-bit at 48 kHz |
| CPU synth into a DDR ring (stream mode) | ~1,800 cycles/sample at 48 kHz, shared with drawing | stream mode | flexible, competes with UI |
| **RTL synth (recommended)** | note-on/off + sequencing only | N voices (e.g. 8) time-multiplexed through one DDS + wavetable, ADSR, summed | chiptune-style, near-zero CPU |

The RTL synth is the DDS mode extended to several phase accumulators, so build the DDS first.
Audio caveats: 12-bit (~74 dB ideal); no reconstruction filter, so run the DAC at 8× (384 kS/s) with
linear/CIC interpolation in RTL to push images above ~300 kHz. The output is DC-coupled at about 5 Vpp
centred at −0.8 V: AC-couple and attenuate before line-in. Do not drive a speaker from the BNC.

## Open questions
- Reuse `axi_dma_adc` MM2S or add a DMA? Is the single interrupt input enough (vs `axi_intc`)?
- Wavetable size/width (4096 × 12 vs 16) and whether to interpolate in DDS mode.
- Calibration storage (no non-volatile storage for it decided yet).
