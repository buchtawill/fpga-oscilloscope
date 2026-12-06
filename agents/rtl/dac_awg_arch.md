---
title: DAC arbitrary waveform generator (architecture)
area: rtl
updated: 2026-12-05 23:30 UTC
sources: [fpga/shared_ip/dac_awg/, fpga/shared_ip/common/rtl/spi_master.sv, docs/ltc2630fg_dac.pdf, board/eagle/reva_artix.sch, fpga/oscope_main/src/bd/system_bd.tcl]
---
# DAC AWG: `fpga/shared_ip/dac_awg`

Drives the [LTC2630 output](../pcb/dac_ltc2630.md). **Status (as of 2026-12-05 23:30 UTC): unit sim passing; in the
block design as `dac_awg_0` @ 0x44A2_0000 (exported to `system_bd.tcl`), bitstream built (WNS +0.257 ns merged main, 2026-12-05 21:33 UTC); core and `dac_awg_demo` validated on hardware by the user (2026-12-05, time not recorded); the loopback AOUT -> AIN -> VGA is validated too.** Demo app: `software/oscope_main/apps/dac_awg_demo` (HW-validated). Board 0 V code = 2063: [DAC output](../pcb/dac_ltc2630.md). Verification: [dac_awg verification](dac_awg_verif.md).
Runs on `ui_clk` (87.504375 MHz, the AXI clock), so there is no CDC.

## Files
| File | What |
|---|---|
| `rdl/dac_awg.rdl` | register map + exact sample formula (source of truth; `make regs` → `rdl/out/`, never committed) |
| `rtl/dac_awg.sv` | top: regblock, pacer, DDS + wavetable BRAM, AXIS stream input, gain/offset pipeline, status/IRQ |
| `rtl/ltc2630_ctrl.sv` | LTC2630-specific: 24-bit word `{cmd, 4'h0, code, 4'h0}`, frame priority, pending slot, sync |
| `../common/rtl/spi_master.sv` | **generic** SPI master (reusable): CPOL/CPHA, 1..MAX_BITS, half-period divider, CS gap, MISO |
| `rtl/dac_awg_wrapper.v` | Verilog-2001 wrapper for a BD module reference (s_axil, s_axis, irq, sync, dac_*) |
| `scripts/ooc_synth.tcl`, `scripts/regress.sh`, `scripts/gen_tb_regs.py` | same flow as [ad9215_capture](ad9215_capture_verif.md) |

Why the SPI is separate (decided 2026-12-05 by the user): the LTC2630 part is only the word format and the
choice of command. Bit timing is generic, so `spi_master` lives in `common/` with its own testbench. Another
SPI device only needs a new `*_ctrl`. Note: `oscope_top_project.tcl` globs `common/rtl/*.sv`, so
`spi_master.sv` is now added to `oscope_main` as an unused source (harmless).

## Datapath (all aclk)
```
 AXI-Lite ─ dac_awg_regs (PeakRDL)
 pacer: acc += RATE_INC, tick on carry (+ one tick at ENABLE rise / RESTART)
 tick ─> source: 0 DC_VALUE | 1 DDS wt[phase >> 20] (4096 x 16 BRAM) | 2 AXIS word (underflow = hold)
      ─> code = sat12(OFFSET + floor((s*GAIN + 2^16) / 2^17))   (DSP48: mult + add)
      ─> ltc2630_ctrl pending slot ─> spi_master (mode 0, 24 bit) ─> DAC_CS/SCK/SDI
 sync = !phase[31] of the sample now on the DAC (changes at that frame's CS/LD rise)
```
- **Reference: VCC (`DAC_CFG.REF_VCC` resets to 1; the intended design, user 2026-12-05 20:40 UTC)**, so AOUT =
  `DAC_VDD·(2·code/4096 − 1)` = ±3.3 V. s is signed Q15; `GAIN_Q13` 8192 maps ±1.0 to ±2048 codes = **±3.3 V**;
  negative gain inverts. `OFFSET.CODE` resets to **2048 = 0 V**, the idle and power-up code.
- **Power-up:** after reset the core sends `0111` (VCC reference), then `0011` + 2048 (sim: both done < 150 cycles
  after reset). Before that the DAC sits at zero scale (−3.3 V at AOUT) from power-on until the FPGA is configured.
- **Idle** (ENABLE 0 or burst done): the core holds `sat12(OFFSET)` and re-sends it only when it changes or after
  power-down. It waits for samples still in the pipeline.
- **DDS:** sample k = `wt[(PHASE_OFFSET + k·PHASE_INC) >> 20]`, `f_out = fs·PHASE_INC/2^32`, no interpolation.
  The CPU loads the table through `WT_ADDR` (auto-increment, wraps) / `WT_DATA` (external reg, 1-cycle BRAM read).
  Writes while playing are allowed (no double buffering).
- **Burst:** `BURST_COUNT` N > 0 stops after the N-th phase wrap; the sample whose step wraps is the last.
  Then IDLE + `BURST_DONE`. RESTART or a new ENABLE replays it.
- **Stream:** for sample sequences that do not fit or do not repeat within the 4096-entry wavetable (recorded audio,
  long arbitrary records, replaying a captured scope record). The CPU puts samples in a DDR buffer once; an AXI DMA
  (MM2S, cyclic) streams them in, so the CPU still touches no samples. `s_axis` (16 bit Q15, no TLAST), one word per tick. There is no FIFO inside: TREADY pulses for one cycle at
  the tick. The DMA MM2S + its buffering must keep TVALID up, otherwise UNDERFLOW (last value held, counted).
- **Overrun:** fs above the frame rate → the newest sample replaces the pending one, `OVERRUN` + count.
- **DAC_CFG:** `REF_VCC` change → `0111`/`0110` frame (0 = the DAC's internal 2.5 V, −3.3…+1.7 V, see [DAC](../pcb/dac_ltc2630.md)); `PDOWN` →
  `0100`, then no updates (samples dropped, not counted). Clearing it re-sends the current code (powers up, 18 µs).
  Priority: reference > power-down > sample > idle.
- IRQ (level): `IRQ_STATUS` (W1C) & `IRQ_ENABLE`: BURST_DONE, UNDERFLOW, OVERRUN, CLIP.

## Max update rate (from the datasheet, checked 2026-12-05 20:24 UTC)
Frame = `(2·24 + 1)·HALF_PERIOD + CS_GAP` aclk cycles. The defaults (1, 2) give **51 cycles = 583 ns → 1.716 MS/s**,
with SCK 43.75 MHz (≤ 50 MHz). Largest safe `RATE_INC = floor(2^32 / 51) = 84,215,045`.
| Limit | Rate | Notes |
|---|---|---|
| SPI, defaults | **1.716 MS/s** | t3/t4 ≥ 9 ns vs 11.43 ns half period (2.4 ns margin before board skew); t5 ≥ 10 ns vs CS_GAP 2 = 22.9 ns |
| DAC settling, 4.4 µs to 12 bits | ~230 kS/s at full accuracy for 1/4→3/4-scale steps | small steps settle faster |
| DAC slew, 1.0 V/µs (×2 after the amp) | full-scale sine ≤ ~125 kHz | `f_max = SR/(π·Vpp)` |

Useful signal bandwidth is still ~100 kHz. The SPI timing is in registers (`SPI_CFG`) so it can be slowed on hardware
if the 24.9 Ω series / SC70 edges misbehave.

## Resources (OOC, xc7a50t-1, 87.5 MHz, as of 2026-12-05 20:20 UTC)
670 LUT, 649 FF, 2 RAMB36, 2 DSP48; routed **WNS +2.968 ns, WHS +0.126 ns** (`make synth`, `build/ooc/`).

## HW/SW split
**The CPU never touches individual samples.** It configures, computes tables, and fills DDR buffers; RTL does the
pacing, generation and SPI. DDS mode needs no DDR traffic and no CPU time.

## BD integration (done 2026-12-05, see [MicroBlaze system](microblaze_system.md))
- `dac_awg_0` on ui_clk, `axi_periph` M07, pins G1/G2/F4 LVCMOS33 with `IOB TRUE` (`oscope_main.xdc`).
  `irq` and `sync` unconnected, `s_axis` tied to 0 (user decision: DDS only for now; irq can go on `irq_concat`
  In4 of the existing `axi_intc_0` later).
- IOB packing needed dedicated output flops in `spi_master` (the state flops had LUT feedback, Place 30-722);
  pins now lag the internal state by one clk, MISO sampled at the pin edge, m_valid with the pin CS rise.
- Stream mode: enable MM2S on `axi_dma_adc` or add a DMA (cyclic SG); re-check the video lock (another
  SmartConnect master next to the VDMA, see [status](../status.md)).
- Optional: `sync` → `ad9215_capture` `trig_in` so the scope can trigger on the AWG.

## Music
| Option | CPU | RTL | Use |
|---|---|---|---|
| PCM playback (stream mode) | load audio into DDR, start DMA | stream mode | samples, recorded music; 256 MB ≈ 45 min mono 16-bit at 48 kHz |
| CPU synth into a DDR ring | ~1,800 cycles/sample at 48 kHz, shared with drawing | stream mode | flexible, competes with the UI |
| **RTL synth (recommended, not built)** | note-on/off + sequencing | N voices time-multiplexed through one DDS + wavetable, ADSR, summed | chiptune-style, near-zero CPU |

Audio caveats: 12-bit (~74 dB ideal); no reconstruction filter (run at 8× and interpolate in RTL); output is DC-coupled
(±3.3 V): AC-couple and attenuate before line-in. Do not drive a speaker from the BNC.

## Open questions
- Reuse `axi_dma_adc` MM2S or add a DMA? Interrupt controller vs one shared input?
- DDS interpolation (linear between entries) and/or double-buffered wavetable (glitch-free table swaps)?
- ADA4899 output swing on ±4.5 V vs the ±3.3 V range ([unverified](../pcb/dac_ltc2630.md)).
- Calibration storage (no non-volatile storage decided).
