---
title: dac_awg verification
area: rtl
updated: 2026-12-05 21:15 UTC
sources: [fpga/shared_ip/dac_awg/verif/, fpga/shared_ip/dac_awg/Makefile, fpga/shared_ip/common/rtl/spi_master.sv, docs/ltc2630fg_dac.pdf]
---
# dac_awg verification

Unit-level xsim testbench of [dac_awg](dac_awg_arch.md), the same structure as the
[ad9215_capture TB](ad9215_capture_verif.md): plain SV classes, no UVM.

## Results
| Run | Result | As of |
|---|---|---|
| `make regress JOBS=8 REPEAT=2` + tb_spi_master 2 seeds after the spi_master IOB output flops | **21/21 PASS** | 2026-12-05 21:00 UTC |
| `make regress JOBS=8 REPEAT=2` after the switch to the VCC-reference default | **21/21 PASS** | 2026-12-05 20:40 UTC |
| `make regress JOBS=8 REPEAT=3` from a clean build (final RTL + tests): tb_spi_master + 10 tests × 3 seeds | **31/31 PASS** | 2026-12-05 20:25 UTC |
| `make regress JOBS=8 REPEAT=4` (before the final spi_master cleanup / dac_cfg power-up case) | 41/41 PASS, ~2 min wall | 2026-12-05 20:15 UTC |
| Mutation check: 11 RTL bugs injected one at a time (rounding, saturation, command code, first tick, burst off-by-one, overrun flag, DDS address, underflow flag, power-down/held code, 2 SPI edge bugs) | 10 caught; 1 equivalent (MOSI changing after the last bit, harmless). The power-down mutation was missed at first, so test_dac_cfg gained the unchanged-idle-code release case | 2026-12-05 20:18 UTC |
| `make synth` (OOC) | WNS +2.968 ns, WHS +0.126 ns at 87.5 MHz | 2026-12-05 20:20 UTC |

## Structure (`fpga/shared_ip/dac_awg/verif`)
- `tb_top.sv`: aclk 87.504375 MHz, DUT `dac_awg` (WT_DEPTH_LOG2 12), launcher `+TEST= +SEED=`, watchdog.
- `tb_pkg.sv`: `axil_master`, `axis_src` (random TVALID %, handshake sampled at negedge), `env` (register helpers,
  wavetable shadow, NCO / DDS reference, sync monitor), `ref_code()` (formula in 64-bit integer math with an explicit floor).
- `ltc2630_model.svh`: **LTC2630 model built from the datasheet**. It decodes the command at the CS/LD rise, keeps the
  input / DAC register, power-down and reference state, and gives `vout()`. Every SPI edge is checked against
  t1-t7, t10 and the 50 MHz SCK limit (any violation = error). It logs each word (cycle, cmd, code, min SCK
  period / high / low).
- `tb_sva.sv` (bound): AXI-Lite response rules, no X on outputs, TREADY only in stream mode while running,
  SCK low while CS high, CS low ⇒ SPI busy.
- `tb_spi_master.sv`: standalone TB of the generic `common/rtl/spi_master.sv` (`make sim TB=tb_spi_master`). 3000 random
  frames per seed: all 4 modes changing between frames, 1-32 bits, garbage above `nbits`, H/G 0-5, back-to-back
  requests; a slave model per mode. It checks MOSI/MISO data, exact edge times (e·H), CS low (2N+1)·H, CS high = G of the
  previous frame (+H when CPOL changes), SCK never moving with CS, and m_valid.

## Tests (`verif/tests/`)
| Test | Checks |
|---|---|
| test_regs_smoke | RDL-derived reset values / RW / RO / singlepulse / unmapped (WT_DATA skipped) |
| test_powerup | 0111 (VCC reference) then 0011 + 2048 < 150 cycles after reset, then quiet; idle OFFSET changes send exactly one frame |
| test_dc | gain/offset/rounding/saturation corners + 60 random; CLIP flag + irq; idle code after disable |
| test_dds | random + sine tables, random rate/inc/phase/gain/offset: **every code, exact tick timing (ceil(k·2^32/rate)), sync**; inc 0; RESTART mid-run |
| test_wt_access | WT_ADDR auto-increment + wrap, upper bits ignored, random read/write |
| test_burst | sample count for N wraps (incl. partial first period, wrap on sample 1), idle, STATUS, IRQ, W1C, replay |
| test_stream | words in order (no gaps), run dry (hold + UNDERFLOW count/irq), random gaps (repeats == underflow count) |
| test_overrun | pacer above the frame rate: back-to-back frames, increasing sample index, drops == OVERRUN count; at the frame rate: none |
| test_dac_cfg | VCC reference after reset; 0110/0111/0100 frames, no frames while down, power-up on release (incl. unchanged idle code), priority |
| test_spi_timing | HALF_PERIOD/CS_GAP 0..255: exact SCK period / high / low, frame period (2·24+1)·H + G |

Run: `make test TEST=x [SEED=n]`, `make regress [JOBS=8] [REPEAT=n]`, `make sim TB=tb_spi_master`, `make waves TEST=x`.

## Bugs found by the TB (fixed, 2026-12-05)
- `spi_master`: a CPOL change between frames moved SCK at the same instant as the CS fall (a spurious edge).
  Now SCK moves to the new idle level first and CS falls one half period later.
- `dac_awg`: `WT_ADDR` did not wrap at the table depth. `16'(L'(a + 1))` did not truncate in xsim; replaced with
  an explicit L-bit signal.
- `dac_awg`: X on `rst` / `cpu_rd_ack` before the first clock fired the PeakRDL external-ack assertion; both now have
  init values (also valid on the FPGA).

## Pitfalls
- xsim: `$urandom(seed)` as a task is not supported (use `-sv_seed`). A variable with an initializer inside a
  static `initial` is initialized only once (declare it `automatic`).
- Mutation runs that restore a file with an old mtime leave make's compile stamp newer, so the next run uses the
  stale (mutant) build. Touch restored files.
- The board's series resistors / trace delays are not modelled: the timing checks are at the FPGA pins.

## Open
- No coverage collection; no test of `sync` into `ad9215_capture`. BD-level / hardware test pending.
