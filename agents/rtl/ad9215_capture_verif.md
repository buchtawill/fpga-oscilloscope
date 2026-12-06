---
title: ad9215_capture verification plan
area: rtl
updated: 2026-11-27
sources: [fpga/shared_ip/ad9215_capture/, fpga/shared_ip/ad9215_capture/verif/ad9215_bfm.sv, fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl]
---
# ad9215_capture verification

**Status (2026-11-27):** testbench implemented, `make regress` 25/25 PASS (BFM self-test + 24
runs incl. the 5 waveform generator tests, ~2.5 min with JOBS=8). 11/11 injected RTL mutations
caught (+5/6 for the generator, see below). No DUT bugs found.

## Decisions
- xsim + plain SystemVerilog classes (no UVM, no cocotb: xsim ships with Vivado; XPM CDC and
  4-state X propagation are simulated for real). Verilator only for lint.
- Unit scope only: AXI DMA is validated IP; the TB ends at an AXIS sink. L3/L4 dropped.
- SVA in RTL + `verif/tb_sva.sv` (incl. `a_wstrb_full`: every AXI-Lite write is 32-bit).

## Structure (fpga/shared_ip/ad9215_capture)
- `verif/tb_top.sv` (clocks, DUT, BFM, watchdog, `+TEST=` launcher), `tb_if.sv`, `tb_pkg.sv`
  (axil_master, axis_sink, record_parser, ref_model, scoreboard, env, cfg + covergroup),
  `tb_sva.sv`, `tests/test_base.sv` + one `tests/test_*.sv` per test.
- Generated (never committed): tb register package from the RDL (`scripts/gen_tb_regs.py`,
  into `rdl/out/`), `build/test_list.svh` (factory from `tests/`).
- ref_model is independent of DUT internals: expected records from BFM pin activity or the
  test-source registers modelled in SV.
- Run: `make test TEST=x [SEED=n] [DEPTH=15] [PLUSARGS=...]`, `make regress [JOBS=n]`,
  `make tests`. Logs in `build/logs/`. Default ring depth 12 for speed; ramp_record,
  decim_sample, continuous also at 15.

## Tests
regs_smoke, ramp_record, trigger_level, trigger_ext, trigger_auto, decim_sample, decim_avg,
decim_peak, test_src_patterns, continuous, abort, errors, afe_settle_wake, lowz_clamp, irq,
wavegen_e2e, wavegen_square, wavegen_triangle, wavegen_sine, wavegen_switch,
backpressure_soak (40 random cfgs, TREADY 15-70 % + stall bursts). Every record gets the full
check: header, every sample, trigger index, trailer vs payload, TLAST, REC_*.
Coverage (cfg covergroup): soak 76-79 %; gaps (ext source, full depth, abort) covered by directed tests.

## Waveform generator tests (patterns 8-10, 2026-11-27)
Ref model: bit-exact integer model of square/triangle/table sine in `ref_model.gen` (sine
table rebuilt in the TB with `$sin`, independent of the .mem, so it checks the file); the DDS phase
search and every random test (soak) then cover 8-10. Independent checks on top, from real math:
- `test_wavegen_e2e`: registers -> ARM -> AXIS record; square: period from edges, duty,
  high/low = offset +- p2p/2; triangle: period, min/max, slope; sine: fit phase, every sample
  within +-1 code of `floor(offset + p2p/2 sin(2 pi (ph0 + i inc)/2^32) + 1/2)` and within
  the analytic table bound `|code - (offset + p2p/2 sin)| <= 1/2 + p2p/2 (pi/4096 + 1/65536)`;
  >= 60 % exact (grid phases sit on bin edges, so the half-bin error is always present:
  measured 75-100 % exact).
- `test_wavegen_square` / `_triangle` / `_sine`: inc 0 / 1 / 2^31, duty 0 / 1 / 65535 / 65536 /
  0x1FFFF, p2p 0 / 1 / 1023 (offset -1, no OR) / 2047 (OR both rails), offset +-2047 (all OR).
- `test_wavegen_switch`: mid-record P2P change and 8<->10 switch (record = prefix of config A +
  suffix of config B at one common phase, exactly one switch point); mid-record PHASE_INC
  change is phase-continuous (prefix inc A, suffix inc B from the switch phase); pattern and
  frequency changes between records without re-arm.
- `test_test_src_patterns`: reserved range is now 11-15; `test_regs_smoke` unmapped probe
  0x90 -> 0x98.
- Off-grid TEST_PHASE_INC (inc 1, 2^32 - 1) uses `wg_record_inc` (header/trailer only, phase
  leaves the grid for the rest of the run, so it is the last step of a test).
- Helpers in `tests/test_base.sv`: `wg_cfg`, `wg_record`, `wg_record_inc`, `wg_ideal`,
  `wg_real_check` (picks the most-exact grid phase: neighbours also fit within +-1).
- Results (table sine): all 5 PASS; real-math max error 1 code. Mutations: phase delay off by
  one, no quadrant mirror, table entry +2000, short .mem (sim `$error`), duty `<=`,
  saturation OR dropped: all caught; a table entry +1 LSB (Q16) is below the 10-bit output
  resolution, so no test can see it. (CORDIC version, retired: same tests, 5/6 caught.)
- The .mem is copied into each `build/run/<test>` dir by `make test` (`$readmemh` is relative
  to the xsim cwd).
- The soak (`acq_cfg`) now also draws patterns 8-10 (p2p, duty random); cp_kind bins 0-10.

## xsim 2024.1 bugs hit (workarounds in tb_pkg.sv)
- `q--` on a `longint` class member truncates to 32 bits; use `-= 1`.
- `dist` weights ignored in multi-variable randomize; pick value classes in `pre_randomize()`.
- `wait()` on a function call never wakes; poll instead.
- Parallel runs of one snapshot collide in `xsim.dir/<snap>`; each run gets its own copy.
- `edge`, `nor` are keywords; `$` as a covergroup bin bound on `int unsigned` breaks the bin.

## Behaviour tested as implemented (spec was silent)
ARM with both length and DECIM invalid reports CFG only; LOWZ count 0 acts as 1; FORCE while
ARM pending is kept, while idle ignored; AFE write during readout doesn't set AFE_WRITE;
ABORT in continuous mode leaves CONTINUOUS set but nothing re-arms.

## Open
- seq 16-bit wrap untested; coverage not merged across tests; depth-15 soak only by hand.
- Python golden-vector post-processing not used (SV ref model was enough so far).
