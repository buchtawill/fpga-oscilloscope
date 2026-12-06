---
title: oscope_main_app (architecture)
area: sw
updated: 2026-12-06 00:30 UTC
sources: [software/oscope_main/apps/oscope_main_app/, software/oscope_main/scripts/vitis_common.py, fpga/shared_ip/ad9215_capture/rdl/ad9215_capture.rdl, fpga/shared_ip/ad9215_capture/rtl/ad9215_readout.sv, fpga/oscope_main/src/bd/system_bd.tcl]
---
# `oscope_main_app`: full-datapath self test with a scope screen

(Renamed from `oscope_self_test` 2026-12-05 21:10 UTC; old log entries keep the old name.)

**Run mode (HW-validated by the user 2026-12-05, git 7640e87 / a95814c / 91d76cb; time not recorded):** one ELF, the sample source is chosen at run time:
`make run APP=oscope_main_app MODE=<self_test|real>`, default **real** via the Makefile (changed 2026-12-05 22:35 UTC; the ELF itself still boots self_test if run without a mode write, e.g. plain xsdb) (`runmode.[ch]`).
- `self_test`: ad9215_capture test generator (2 s sine/square/triangle cycle, "2 Vpp = 512 codes", 1 V/div): the old behaviour.
- `real`: ADC passthrough (`TEST_CTRL.PATTERN_SELECT = 0`), AFE 1 Mohm / DC / `APP_AFE_RANGE`, per-range calibration. See *ADC mode*.
- Mechanism: global `volatile uint32_t g_run_mode` in initialised `.data` (default `RUN_MODE_SELF_TEST` = `0x4D4F4400`; `real` =
  `0x4D4F4401`; "MOD"+n magic). `run_app.tcl` looks the address up with `riscv64-unknown-elf-nm` (0x8000b90c in the 2026-12-05 build) and
  `mwr`s the word after `dow`, before `con`, reads it back. Any other value: `WARN`, falls back to self_test. `CAL_VOLTS_PER_CODE/_DIV`
  (calib.h) are run-time expressions of `run_src_adc()`. Boot log `INFO run mode ...`; panel title `FPGA OSCOPE  SELF TEST|REAL (ADC)`; UART report `src=TEST|ADC`.
- The draw-only / stress variants have no capture: `run_src_adc()` is always 0 there, `MODE` is accepted (written) and ignored.
- No compile switch any more (`APP_SAMPLE_SOURCE_ADC` and the `_testsrc` variant are gone); the JTAG write is the only selector.

Bare-metal MicroBlaze V app (`software/oscope_main/apps/oscope_main_app`) that exercises the
whole sample path of the [datapath](../rtl/datapath.md) with the
[ad9215_capture](../rtl/ad9215_capture_arch.md) test sine, and shows it as an oscilloscope
screen on the 1080p60 VGA output ([video pipeline](../rtl/video_pipeline.md)).
Build / run: [Vitis flow](vitis_flow.md) (`make oscope_main_app`, user runs `make run APP=oscope_main_app [MODE=real]`).

**Status (as of 2026-12-06 00:30 UTC; defaults re-checked against `app_config.h` / `calib.h`):** zero cal now applied to trace, measured volts and trigger (see *Zero calibration*); runs on hardware in both modes (self_test end to end, real ADC, and the AOUT -> AIN loopback with the DAC sweep), video locked (`vlock lost=0`); see [status](../status.md) and *Status* below. Current defaults (`app_config.h`): real mode, **500 us/div**, decim 200 (250 kS/s), 1250-sample records (625/625), AUTO_TIMEOUT 12,500 samples (50 ms), default AFE range **2** (/5 x1, 10 Vpp, 1.25 V/div), self_test source 1 kHz, `APP_VIDEO_DEBUG` 0 (the draw-only / stress variants turn it on), record timeout derived from the trigger settings.

```
ad9215_test_src (self_test) or ADC (real)                       adc_clk 50 MHz
  -> ad9215_decim (sample, /200 -> 250 kS/s; draw-only variants /40)
  -> ad9215_trigger (level 0, rising, hyst 8 codes, AUTO 50 ms)
  -> ring (32K) -> readout: AXIS 16 bit, 1 packet/record (32 B hdr + 1250 x 2 B + 24 B trl = 2556 B)
  -> axi_dma_adc S2MM (simple mode, polled)  -> DDR record buffer (ping-pong A/B)
  -> MicroBlaze: invalidate, parse (record), check, measure, draw trace + stats
  -> framebuffer 0x8100_0000 (BGR24)  -> axi_vdma_0 MM2S (1 frame store) -> vid_out -> VGA
```

## Modules (all in `src/`, flat: the empty_application CMake uses `aux_source_directory`, not recursive)
| Module | Files | Depends on | Xilinx headers? | Job |
|---|---|---|---|---|
| `app_config` | `app_config.h` | - | no | every tunable: f_adc, test sine, decimation, record length, trigger, timebase, V/div, colours, update periods |
| `runmode` | `runmode.[ch]` | app_config | yes | `g_run_mode` word (patched by run_app.tcl), `run_mode_valid()`, `run_src_adc()` |
| `calib` | `calib.h` | app_config, runmode | no | **`CAL_VOLTS_PER_CODE` / `CAL_VOLTS_PER_DIV`** (the one codes-to-volts place) and the AFE range table `cal_ranges[]` (ADC source: derived from the schematic, uncalibrated; test source: 2 V / 512 codes, 1 V/div) |
| `ddr_map` | `ddr_map.h` | xparameters | yes | fixed DDR buffers (framebuffer, background copy, record buffers) |
| `log` | `log.h` | xil_printf | yes | `INFO/WARN/ERROR [oscope_main_app::<func>]` macros |
| `systime` | `systime.[ch]` | `rdtime` CSR | yes | 64-bit CPU-clock time (87.5 MHz `time` CSR, wrap-extended), us/ms helpers |
| `video` | `video.[ch]` | XAxiVdma, axi_gpio_vid | yes | VDMA MM2S start (color_bars sequence), framebuffer geometry, one-line vid_out status |
| `gfx` | `gfx.[ch]`, `font8x13.[ch]` | - | no | BGR24 surface: pixel, h/v line, rect, line (Bresenham), text (scale n, opaque/transparent), surface copy |
| `fmt` | `fmt.[ch]` | - | no | tiny string builder (no printf floats on xil_printf): ints, fixed-point floats, padding |
| `capture` | `capture.[ch]` | generated `ad9215_capture_regs.h` | yes | ad9215_capture init / test sine / decim / trigger / lengths / ARM continuous / stop+drain |
| `adc_dma` | `adc_dma.[ch]` | XAxiDma | yes | S2MM reset, arm(addr, len), poll done / error, bytes received |
| `record` | `record.[ch]` | - | no | parse + validate one packet: header, sample pointer, trailer; word -> code |
| `measure` | `measure.[ch]` | `calib.h` | no | min/max/mean codes, Vpp (V), frequency (rising crossings with hysteresis, interpolated) |
| `scope_ui` | `scope_ui.[ch]` | gfx, fmt, calib, app_config | no | layout, graticule, background snapshot, per-column trace update, stats panel (changed cells only) |
| `dac_seq` | `dac_seq.[ch]` | generated `dac_awg_regs.h`, systime, fmt | yes | real mode only: non-blocking AOUT sequencer (below); compiled out of draw-only / stress variants (`APP_DAC_SEQ`) |
| `main` | `main.c` | all | yes | boot code, init order, record loop, error counters, timing, UART report |

Modules marked "no" include only `<stdint.h>`/`<string.h>` and their peers, so they compile on the
host: `apps/oscope_main_app/test/` builds them with the host gcc into `host_sim`, which feeds a
synthetic record (same packet layout as the IP) through record -> measure -> scope_ui and writes
the framebuffer as a PPM screenshot (layout check without hardware).

### Build integration (`scripts/vitis_common.py`, `APP_BUILD_OPTIONS`)
- Copies `fpga/shared_ip/ad9215_capture/rdl/out/ad9215_capture_regs.h` (PeakRDL build product;
  `make -C fpga/shared_ip/ad9215_capture regs` if missing) into the component's `src/` at create
  time, so the app includes it by name and register offsets are never hand-copied.
- Sets `USER_COMPILE_OPTIMIZATION_LEVEL` to `-O2` (template default `-O0`: the per-pixel drawing
  loops would be ~3-5x slower) and `_STACK_SIZE` to 0x4000 in the generated `lscript.ld`
  (template 0x400 = 1 KB).
- Not tracked by the Makefile: a regenerated register header only reaches the app on the next app
  rebuild (touch a file in `src/` or run `make oscope_main_app` after `make regs`).
- Register access: `Xil_In32/Out32(base + offsetof(ad9215_capture_regs_t, REG))` plus the
  `_bm`/`_bp` field macros. Never dereference the generated struct: it is `__packed__`, so GCC
  would emit byte accesses on RV32.

## Calibration variants `oscope_adc_zero_avg` and `oscope_adc_noise` (built 2026-12-05 22:54 UTC; HW-run 2026-12-05, results below)
Replace the single `oscope_adc_zero` of 22:33 UTC. Both are `APP_ADC_ZERO=1` plus one flavour flag and an `APP_AFE_RANGE` (`oscope_adc_noise` 4; `oscope_adc_zero_avg` currently **2**, /5 x1, 10 Vpp; `variants.txt`) (`variants.txt`);
input grounded (BNC shorted or a 50 ohm cap): `make run APP=oscope_adc_zero_avg` / `make run APP=oscope_adc_noise` (no `MODE`: the Makefile only passes it for `oscope_main_app%`; both force real mode, a given `MODE` is warned about and ignored).
- Common: normal scope app (screen, capture, DMA, panel) with run mode forced REAL (`g_run_mode` ignored, logged at boot), AFE range per variant (`APP_AFE_RANGE`: noise 4 = /1 x1, 2 Vpp, 1.953 mV/code; zero_avg 2; both 1 Mohm, DC), DAC untouched (`APP_DAC_SEQ 0`), pattern cycle off, pre/post 625/625 = 1250-sample records, **AUTO_TIMEOUT = ~1 ms of samples** (the trigger is irrelevant, records stream back to back).
- Statistics (`zero_stats.[ch]`, pure C, host-tested): every sample of every clean record goes into a window accumulator (int64 sum, uint64 sumsq, count, min, max; `frac_bits` selects the unit), one extra integer pass per record, accumulators + histogram `SCOPE_HOT_DATA` (LMB). Every `APP_ZERO_WINDOW_MS` (5000) one UART line + a `hist` line (8 bins round(mean)-3..+4, `other=` outside) + panel section; total = cumulative since start. mV = codes x `CAL_VOLTS_PER_CODE` (uncalibrated 1.953 mV/code: a nonzero mean is the offset to calibrate). pp = max - min.
- **`oscope_adc_noise`** (`APP_ZERO_NOISE=1`): sample mode, DECIM_FACTOR 1 -> 50 MS/s, 1250 samples = 25 us = 2.5 us/div, AUTO_TIMEOUT 50000 samples. Integer codes (`frac_bits 0`). UART `noise: win mean=+4.123 codes (+8.05 mV) rms=0.81 codes (1.58 mV) pp=5 codes (9.77 mV) enob=8.4 min/max=2/7 n=... | total ...`; panel header `NOISE FLOOR` (window mean / rms / pp / min-max / ENOB / n, total mean / rms). ENOB = `10 - log2(rms / 0.28868)` clamped to 10. Histogram bin = code.
- **`oscope_adc_zero_avg`** (`APP_ZERO_AVG=1`): `DECIM_MODE` 1 (average), `AVG_COUNT_LOG2` 10 -> 1024 samples per word, 50 MS/s / 1024 = 48.83 kS/s (`APP_SAMPLE_RATE_HZ` = 48828, integer), AUTO_TIMEOUT 49 samples (~1 ms). Word = `{sample[14:0], ovr}`; the averaged value in 1/32-code units is `(int16_t)word >> 1` (`ad9215_decim.sv` `avg_norm`: n > 5 -> acc >>> (n-5) rounded, 15-bit saturated), so the accumulator runs in 1/32-code units (`frac_bits 5`; 32-bit sum exact per 8192-sample chunk, v^2 in uint64; histogram bin = floor(code)) and the mean keeps sub-LSB resolution; results are converted to codes once per window (mean 3 decimals, pp / min / max 3 decimals, no ENOB). UART prefix `zero(avg1024):` plus a note line: **rms / pp / min / max are of the 1024-averaged samples, not the raw noise floor** (use `oscope_adc_noise` for that); panel header `ZERO LEVEL (AVG 1024)`, row 4 `(avg of 1024)`.
  Display: 1250 samples = 25.6 ms -> **2.56 ms/div** (not 1-2-5; the screen code computes samples/screen = 10 x time/div x rate, so 1250 samples fill it; label prints `2560 us/div`). Trace drawing / measure use `rec_word_code` = word >> 6 = integer codes (fine for drawing). The panel `Rate` row reads `0.049 MS/s (/1024)`.
- `capture_cfg_t` gained `decim_mode` / `avg_log2` (every other build: sample mode, log2 0, as before); `capture_configure` writes them to DECIM.
- **Record timeout fix (2026-12-05):** HW showed constant record timeouts and few wfm/s with the old `oscope_adc_zero`: a grounded input never crosses the trigger hysteresis, so every record waits for the auto trigger (AUTO_TIMEOUT 12500 samples = 50 ms at 250 kS/s, plus pre/post fill) while `APP_RECORD_TIMEOUT_US` was a fixed 50 ms. Now `APP_RECORD_TIMEOUT_US` (all builds) = 2 x (PRE + AUTO_TIMEOUT + POST) / sample rate + 20 ms (64-bit intermediate in `app_config.h`): oscope_main_app 130000 us, oscope_adc_zero_avg 73207 us, oscope_adc_noise 22050 us.
- **HW results (user, 2026-12-05):** zero offsets, BNC shorted: range 4 (/1 x1) **-6.981 codes** (-13.6 mV), range 2 (/5 x1) **+30.329 codes** (+296 mV at BNC; earlier run +30.404, repeatability ~0.08 code); both stored in `calib.h` `cal_zero_offset_codes[]` (ranges 0, 1, 3, 5 not measured). `APP_ZERO_APPLY_CAL` 1 (default, all real-mode builds) subtracts the stored offset (validated in the calibration apps: corrected mean -0.12 codes; now also in `oscope_main_app`, see *Zero calibration*). Floating BNC on range 2 reads ~+224 codes (open question, [front end](../pcb/analog_front_end.md)).
  Noise floor (`oscope_adc_noise`, range 4, shorted, 50 MS/s raw, `logs/oscope_cal.log`, 2026-12-06 00:05 UTC log stamp): rms 0.48 codes (0.94 mV), pp 4 codes, ENOB 9.3, nf = 20 log10(rms / 362.04 codes) = **-57.6 dBFS** (ideal 10-bit -61.96), ~77 % of samples in one code, 115 wfm/s, tmo=0, `vlock lost=0` (the extra stats pass keeps the video locked). The panel / UART now print `nf=` in dBFS.

## DAC pairing (MODE=real, HW-validated 2026-12-05; timebase since changed to 500 us/div)
- **Timebase (full app, since 2026-12-05 22:25 UTC):** 500 us/div, 5 ms screen, decim 200 = 250 kS/s, pre/post 625/625 (1250 samples = 1 px/sample), AUTO_TIMEOUT 12,500 samples (50 ms, > one 100 Hz period). self_test source 1 kHz (5 periods on screen). (Earlier today: 50 us/div / 2.5 MS/s, 10 kHz test source.) Draw-only variants keep 1.25 MS/s / 100 us/div.
- **`dac_seq.[ch]` (MODE=real only):** the `dac_awg_demo` sequence on AOUT while the scope captures AIN (cable AOUT -> AIN). `dac_seq_init()` after capture config (ID `0xDAC26301` check; mismatch = WARN, scope runs without DAC), `dac_seq_poll(now)` once per main-loop pass. Parameters come from elapsed time (not step counts), so a ~10 ms pass does not slip the schedule; PHASE_INC / GAIN written only on change. Per waveform 20 s (sine, square, triangle, repeat); the real-mode sweep is **100 Hz -> 10 kHz** (`F_START`/`F_STOP`, since 22:25 UTC; the `dac_awg_demo` app keeps 1 -> 100 kHz). `OFFSET_0V` = **2063** (board-calibrated 0 V at AOUT, [DAC output](../pcb/dac_ltc2630.md)). Waveform change: amp 0, CTRL not enabled (0 V), table reload (sine table cached at init), enable. UART: one INFO line per segment start + error/frames line per waveform; panel "DAC sine 12.3 kHz 100%" line, report ` dac=sine/12.3kHz/100%`.
- Build: `APP_BUILD_OPTIONS["oscope_main_app"]` also copies `fpga/shared_ip/dac_awg/rdl/out/dac_awg_regs.h` (`make -C fpga/shared_ip/dac_awg regs`). Host test excludes `dac_seq.c` (Xilinx headers).
- AOUT is up to ~6.6 Vpp unloaded; with the default range 2 (10 Vpp full scale) that is ~675 codes. Amplitude roll-off above ~100 kHz on the /20 and /5 ranges (uncompensated divider, see [front end](../pcb/analog_front_end.md)).

## Zero calibration in the main app (code checked 2026-12-06 00:30 UTC: `calib.h`, `main.c`, `scope_ui.c`, `measure.c`; user-validated on HW 2026-12-06)
- `cal_zero_offset_codes[range]` (measured: range 2 +30.329, range 4 -6.981 codes; others 0 = not measured) is applied in real mode when `APP_ZERO_APPLY_CAL` (default 1) via `CAL_ZERO_CODES`. Raw `*_code` fields stay raw.
- Applied to: the drawn trace (`scope_ui` `zero_q16` pixel shift), measured volts (`measure.c` min/max/mean), the trigger-level text and the panel `HW trl` min/max.
- Hardware trigger: `main.c` programs `APP_TRIG_LEVEL_CODES + round(CAL_ZERO_CODES)` (the trigger compares raw codes), so 0 V (corrected) is the trigger level.
- Panel fix (2026-12-05 23:55 UTC): blank panel rows were skipped, so the DAC row appearing after the first draw shifted the layout and left stale headers / a duplicate Uptime. Blank and trailing rows are now cleared; `host_sim` checks shifted panel == fresh draw.

## ADC mode (`MODE=real`; HW-validated 2026-12-05)
Bring-up order in `main.c` (all before ARM): `capture_quiesce` -> `capture_configure` (ADC_CTRL = PDWN 0 + OFFSET_BIN `APP_ADC_OFFSET_BIN` = **0**: the rev A AD9215 outputs two's complement, HW-verified 2026-12-05 21:00 UTC;
AFE register from the range table; TEST_CTRL.PATTERN_SELECT = 0; decim / trigger / lengths as before) ->
`capture_adc_wait_ready(100 ms, +10 ms margin)` polls STATUS.ADC_READY and !AFE_SETTLING (error message with STATUS/ERR and halt
`FA12` on timeout) -> DMA arm -> `capture_start`. There is no "ADC clock enable" bit: the ODDR clock to B4 runs from reset.
ADC_READY needs the 8 ms wake timer from reset / PDWN release; the AFE write restarts the 5.7 ms relay settle timer.

| Setting | Value (default) | Where |
|---|---|---|
| source | ADC passthrough | `g_run_mode` = real (the pattern cycle only runs in self_test mode) |
| range | `APP_AFE_RANGE` default **2** (since git 1a2ecf2 "Default to divided by 5 mode"): k1k0 `01` (/5), GAIN 1 (x1): **+-5 V (10 Vpp), 9.766 mV/code**, 1.25 V/div (range 0 = least sensitive: /20 x1, 40 Vpp, 39.06 mV/code, 5 V/div) | `calib.h` `cal_ranges[]`, table + derivation in [front end](../pcb/analog_front_end.md) |
| input | 1 Mohm (`APP_AFE_50OHM 0`), DC (`APP_AFE_AC_COUPLED 0` -> K_ACCPL_N = 1), low-Z clamp off (`APP_AFE_LOWZ_CLAMP 0`; `CTRL.OHSHIT_LOWZ_CLAMP` kept by `capture_start`) | `app_config.h` |
| trigger | rising, level 0 codes (= 0 V diff = code 512), hysteresis 8 codes, AUTO on | unchanged: no signal still draws a flat line |
| screen | V/div = full scale / 8 so the 10-bit range fills the 8 divisions (0.977 px/code); panel shows `Source ADC (BNC input)`, `Range 2: +-5 V, 1M DC` (default range), flow line `ADC>DMA>...`; UART report starts with `src=ADC`; `INFO` at start prints the range, full scale and uV/code | `scope_ui.c`, `main.c` |

Range table (derived from the schematic, **uncalibrated** apart from the two zero offsets; the VREF = 1 V assumption is unverified): index 0..5 =
+-20, +-10, +-5, +-2.5, +-1, +-0.5 V, i.e. 40, 20, 10, 5, 2, 1 Vpp, V/code = full scale / 1024. `host_sim` checks the table against the
gain chain (divider x buffer x AD8132 x ADC span). Host test: `make -C apps/oscope_main_app/test` builds one binary and runs it in both
modes (`out/screen_real.ppm`, `out/screen_self_test.ppm`; also checks that bad `g_run_mode` words fall back to self_test).

## DDR layout (256 MB @ 0x8000_0000)
| Address | Size | Use |
|---|---|---|
| 0x8000_0000 | ELF (code, .data, .bss, heap 2 KB; ends ~0x8001_23C0 in the 2026-11-30 build) | program (DDR). Since 2026-12-05 the **16 KB stack and the hot data (`.lmb_bss`, ~12.5 KB) are in the 64 KB LMB** (`stack_in_lmb`, `lmb_bss`), `_end = _heap_end` |
| 0x8100_0000 | 6,220,800 (1920 x 1080 x 3) | framebuffer, scanned out by VDMA (same as color_bars) |
| 0x8180_0000 | 6,220,800 | background copy (graticule + static labels), source for trace erase |
| 0x8200_0000 | 128 KB | record buffer A (DMA S2MM) |
| 0x8202_0000 | 128 KB | record buffer B |
128 KB fits the largest possible record (32 + 2 x 32768 + 24 = 65,592 B) twice over; DMA length
is programmed as the full 128 KB, the packet ends early on TLAST and S2MM_LENGTH then holds the
received byte count. Buffers are 64 B aligned (S2MM has no DRE: address must be 4 B aligned).

Cache: D-cache is write-through (`C_DCACHE_USE_WRITEBACK 0`, system_bd.tcl), so CPU writes to
the framebuffer reach DDR without a flush; the app flushes once after the initial full-screen
draw (cheap insurance, as color_bars) and never per record (a 6 MB `Xil_DCacheFlushRange` costs
~45 ms). Record buffers: `Xil_DCacheInvalidateRange(buf, bytes)` after the DMA completes, before
the CPU parses it.

## Register settings (`app_config.h`, `capture.c`)
| Setting | Register / field | Value | Why |
|---|---|---|---|
| test pattern | TEST_CTRL.PATTERN_SELECT | 10 (table sine) | recommended generator |
| frequency | TEST_PHASE_INC | self_test: round(f x 2^32 / 50 MHz), f = `APP_TEST_FREQ_HZ` (**1 kHz** in the full app since 22:25 UTC; 10 kHz in draw-only: 858,993 -> 9,999.995 Hz) | computed in code from `APP_F_ADC_HZ`, `APP_TEST_FREQ_HZ` |
| amplitude | TEST_P2P.PEAK_TO_PEAK_CODES | **512** (= "2 Vpp" via `CAL_VOLTS_PER_CODE`) | user decision |
| offset | TEST_DC.OFFSET_CODES | 0 | mid-scale |
| decimation | DECIM: MODE 0 (sample), DECIM_FACTOR **200** (full app, since 2026-12-05 22:25 UTC; draw-only: 40) | 250 kS/s, 4 us/sample | 5 ms (10 div x 500 us) = 1250 samples = 1 sample per plot column (plot is 1250 px wide); peak/avg not needed (avg only has 2^n lengths) |
| record | PRE_LEN / POST_LEN | **625 / 625** (1250 samples, 2556 B packet) | trigger at screen centre, exactly one screen |
| trigger | TRIG_CFG SOURCE 0 (level), SLOPE 0 (rising), AUTO 1 | | stable trace; AUTO so a broken trigger still shows something (counted) |
| level / hysteresis | TRIG_LEVEL.LEVEL_Q15 0, HYSTERESIS_Q15 8 x 64 = 512 | 0 V, 8 codes | code c sits at c << 6 in the Q15 word |
| auto timeout | AUTO_TIMEOUT | 12,500 samples (50 ms at 250 kS/s; draw-only 12,500 = 10 ms at 1.25 MS/s) | longer than one period of the 100 Hz end of the sweep |
| holdoff | HOLDOFF | 0 | |
| mode | CTRL.CONTINUOUS = 1, then ARM | | capture of record k+1 overlaps the CPU work on record k (the readout simply waits on TREADY until S2MM is re-armed) |
| ADC / AFE | test source: ADC_CTRL, AFE untouched; ADC source: see *ADC mode* | reset values (test source) | the test source does not need the AFE; ARM still waits for ADC_READY (wake 8 ms after reset) |

Start / stop: `capture_stop()` clears CONTINUOUS, pulses ABORT and, if a readout is still stuck on
TREADY (e.g. a previous run left continuous mode on), arms the DMA on buffer A to drain the
packet; then STATUS.BUSY must be 0. Errors are cleared (ERR_STATUS, IRQ_STATUS W1C) before ARM.

## Main loop (polled, no interrupts)
```
init: 7-seg 05C0 -> video (VDMA) -> scope_ui background (fb + bg copy) -> capture_stop/config
      -> dma arm(A) -> CTRL = CONTINUOUS | ARM
loop: wait DMA idle (timeout 50 ms -> count, ABORT + re-arm)
      bytes = S2MM_LENGTH; arm DMA(other buffer)    <- next record can stream in immediately
      invalidate(cur, bytes); record_parse + checks (length, COMPLETE, seq+1, trailer min/max/sum vs SW)
      measure; scope_ui_trace_update (per-column diff); every 250 ms scope_ui_panel_update;
      every 2 s one UART report line
```

### Trace drawing without double buffering
- Rasterizer: samples -> points (x = centre + (k - pre_len) x px_per_sample, y = centre -
  code x px_per_code), connected line segments rasterized into one vertical **span
  [y0, y1] per plot column** (linear interpolation across columns, so any samples/pixel ratio
  gives a connected line). Thickness 2: span grown by 1 px and merged with the previous column.
- Update, column by column: old span O, new span N. Pixels in O but not N are restored from the
  background copy (same coordinates), pixels in N but not O are painted red; O ∩ N is untouched.
  The old trace never disappears as a whole, and a stable (triggered) trace causes almost no
  writes, so there is no visible flicker; at worst a frame shows a column-wise mix of record k
  and k+1 (tearing), which is invisible for a stable trigger.
- Store counts (D-cache is write-through, every store = one AXI write; as of 2026-12-05 18:00 UTC, host-tested,
  not yet on HW): erased trace pixel 3 byte stores + 3 DDR-missing byte loads -> 2 stores
  (`gfx_put_px2`: 16-bit + 8-bit, alignment aware) + 0 loads; painted pixel 3 -> 2 stores; opaque
  panel glyph cell (16 x 26 px at scale 2) ~1248 byte stores -> ~330 (each pixel row built in a
  local buffer, written by `gfx_write_bytes` with 32-bit stores).
- Stats panel: a text grid with a shadow copy of the characters on screen; only changed cells
  are redrawn (opaque glyph cells), at 4 Hz.

## Screen layout (1920 x 1080)
| Region | Pixels | Content |
|---|---|---|
| plot | x 40..1289, y 40..1039 (1250 x 1000) | 10 x 8 divisions of 125 px; dotted major grid (dot every 25 px), centre axes with minor ticks (5 per division), frame with inward ticks; trigger-position marker (top), trigger-level marker (right), ground marker (left) |
| below plot | y 1046.. | `CH1 1.00 V/div  100 us/div  T: rise 0.00 V` (scale 1) |
| panel | x 1330..1899, y 40..1039 | title, settings, measurements (Vpp, f, mean, Min/Max SW + `HW trl` min/max from the record trailer, both shown in volts since 2026-12-05 23:55 UTC), acquisition (wfm/s, records, errors, timing) at font scale 2 (16 x 26 cells, 35 columns) |
Colours: background (0,0,0), grid (90,90,90), axes (120,120,120), frame (160,160,160), trace
red (255,0,0), panel bg (14,18,26), headings cyan, values white, errors red when non-zero.
Vertical scale: 1 V/div (`APP_VOLTS_PER_DIV`) -> 125 px/V -> 0.488 px/code; the 2 Vpp sine spans
2 divisions (250 px), the full 10-bit ADC range spans 4 of the 8 divisions.

Font: `font8x13.c`, ASCII 0x20-0x7E + 0xB5 (µ), 8 x 13, generated by `tools/gen_font.py` from the
X.org misc-fixed `8x13B` (PCF property `COPYRIGHT: "Public domain font.  Share and enjoy."`);
the C file is committed (no build step).

## Timing budget (87.5 MHz MicroBlaze V, -O2, estimates; to be measured on hardware)
| Step | Estimate | Notes |
|---|---|---|
| capture of one record | ~1.1-1.2 ms | FILL 625 samples 0.5 ms + wait for trigger <= 0.1 ms (+ hysteresis) + POST 0.5 ms; runs in parallel with the CPU (continuous mode) |
| readout + DMA | ~15-30 us | 1278 words at 1 word / aclk; DDR shared with VDMA scanout (373 MB/s) |
| invalidate 2.6 KB | ~5 us | 160 lines |
| parse + checks + measure | ~0.5-1 ms | 1250 samples, a few int ops each + float per crossing |
| rasterize spans | ~0.3 ms | 1250 columns |
| trace diff (stable trigger) | ~0.1-0.5 ms | few pixels change; worst case (trace jumps) ~2 x 5000 px x 3 byte stores (write-through, each an AXI write) + bg reads (cache misses) ~ 3-5 ms |
| panel update (4 Hz) | ~1-5 ms when it runs | ~100 changed cells x 416 px |
| **expected rate** | **~300-800 wfm/s** | limit: capture time ~1.15 ms/record (=< 870/s) when the trigger is stable, CPU drawing when the trace moves |
UART report every 2 s costs ~10 ms (115200 baud, ~120 chars, blocking): it shows up as a dip in
the measured rate.

## 7-segment codes
| Code | Meaning |
|---|---|
| `05C0` | booted (first statement of main) |
| `05C1` | loop running, last record OK |
| `05CE` | loop running, last record had an error (timeout, length, check) |
| `FA11` | VDMA start failed (same as color_bars) |
| `FA12` | capture / DMA init failed (ID mismatch, DMA reset timeout, stop/drain failed) |

## Expected result (self_test mode with a 10 kHz source, as in the 2026-11-30 HW run; the current full app uses 1 kHz at 500 us/div)
Screen: black graticule, red 10 kHz sine, 10 full periods across, rising zero crossing at the
centre (trigger), 250 px peak-to-peak (2 divisions). Panel: Vpp ~2.00 V (512 codes -> exactly
2.000 V; table rounding +-1 code), f ~10.000 kHz (nominal f_adc), mean ~0 V, min/max codes
-256/+255 (or -256/+256), wfm/s a few hundred, all error counters 0, auto triggers 0.
UART: init lines from each module, then every 2 s
`INFO [oscope_main_app::report] rec=... wfm/s=... vpp=2.000V f=10000.0Hz ... err seq=0 chk=0 len=0 dma=0 tmo=0 auto=0`.

## Open questions / risks
- f_adc is taken as exactly 50 MHz (`clk_wiz_adc` from MIG `ui_addn_clk_1`, nominally 100 MHz;
  ui_clk is 87.504375 MHz, so the reference may be off by ~50 ppm): the measured frequency is
  relative to the nominal value.
- Write-through stores of 3 bytes per pixel are 3 AXI single writes; if drawing is slower than
  estimated, pack pixels into 32-bit stores (4 px = 3 words) for horizontal runs.
- No vsync-synchronised drawing (vsync is only visible as an asynchronous GPIO bit); tearing
  possible when the trace moves.
- AUTO_TIMEOUT unit (decimated vs full-rate samples): the record timeout is derived assuming decimated samples; no timeouts seen on HW (`tmo=0`).
- The test-source `CAL_VOLTS_PER_CODE` is a user decision, not a calibration. The ADC-source table is derived from the schematic (2026-12-05 20:35 UTC); only the zero offsets of ranges 2 and 4 are measured: replace the rest with
  measured per-range values (VREF error, divider tolerance, offsets; SENSE strap R3/R4 omitted). The AFE reset value disables both buffers, so a failed AFE write shows a flat line near mid-scale.
- Interrupts (axi_intc In1 S2MM, In2 ad9215 REC_DONE) not used yet.

## Status
| What | As of | Result |
|---|---|---|
| Vitis build `make oscope_main_app` (XSA of 2026-11-30 04:27 UTC) | 2026-11-30 04:39 UTC | OK, 0 warnings in app code (only the usual "LOAD segment with RWX" linker note); text 38,570 / data 1,816 / bss 34,368 B; one LOAD segment 0x8000_0000..0x8001_23C0; `-O2` confirmed on the compile lines; stack 0x4000 |
| Host test `make -C apps/oscope_main_app/test` (gcc 11) | 2026-11-30 04:39 UTC | all checks pass: parse / length / stats-mismatch detection, Vpp 2.000 V, f within 2 Hz of the DDS value, diff update == fresh draw, re-drawing the same record writes 0 px, erase restores the background exactly, panel idempotent; `test/out/screen.ppm` reviewed (layout as above) |
| Host test after computed background + packed stores | 2026-12-05 18:00 UTC | all checks pass, additionally: `scope_ui_plot_bg_px` equals the bg surface at all 1251 x 1001 plot pixels; `gfx_write_bytes` / `gfx_put_px2` identical to byte stores for alignments 0..3, lengths 0..64; all 4 variants build, 0 app warnings |
| Hardware (full app, both modes) | 2026-12-05 (time not recorded) | validated by the user, video locked: git 7640e87 (self test), a95814c (real ADC), 91d76cb (AWG -> ADC -> DRAM -> VGA) |

Prototype-quality: polled loop (no interrupts), timing numbers are estimates, error recovery
(ABORT + DMA reset + re-arm) untested on hardware, no user controls (all settings compile-time in
`app_config.h`). Done: module split, register programming from the generated header, record
parsing + self-checks, measurements, graticule, flicker-free trace update, panel.

## Draw-only variant (2026-11-30 05:28 UTC)
`make run APP=oscope_main_app_draw_only` (`APP_DRAW_ONLY=1`, see [Vitis flow](vitis_flow.md) build
variants): skips capture/DMA, feeds synthetic records (`synth_record()`, `APP_DRAW_ONLY_RATE_HZ`
100, `APP_DRAW_ONLY_PHASE_STEP` 3) into measure + `scope_ui_trace_update`. The periodic
`video_print_status` line (20 ms sample, verdict) runs in both builds.

## No-draw / draw-slow variants and video diagnostics (2026-12-05 17:52 UTC; no_draw HW-run: 910 wfm/s, locked; draw_slow lost lock once per record)
- `oscope_main_app_no_draw` (`APP_NO_DRAW=1`): same as the full app (capture, ping-pong DMA, parse,
  checks, measure, recovery, 2 s report) but `scope_ui_trace_update` is skipped (`px_changed=0`) and
  no periodic `scope_ui_panel_update`. The static screen is drawn once before `video_start()`, VDMA
  runs. Tests whether capture/DMA DDR traffic alone disturbs vid_out.
- `oscope_main_app_draw_slow` (`APP_DRAW_ONLY=1`, `APP_DRAW_ONLY_RATE_HZ=2U`, now `#ifndef`-overridable):
  2 synthetic records/s, so ~32 ms drawing then ~470 ms idle: shows whether vid_out re-locks when
  drawing pauses and whether a low drawing duty cycle survives.
- `video_print_status()` also prints CH1 (`axi_gpio_vid` +0x0 = vid_out `status[31:0]`): `st=0x...`,
  vtg_lag, names of the sticky bits set, and `new:` bits since the previous print. Bits 0..12 are
  sticky (cleared only by a vid_out reset, which SW cannot do): IDLE, CALN_SOF_VTG, CALN_SOF_FIFO,
  FALN_EOL_LEADING/LAGGING, FALN_SOF_LEADING/LAGGING, FALN_ACTIVE, FALN_LOCK, then lost-lock
  LALN_EOL_LEADING (**VTG line end before stream EOL = starvation / underflow**), LALN_EOL_LAGGING,
  LALN_SOF_LEADING, LALN_SOF_LAGGING. Bits 13/14 fifo_pix/eol_error and [25:16] vtg_lag are live
  (lag 1023 in fine align sends the FSM back to IDLE). Source: Xilinx v_axi4s_vid_out 4.0 HDL.
- `video_lock_poll(ctx)`: one CH2 read (bit0 locked) per main-loop pass (and per synthetic record
  in draw-only). On transitions logs lost (time, record, CH1 decode) / re-locked (after N ms),
  first 10 of each then every 100th; counts appear as `vlock lost=N regained=M` in the report.
  Polling cannot catch single-cycle underflow pulses: the sticky bits can.
- vid_out is in slave mode (HYSTERESIS 12, SYNC_LOCK_THRESHOLD 4): re-lock needs 4 clean frames (~67 ms).

## DDR stress variant (`oscope_main_app_ddr_stress`; 32-bit phases HW-run 2026-12-05 18:13 UTC, narrow-store phases built 2026-12-05 18:16 UTC, not on HW)
`APP_DDR_STRESS=1`: `main.c` calls `stress_run()` (`src/stress.c`) right after boot and never returns.
It fills the framebuffer with grey 0x40, starts VDMA, then loops forever over 20 phases of 4 s
each (+ 2 s idle recovery window each = 120 s per cycle) and logs one line per phase (`ops/s`, `MB/s`, `lost`,
`locked_at_end`, `relock=<ms>|never|-`; PX phases add a `stores/s` line), then a summary table per cycle.
7-seg shows `0x5E00 | phase index` (hex, e.g. P16 = `5E10`).

Bank map (MIG BANK_ROW_COLUMN, bank = (addr - 0x8000_0000) >> 25, 32 MB per bank, rows 2 KB; checked by
`_Static_assert`): code/stack/fb/bg copy are all bank 0; fb 0x8100_0000 = bank 0, spare 0x8040_0000 = bank 0,
BANK3 0x8600_0000 = bank 3 (6,220,800 B regions).

Why narrow stores: the MicroBlaze V D-cache is write-through, so each `sb`/`sh` is a single-beat AXI write with
AWSIZE 0/1 through SmartConnect (32 -> 128 bit upsizer, clock crossing) into the MIG, whose AXI port has
`C0_S_AXI_SUPPORTS_NARROW_BURST=0`. The drawing code uses only such stores. Stored values are 0x40 / 0x4040 /
0x404040 so the grey picture never changes. Loops are `noinline` with volatile / `may_alias` pointers; the
objdump of the W8, W16, PX3, PX2 loops shows exactly the intended stores and no loads (checked 2026-12-05 18:16 UTC).

| P | 7-seg | Region, pattern, op |
|---|---|---|
| 0 | 5E00 | idle (poll only) |
| 1, 2 | 5E01-02 | BANK0_FB col W8, seq W8 (one `sb`/op; col = 5760 B apart, lane +1) |
| 3, 4 | 5E03-04 | BANK0_FB col W16, seq W16 (one `sh`/op; lane +2) |
| 5 | 5E05 | BANK0_FB col PX3: old `gfx_put_px` pattern, 3x `sb` per pixel (op = pixel, lane +3; stores/s = 3x ops/s) |
| 6 | 5E06 | BANK0_FB col PX2: `gfx_put_px2` itself (`sh`+`sb` even / `sb`+`sh` odd; op = pixel, lane +3, stores/s = 2x) |
| 7, 8 | 5E07-08 | BANK3 col W8, col W16 |
| 9, 10 | 5E09-0A | BANK3 seq W, col W (32-bit) |
| 11, 12 | 5E0B-0C | BANK0 spare seq W, col W |
| 13, 14 | 5E0D-0E | BANK0 fb seq W, col W (0x40404040 over grey); P14 is the rate reference |
| 15, 16, 17 | 5E0F-11 | col R of BANK3, spare, fb |
| 18, 19 | 5E12-13 | fb col W at ~1/4 and ~1/16 of the reference phase's measured rate (register-only delay loop) |

"col" = consecutive accesses 5760 B apart (vertical trace span), then the next column (lane advances by the
element size, wraps at 5760). The throttled phases find their reference by the `is_ref` flag in the phase table.

HW result, cycle 1 (2026-12-05 18:13 UTC, old 12-phase table = the 32-bit, read and throttled
phases, now P9-P19): every phase lost=0, sticky st unchanged 0x000C0186; up to 4.85 M ops/s. Bank conflicts and raw
transaction rate are ruled out.

Reading the narrow results:
- Lock lost in W8/W16/PX phases but not in the 32-bit ones -> narrow-write handling in the SmartConnect/MIG path.
  Fix options: draw with aligned 32-bit read-modify-write, or 4-pixel/3-word packed stores; or enable narrow
  support / check the SmartConnect config.
- Nothing lost -> narrow stores are fine; the cause is in the drawing code path itself -> next phase would replay
  `scope_ui_trace_update`.
- Lost only in BANK0 phases -> same-bank conflicts; lost in BANK3 W8/W16 too -> not bank related.
- `relock=never` -> vid_out stuck after a loss.
Limits: lock is polled over GPIO every 64 ops (lowers the rate equally everywhere) and cannot see
single-cycle underflow pulses.

## Lock-loss localisation variants (HW-run 2026-12-05 19:44 UTC: probe and nofb lose lock inside `rasterize()`, lmb holds; root cause and fix in [video pipeline](../rtl/video_pipeline.md))
All three are `APP_DRAW_ONLY=1 APP_DRAW_ONLY_RATE_HZ=2U` (draw_slow) plus `APP_LOCK_PROBE=1` (so the loss is logged
in all of them). Why: on HW draw_slow loses lock exactly once per drawn record (see [status](../status.md)) while the
DDR stress test with the same store patterns never does; hypothesis: the per-record CPU *data* traffic in DDR
(span tables ~10 KB > the 8 KB write-through D-cache, 1250-sample synth buffer, stack) interleaved with fb stores
starves a VDMA line.
- **`APP_LOCK_PROBE`** (`..._draw_slow_probe`): `scope_ui_probe` hook (set by main, NULL/absent on host, `SCOPE_PROBE`
  macro empty without the define) polls the vid_out lock bit (`video_is_locked()`, one axi_gpio_vid CH2 read) at
  start of synth, measure, rasterize, **after every trace column**, panel (start + each row) and each idle loop pass.
  Cost ~1 AXI-lite read per column (~1250/record), so the record takes longer than in plain draw_slow. The first
  locked->unlocked transition per record is logged after the record as
  `WARN record N: lock lost between <stage>[col] and <stage>[col], X us after record start` (the loss happened
  between those two polls; `column[c]` = column c just finished; `raster[0]` -> first column covers rasterize).
  The existing `video_lock_poll` lost / re-locked lines stay (<= 2 lines per record). The position word is also a
  volatile global (`probe_pos`) for a debugger.
- **`APP_NO_FB_WRITES`** (`..._draw_slow_nofb`): per-record work identical (synth fill, measure, rasterize, per-column
  diff loop incl. `plot_color` and address computation) but the trace erase/paint pixel store `GFX_TRACE_PX2`
  (used by `erase_vspan` and `gfx_vline_trace`) is an empty `asm volatile` consuming address + colour: no store
  instruction exists in that code (objdump of `span_minus.part.0`, `gfx_vline_trace`: no `sb/sh/sw` except
  sp-relative spills; loops and the per-column probe `jalr` still present, checked 2026-12-05 19:38 UTC). Initial
  draw unchanged; no panel updates in the loop.
- **`APP_HOT_IN_LMB`** (`..._draw_slow_lmb`): `SCOPE_HOT_DATA` = `section(".bss.lmb")` puts the span tables
  (`hot_span` 4 x 2502 B), `hot_col_flags` / `hot_row_flags` (1251 / 1001 B) of scope_ui.c, the synth `words[]`
  (2500 B) and `probe_pos` in the LMB BRAM (`scope_ui_t` now holds pointers to them; static, one instance, same in all
  builds). Main zeroes `__lmb_bss_start..end` first (crt0 only zeroes `.bss`). LMB use at that time: **0x3AB0 = 15,024 B of 16,384** (LMB is now 64 KB with the stack in it)
  (`.lmb_bss` at 0x0, first 0x100 B kept empty so no object has address 0; 14,768 B data; 1,360 B free); nothing else
  lives in the LMB (no code, the stock linker script maps everything to DDR). **Stack (16 KB) stayed in DDR** in that build (did not fit the 16 KB LMB; the main app now has it in the 64 KB LMB), as do `stats`, the `scope_ui_t` struct itself (cfg, surfaces, panel shadow ~1.2 KB), `.data`/`.bss` rest and
  code: the remaining DDR traffic is stack spills, those fields, instruction fetch and the fb stores.
Run order and reading: probe (where in a record), nofb (still loses -> data traffic, not fb stores), lmb (holds lock
while probe loses -> hot data in DDR is the cause; fix = hot data/stack in LMB or a write-back D-cache with the fb
uncached; still loses -> hypothesis wrong, ILA next). Caveat: the probe's per-column reads add AXI-lite traffic and
time in all three.
