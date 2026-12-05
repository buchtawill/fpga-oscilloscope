---
title: Project status
area: overview
updated: 2026-12-05 22:00 UTC
sources: [agents/log.md, fpga/oscope_main/, software/oscope_main/, fpga/shared_ip/ad9215_capture/]
---
# Project status (keep current: update whenever something is verified, breaks, or is decided)

Build machine: Linux (Vivado/Vitis 2024.1 under `/tools/Xilinx`), JTAG + UART over the board's
FT2232H (`/dev/ttyUSB0` JTAG, `/dev/ttyUSB1` UART 115200). Flows: [Build flow](rtl/build_flow.md),
[Vitis flow](sw/vitis_flow.md). Overview: [System overview](overview.md).

## Verified on hardware
| What | As of | Evidence |
|---|---|---|
| FT2232H USB enumeration, JTAG chain (xc7a50t), MicroBlaze V debug (`Hart #0`) | 2026-11-27 22:32 UTC | [errata](pcb/errata.md) bring-up notes |
| `oscope_main` bitstream programs over JTAG; UART output | 2026-11-27 22:35 UTC | `ddr_test` log |
| DDR3 / MIG: data bus, address bus, byte lanes, full 256 MB x2 patterns, 0 errors | 2026-11-27 22:38 UTC | `ddr_test` RESULT PASS, ~3 min |
| VDMA MM2S streams a 1080p frame from DDR without error | 2026-11-27 (time not recorded) | `color_bars`: MM2S SR 0x00011000 |
| **1080p60 VGA output**: VDMA → vid_out locked, hsync/vsync, 1920x1080 frames, 0 starve; colour bars correct (24 bpp, memory B,G,R) | 2026-11-29 18:55 UTC | `color_bars` debug log; user confirmed. See [Video pipeline](rtl/video_pipeline.md) |
| Cleanup + MDM-debug-memory hardware (VDMA burst 8 / 64-bit / LB 512 on 148.5 MHz, bitstream 04:59 UTC): `color_bars` locks and shows bars | 2026-11-30 05:08 UTC | user-confirmed |
| Capture datapath: ad9215_capture test sine (pattern 10) → decim /40 → trigger → record → axi_dma_adc S2MM → DDR → CPU parse/checks/measure: ~100-112 wfm/s, 2.000 Vpp, 10000.0 Hz, 0 seq/len/chk/dma/timeout errors | 2026-11-30 05:05 UTC | `oscope_main_app` UART report lines (user run) |
| `oscope_main_app_no_draw` (capture -> DMA -> DDR -> stats, zero CPU framebuffer writes): 910 wfm/s, vpp 2.000 V, f 10000.0 Hz, 0 errors, vid_out locked, `vlock lost=0`, st=0x000C0186. Capture/DMA traffic coexists with 1080p scanout; **CPU framebuffer drawing is the cause** of the lost lock | 2026-12-05 (time not recorded) | user run log |

## Built, simulated or synthesized, not yet on hardware
- `ad9215_capture` with the waveform generator (patterns 8 square+duty, 9 triangle, 10 table
  sine): regress 25/25 (as of 2026-11-27, time not recorded), in the bitstream built
  2026-11-27 23:45 UTC (WNS +0.190 ns, 19.6k LUT / 29 BRAM).
  See [architecture](rtl/ad9215_capture_arch.md), [verification](rtl/ad9215_capture_verif.md).
- AXI DMA S2MM record path, ADC clock (B4) / PDWN (A4), AFE relay outputs: in the BD, no SW yet
  (as of 2026-11-29 17:34 UTC).
- The board ran the 2026-11-29 18:51 UTC bitstream (VDMA on 148.5 MHz + debug hooks + waveform
  generator; superseded by the cleanup build above) for the VGA fix; the waveform generator itself is still untested on hardware.

- **Hardware cleanup build (2026-11-29 19:28 UTC), pending hardware validation by the user:** VDMA reverted to burst 8 /
  64-bit / line buffer 512 (all clocks 148.5 MHz), stream monitor + `axi_gpio_mon0/1` removed, vid_out
  status GPIO (`axi_gpio_vid`), FIFO 1024 and blank gate kept. Routed WNS +0.549 ns, WHS +0.010 ns, 19,907 LUT,
  30 BRAM tiles. `color_bars` rebuilt (no stream-monitor reads). First step: `make run APP=color_bars`,
  expect vid_out locked=1 and picture OK.

- `color_bars` back to plain bars + DDR mailbox handshake (0x80FF_FF00), and the JTAG image loader
  `make run APP=color_bar_image [IMAGE=] [SIZE=] [MODE=auto|running|halt]`: built (color_bars ELF
  22 KB), loader logic tested offline with mocked xsdb only; **pending user HW test** (as of 2026-11-30 04:27 UTC).
  Open: does running-hart DDR access via the MDM (C_DBG_MEM_ACCESS=1, HW rebuild in progress) work in
  xsdb, on which target, and the JTAG write rate. See [Vitis flow](sw/vitis_flow.md) *JTAG image loader*.

- `oscope_main_app` + `oscope_main_app_draw_only` (build variant, `APP_DRAW_ONLY=1`): built
  against the 05:18 UTC XSA (VDMA burst 256 / 128-bit), 0 warnings, host test passes. Capture side
  verified on HW (table above); **screen output fails** (open issue below). See
  [oscope_main_app](sw/oscope_main_app.md), variants in [Vitis flow](sw/vitis_flow.md).

- **`dac_awg` (LTC2630 AWG, new `fpga/shared_ip/dac_awg` + generic `common/rtl/spi_master.sv`)** (as of 2026-12-05 20:24 UTC):
  unit-level xsim regression passing (tb_spi_master + 10 tests), 10/11 injected mutations caught (1 equivalent),
  OOC routed WNS +2.968 ns at 87.5 MHz (670 LUT, 2 RAMB36, 2 DSP). **In the BD** (`dac_awg_0` @ 0x44A2_0000,
  irq/sync unconnected, stream tied off), full bitstream built 2026-12-05 21:10 UTC: WNS +0.271 ns, 22,698 LUT (69.6%).
  Not on hardware; demo app `dac_awg_demo` written, not built. See [architecture](rtl/dac_awg_arch.md), [verification](rtl/dac_awg_verif.md).

## Open issues
- **Self-test video: vid_out loses lock under CPU drawing and never re-locks** (as of 2026-11-30 05:31 UTC).
  - Both `oscope_main_app` and `oscope_main_app_draw_only` (no capture/DMA, synthetic records;
    run ending 2026-11-30 05:29 UTC): `[after VDMA start]` locked + OK; by the first periodic check (~2 s, after
    drawing starts) `locked=0`, hsync=0 vsync=0 (monitor: no signal), and it **stays unlocked**.
  - The vid_out FIFO is **full** (914..1027) and the 20 ms samples show `underflow=0` (one sample
    `T`): not sustained starvation. VDMA burst 256 / 128-bit (05:18 UTC build) fixed sustained
    starvation but not this.
  - **Computed background + packed stores built (as of 2026-12-05 18:00 UTC), pending HW:** erase no longer
    reads `bg` (computed from flag tables), 2 stores per trace pixel, wide stores for panel text.
    Run `make run APP=oscope_main_app_draw_only`, then `make run APP=oscope_main_app`.
    `oscope_main_app_draw_slow` not yet run.
  - **HW report (user, 2026-12-05, logs not captured):** all three drawing apps (draw_only, full, draw_slow)
    still lose lock with the computed-background / packed-store change.
  - **Finding (2026-12-05 18:09 UTC):** the MIG address map is BANK_ROW_COLUMN (bank = (addr - 0x8000_0000) >> 25, 32 MB per
    bank, 2 KB rows), so all CPU data (code, stack, globals) and the framebuffer (0x8100_0000) and bg copy
    are in bank 0, the VDMA's bank: column-order trace stores open a new row almost every access.
    **Disproven on HW (2026-12-05 18:13 UTC, `oscope_main_app_ddr_stress`, user log):** all 12 phases lost=0,
    sticky st stayed 0x000C0186 (never left LOCK, lag 12): 4.85 M aligned 32-bit stores/s (seq and 5760 B
    column order) in bank 3, bank 0 spare and inside the scanned framebuffer, and ~1 M column read misses/s,
    do NOT disturb the video. That is more ops/s than old draw-only (~4.5 M). So neither bank conflicts nor
    raw CPU transaction rate cause the drawing failures. Not covered: byte/halfword stores (`sb`/`sh`, used by
    drawing) and the real drawing code path. Also: the "all three failed" report had no logs, so the
    failure mode itself (lock loss vs. something else) is unconfirmed.
  - **First E2E run AOUT -> AIN (2026-12-05 21:43 UTC, built, pending HW):** `make run APP=oscope_main_app MODE=real`, AOUT cabled to AIN, range 0 (40 Vpp), DC 1 Mohm. Timebase now 50 us/div, 2.5 MS/s, 1250 samples (self_test source 10 kHz). `dac_seq` plays the dac_awg_demo schedule on AOUT (panel "DAC" line, report `dac=`). Expect ~6.6 Vpp unloaded = ~165 codes ~ 1.3 div at 5 V/div; amplitude roll-off above ~100 kHz from the uncompensated input divider (log 2026-12-05 21:45 UTC). Details: [oscope_main_app](sw/oscope_main_app.md).
  - **Timebase (2026-12-05 21:30 UTC, superseded by the 50 us/div above):** oscope_main_app now 50 MS/s (decim 1), 2 us/div,
    1000-sample records (pre/post 500), test source 1 MHz, default AFE range 0 (40 Vpp, 5 V/div). Draw-only
    variants keep the old 1.25 MS/s / 100 us/div picture. Host test derives its expectations from app_config.
  - **Fix applied, pending HW (2026-12-05 20:30 UTC, branch oscope-data-test):** LMB 64 KB (bitstream 20:03 UTC,
    `system_bd.tcl` exported); full `oscope_main_app` now builds with hot data in `.lmb_bss` (12.5 KB) and the
    16 KB stack in LMB (`vitis_common.py` `lmb_bss`/`stack_in_lmb`, all self-test builds), and cycles the test source
    sine -> square 50 % -> triangle every 2 s (live TEST_CTRL write, panel shows the source). Run
    `make run APP=oscope_main_app`.
  - **ROOT CAUSE LOCATED (2026-12-05 19:44 UTC, HW, logs/slow_{probe,nofb,lmb}.log):** `draw_slow_probe` and
    `draw_slow_nofb` (NO framebuffer writes) both lose lock once per record **inside `rasterize()`** (between raster[0]
    and column[0], ~4 ms after record start); `draw_slow_lmb` (span/flag tables + synth words in LMB BRAM, stack still
    DDR) holds lock: lost=0 over 24+ records. So the CPU's load/store mix on its own data in DDR (span tables,
    write-through D-cache) starves a VDMA line; framebuffer writes are not needed. Mechanism (why a single in-order CPU
    can starve the VDMA) still unexplained. Fix direction: hot data (+ stack) in LMB (enlarge LMB), then full app.
  - **HW logs with diagnostics (2026-12-05 19:19 UTC, user: ~/draw_only.log, ~/draw_only_slow.log, ~/ddr_stress.log):**
    - stress test, 20 phases incl. sb/sh/PX3/PX2 column stores into the scanned fb at up to 7.6 M stores/s: lost=0 everywhere.
    - draw_only (53 rec/s): LOCK LOST at 740 ms on record 1, sticky `LOST_EOLLEAD` (stream EOL late vs VTG = starved line,
      polled underflow=0 because pulses are short), then cycles FALN_EOLLEAD/EOLLAG/SOFLEAD and never re-locks.
    - draw_slow (2 rec/s): exactly one LOCK LOST per record (every 500 ms, `LOST_EOLLEAD`), re-locks 63-76 ms later
      (= the 4-clean-frame threshold); user saw the sine briefly between drops. VDMA SR always 0x00011000 (no VDMA error).
    - So: the vid_out recovery works; something done once per drawn record starves one line, and the same store
      patterns in isolation do not. Next: bisect inside the record (rasterize-only / stores of bg colour / full) and
      poll lock per column to find where the first loss happens.
  - **Cause: CPU framebuffer traffic alone** (confirmed 2026-12-05: no_draw stays locked) (draw-only fails too; capture/DMA not needed). Per erased
    or drawn pixel: 3 byte reads of the bg copy (cache misses) + 3 byte writes, all single-beat DDR
    transactions; draw-only does ~24.4k px/record, 32 ms CPU/record → only 31 rec/s.
  - Hypothesis (unverified): one short underflow when drawing starts (between the 20 ms samples)
    knocks vid_out out of lock, and it cannot re-align (FIFO full of mid-frame pixels while it
    waits for SOF). The self-test status line lacks the sticky vid_out state bits (GPIO CH1) and
    vtg_ce that would show where it is stuck.
  - **Finding (from the Xilinx v_axi4s_vid_out 4.0 HDL, as of 2026-12-05 17:52 UTC):** vid_out is in SLAVE mode
    (C_VTG_MASTER_SLAVE=0, HYSTERESIS 12, SYNC_LOCK_THRESHOLD 4): any misalignment while locked drops
    straight to IDLE and re-lock needs 4 consecutive clean frames (~67 ms). The 20 ms polled
    `underflow` sample cannot see single-cycle underflow pulses, so `underflow=0` in the earlier logs
    does **not** rule out starvation (LALN_EOL_LEADING in the sticky status would show it).
- `report_cdc` not reviewed for the adc_clk crossings in the full design (as of 2026-11-29 17:34 UTC).
- ADC/AFE I/O timing unconstrained (ok at 50 MSPS by margin).
- `K_50OHM_ON = 1` now matches the schematic logic (non-inverting NPN + normally-open reed K3, derived 2026-12-05 20:35 UTC); relay contact polarity (K0/K1/K3/K4) and the ADC SENSE strap (R3/R4 omitted: VREF 1 V or 0.5 V?) still need a hardware check, see [front end](pcb/analog_front_end.md).

## Next steps
1. Self-test video (as of 2026-12-05 17:52 UTC), app-side, no HW rebuild:
   -2. **Next (2026-12-05 19:38 UTC, built, 0 app warnings, not on HW):** localise the per-record lock loss. Run in order
      (each `make run APP=<v>`, UART to a log): `oscope_main_app_draw_slow_probe` (per-column lock poll: WARN says
      between which stage/column the lock dropped), `oscope_main_app_draw_slow_nofb` (all per-record work, no trace
      stores), `oscope_main_app_draw_slow_lmb` (hot data in the LMB BRAM instead of DDR). Reading: **nofb loses lock**
      -> the CPU's data traffic itself (not the fb writes) starves the VDMA; **lmb holds lock while probe loses** ->
      confirmed, fix = hot data/stack in LMB (enlarge the LMB) or a write-back D-cache with the fb uncached; **lmb still
      loses** -> hypothesis wrong (stack/code/fb stores remain in DDR), next step an ILA. See
      [oscope_main_app](sw/oscope_main_app.md) *Lock-loss localisation variants*.
   -1. **Next (2026-12-05 18:16 UTC):** run the extended stress test (8 new narrow-store phases first, then the
      32-bit ones; 20 phases, one cycle = 120 s): `make run APP=oscope_main_app_ddr_stress`, capture UART with
      `screen -L -Logfile ~/ddr_stress.log /dev/ttyUSB1 115200`. Reading it: lock lost in W8/W16/PX phases but not
      in the 32-bit ones -> narrow-write handling in the SmartConnect/MIG path (fix options: draw with aligned
      32-bit read-modify-write, or 4-pixel/3-word packed stores; or enable narrow support / check the
      SmartConnect config). Nothing lost -> narrow stores are fine and the cause is in the drawing code path
      itself -> next phase would replay `scope_ui_trace_update`. See [oscope_main_app](sw/oscope_main_app.md)
      *DDR stress variant*.
   0. **Built, not run on HW (as of 2026-12-05 17:52 UTC):** sticky CH1 decode + new-bits in `video_print_status`,
      lock watchdog `video_lock_poll` (`vlock lost/regained` in the report), and variants
      `oscope_main_app_no_draw` (capture -> DDR -> stats, static screen, zero CPU fb writes) and
      `oscope_main_app_draw_slow` (draw-only at 2 records/s: ~32 ms drawing, ~470 ms idle). Run, in order:
      `make run APP=oscope_main_app_no_draw`, then `make run APP=oscope_main_app_draw_slow`.
      - no_draw stays locked -> DMA/capture traffic is fine, CPU drawing is the cause. no_draw loses
        lock -> DDR traffic itself (capture/DMA + VDMA) starves vid_out.
      - draw_slow re-locks during the pauses (`re-locked after N ms`) -> recovery works, the problem
        is sustained contention at high draw rate. Never re-locks -> vid_out is stuck, needs a
        SW-controllable vid_out reset (HW change).
      - Read `st=` / `new:`: LOST_EOLLEAD = starvation/underflow was the cause of lost lock.
   a. Diagnostics (now implemented, see 0): add GPIO CH1 sticky vid_out states (FALN_LOCK, EOL/pixel errors) + vtg_ce/SOF to
      `video_print_status`; a cheap lock watchdog (one GPIO read per loop pass) logging the record
      number/time of the FIRST unlock and whether underflow was seen.
   b. Recovery test: if unlocked > ~100 ms, reset + restart VDMA MM2S. Video returns → confirms the
      "stuck after one glitch" theory + safety net; if not, add a SW-controllable vid_out reset
      (GPIO output, HW change).
   c. Reduce the cause: **built (as of 2026-12-05 18:00 UTC), pending HW**: computed plot background (no `bg`
      reads) + 2 stores per trace pixel + wide stores for text. Run `oscope_main_app_draw_only`,
      then `oscope_main_app`.
   Later options: write-back D-cache + flushes; double buffering (tearing only); hardware trace
   layer in the video stream (removes per-record CPU pixel writes entirely).
2. **ADC input, built 2026-12-05 20:35 UTC, pending HW** (`make run APP=oscope_main_app MODE=real`; default `MODE=self_test` = test source; one ELF, mode patched over JTAG, renamed from `oscope_self_test` 2026-12-05 21:10 UTC, built 0 app warnings, host test both modes, `run_app.tcl` checked with a mocked xsdb, **MODE write not yet run on HW**; `APP_AFE_RANGE` 0 = +-20 V, 1 Mohm, DC, no clamp; [app page](sw/oscope_main_app.md)). First HW steps: (1) run with **nothing connected** (BNC open): expect a flat line near 0 V; log the mean / min / max code (offset, noise; the ADA4899 buffer must be enabled, check ADC_READY message); (2) a known signal (DC from a supply or a function generator) on range 0, then step `APP_AFE_RANGE` 1..5 and compare codes with the derived table; (3) check the VREF pin (1.0 V) and relay clicks. Then replace the derived V/code in `calib.h` with measured values.
3. DAC AWG (as of 2026-12-05 21:50 UTC): datasheet numbers verified, `dac_awg` built and simulated, in the BD (`dac_awg_0` @ 0x44A2_0000),
   merged into main. Merged bitstream built 2026-12-05 21:33 UTC (WNS +0.257 ns), `dac_awg_demo` built. Next: run `dac_awg_demo` (`make run APP=dac_awg_demo` (sine/square/triangle,
   log sweep 1-100 kHz, amplitude sweeps) and check AOUT on an external scope; AOUT -> AIN loopback later (user).
4. Decide: retire legacy test patterns 4-6? delete `fpga/archive` (+ legacy `software/oscope_*`)?

## Pending decisions (owner: user, as of 2026-11-29 17:34 UTC)
- Legacy test patterns 4-6 (redundant with 8-10; ~100 LUT).
- DAC AWG ([architecture](rtl/dac_awg_arch.md), as of 2026-12-05 20:24 UTC): DDS + stream are both built; still open: DMA reuse vs a new DMA,
  irq routing (`axi_intc`?), DDS interpolation, RTL synth for music. Decided (user, 2026-12-05 20:40 UTC): VCC reference
  (±3.3 V at AOUT) is the intended design and the reset default.
- Deleting `fpga/archive` and the legacy software apps (all in git; tag before deleting).
