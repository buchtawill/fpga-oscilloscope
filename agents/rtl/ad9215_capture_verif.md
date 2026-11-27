---
title: ad9215_capture verification plan
area: rtl
updated: 2026-11-26
sources: [fpga/shared_ip/ad9215_capture/, fpga/shared_ip/ad9215_capture/verif/ad9215_bfm.sv, fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl]
---
# ad9215_capture verification

**Status (2026-11-27):** testbench implemented, `make regress` 20/20 PASS (BFM self-test + 19
runs, ~40 s with JOBS=8). 11/11 injected RTL mutations caught. No DUT bugs found.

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
backpressure_soak (40 random cfgs, TREADY 15-70 % + stall bursts). Every record gets the full
check: header, every sample, trigger index, trailer vs payload, TLAST, REC_*.
Coverage (cfg covergroup): soak 76-79 %; gaps (ext source, full depth, abort) covered by directed tests.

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
