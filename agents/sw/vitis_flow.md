---
title: Vitis flow (oscope_main)
area: sw
updated: 2026-12-06 00:30 UTC
sources: [software/oscope_main/Makefile, software/oscope_main/scripts/, software/oscope_main/apps/, tools/img_to_header.py]
---
# Vitis flow (`software/oscope_main`)

Scripted Vitis 2024.1 (Python API, SDT flow) workspace for the [MicroBlaze system](../rtl/microblaze_system.md),
modeled on `motion_capture/vitis/kv260_ov9281/scripts`. `workspace/` and `logs/` are generated, never committed.

| Command | Does |
|---|---|
| `make` | platform (if the XSA is newer) + every `apps/<app>/src` ELF |
| `make <app>` | rebuild one app (`scripts/build_app_only.py <app>`) |
| `make run APP=<app>` | `xsdb scripts/run_app.tcl`: program FPGA (bit from platform export) + download ELF; `HW_SERVER=<host>` for remote JTAG |
| `make run APP=oscope_main_app [MODE=self_test\|real]` | default **`real`** (ADC input; Makefile default since 2026-12-05 22:35 UTC; plain xsdb without a mode write still boots `self_test` = test source). `run_app.tcl <app> mode=<m>` writes the magic word into the ELF's `g_run_mode` (address via the toolchain `nm`) after `dow`, before `con`; the draw-only / stress variants accept and ignore it. `MODE` is per app: `color_bar_image` keeps `auto\|running\|halt` (default auto); the Makefile rejects invalid values; the mode write is validated on HW (as of 2026-12-05) |
| `make run APP=color_bar_image [IMAGE=<path>] [SIZE=720x720] [MODE=auto\|running\|halt]` | run `color_bars`, then scan an image into the live framebuffer over JTAG, line by line (see *JTAG image loader*); log in `logs/run_color_bar_image.log` |
| `make boot-image` / `make flash` / `make flash-app APP= SLOT= [MODE=]` | QSPI boot image (updatemem + pack_app.py + MCS) and flash programming, see [QSPI boot](qspi_boot.md) (`make flash` HW-validated by the user 2026-12-06: bitstream + bootloader @0x0, slot 0 `oscope_main_app` MODE=real @0x400000, slot 1 `color_bars` @0x500000; power-on boots slot 0, BTN0 held = slot 1, JP1 = Master SPI; `flash-app` not yet exercised) |
| `make hw` | `make -C fpga/oscope_main bitstream` (explicit only) |

- **Handoff:** the only HW->SW dependency is the file `fpga/oscope_main/oscope_main_proj/oscope_main_proj.xsa`
  (written by `make bitstream`). A newer XSA re-creates the platform (`create_vitis.py --platform-only`)
  and every app. The SW Makefile never runs Vivado implicitly.
- Platform: cpu `microblaze_0`, domain `standalone_microblaze_0`. Apps use the `empty_application`
  template (it auto-collects `src/*.c` via `aux_source_directory`: flat `src/`, no subdirectories);
  an app may ship its own `lscript.ld`. Template defaults: `-O0 -g3`, stack 0x400 (1 KB), heap 0x800.
- Per-app build options (`APP_BUILD_OPTIONS` in `scripts/vitis_common.py`, added 2026-11-30 04:39 UTC,
  used by `oscope_main_app`): copy generated files (e.g. `ad9215_capture_regs.h`) into the
  component `src/`, set the optimization level in `UserConfig.cmake`, set the default stack size in
  `lscript.ld`. The copied files are not Makefile dependencies (rebuild the app after regenerating).
  Editing `vitis_common.py` makes the next `make` re-create the platform (it is a stamp dependency).
- SDT BSP: no `XPAR_*_DEVICE_ID`; `LookupConfig(base address)`. VDMA MM2S direction = `XAXIVDMA_READ`.
- Print format for all apps/scripts: `INFO [app::function] msg` (also `WARN`/`ERROR`).
- Every app writes a 4-hex-digit boot code to the 7-seg (`reg0[15:0]`, bits 15:12 leftmost) as the
  FIRST statement of `main`, so a running app is visible even without UART.

## Apps
| App | Runs from | Purpose | 7-seg |
|---|---|---|---|
| `color_bars` | DDR | 8 SMPTE bars, 1080p, framebuffer 0x8100_0000 (3 B/px, stride 5760), VDMA MM2S circular; DDR mailbox 0x80FF_FF00 for the image loader | `C01B` booted/running, `FA11` VDMA failed |
| `ddr_test` | LMB only (all sections < 0x4000; 0x3A18 used) | data bus walk 1/0, Barr address bus, byte/halfword lanes, full 256 MB addr-in-addr + inverse | `0DD0` running, `0DD3` pass, `FA11` fail |
| `oscope_main_app` | DDR code, data/stack in LMB (-O2) | full datapath: capture (self_test: test source, or real: ADC + the DAC sweep 100 Hz-10 kHz on AOUT; `MODE=`) -> DMA -> DDR -> scope screen (graticule, red trace, stats panel); 500 us/div, decim 200 (250 kS/s), default AFE range 2; hot data + 16 KB stack in the 64 KB LMB; HW-validated (as of 2026-12-05); see [oscope_main_app](oscope_main_app.md) | `05C0` booted, `05C1` running ok, `05CE` record error, `FA11` VDMA, `FA12` capture/DMA init |
| `awg_zero_output` | DDR (-O2) | AOUT static DC level = `OFFSET.CODE` (dac_awg disabled, idle code, 0 V nominal 2048, board-calibrated **2063**), UART keys to trim it (`+ - > <` code +-1/+-16, `0`, `z`/`Z` zero code, `h`/`l` full scale, `s`, `?`), prints code / nominal V / LAST_FRAME / FRAME_COUNT. No video, no ADC. Same extra file / -O2 as dac_awg_demo. Calibration procedure: [DAC output](../pcb/dac_ltc2630.md). HW-run by the user 2026-12-05 (found the 0 V code 2063) | code as 4 hex digits (`0800` = 0 V), `FA11` core not found |
| `dac_awg_demo` | DDR (-O2) | DAC demo on AOUT: sine / square / triangle, 20 s each: 10 s log sweep 1 kHz-100 kHz full scale, 5 s amplitude 0-100 % at 1 kHz, 5 s at 100 kHz; loops; UART progress every second. Needs `dac_awg_regs.h` (`make -C fpga/shared_ip/dac_awg regs`). **HW-validated by the user 2026-12-05** (time not recorded); `OFFSET_0V` 2063 | `DAC0` booted, `DAC1`/`DAC2`/`DAC3` sine/square/triangle, `FA11` core not found |
| `oscope_adc_zero_avg` | variant of `oscope_main_app` (`variants.txt`) | zero-level calibration: HW average 1024, 48.83 kS/s, range 2 (/5 x1), zero cal applied, noise floor in dBFS; HW-run 2026-12-05 | as `oscope_main_app` |
| `oscope_adc_noise` | variant of `oscope_main_app` | raw 50 MS/s noise floor, range 4 (/1 x1), BNC shorted; HW-run 2026-12-05 (-57.6 dBFS) | as `oscope_main_app` |
| `qspi_boot` | LMB only (all sections in `lmb_bram_0`, ~16.7 KB, `-Os`) | first-stage bootloader, not run via `make run`: baked into the bitstream LMB by `make boot-image` / `make flash`; HW-validated 2026-12-06 (user); see [QSPI boot](qspi_boot.md); built with `APP_BUILD_OPTIONS` `all_in_lmb` (every `> mig_0` -> `lmb_bram_0`), `heap_size` 0, stack 0x800; register-level axi_quad_spi / axi_gpio | `B00s` loading slot s, `Es0e` halt |

## JTAG image loader (`make run APP=color_bar_image`, as of 2026-11-30 04:27 UTC)
Plain `color_bars` + an image written into its live framebuffer from the host. The VDMA re-reads
DDR every frame, so each written row shows up on the monitor immediately (scan-in effect).
Built and tested offline only (tclsh with mocked xsdb commands; Makefile `make -n`); **not yet run on hardware.**

1. `scripts/color_bar_image.py` (repo `.venv` Python): `tools/img_to_header.py` resize (fit within
   `SIZE`, keep aspect, Lanczos, never upscales) + BGR24 to `logs/color_bar_image.bgr24`; width cropped
   to a multiple of 4 and x0 aligned to 4 px, so every row is whole 32-bit words at word-aligned
   addresses. Centred: default 720x720 at x=600 y=180 (row 2160 B = 540 words, first row 0x810F_D908).
   Default image `software/oscope_main/assets/mini_tc_quad_720.jpg`.
2. `scripts/load_image.tcl` (one xsdb session; `source`s `run_app.tcl` as a library, so
   `HW_SERVER` works the same): program FPGA, `dow color_bars.elf`, **clear the mailbox + scratch
   word while the hart is still halted**, `con`.
3. Access method (`MODE`, default `auto`): probe a scratch word (write 2 patterns with the hart
   running, `mwr -force -bypass-cache-sync`, read back) on the `Hart #0` target, then on the `RISC-V`
   debug-module target. First that passes = `running` mode. None: `halt` mode (`stop`, write all
   rows, `con`; polling the mailbox is `stop`/`mrd`/`con` every 500 ms, so xsdb prints its own
   stop messages). `MODE=running` fails instead of falling back; `MODE=halt` skips the probe.
4. Wait for `MBOX_READY` (timeout 20 s, `--ready-timeout`), then one `mwr <addr> <540 words>` per
   row (`binary scan iu*`, little-endian, so DDR bytes stay B,G,R), progress every 10 %, read-back of
   the last row, final `N B in T s = R B/s` (the JTAG write rate).

DDR mailbox (shared by `apps/color_bars/src/main.c` and `load_image.tcl`): the MDM AXI path maps
only DDR, not peripherals, so readiness goes through DDR.

| Address | Use |
|---|---|
| 0x80FF_FF00 | status: `0` booting (written first in `main`), `0xC01BF00D` bars drawn + VDMA running (written after the VDMA status check), `0xC01BFA11` VDMA failed |
| 0x80FF_FF10 | loader scratch word for the access probe (the app never touches it) |

Clear of the program (ELF 0x8000_0000.., ~22 KB incl. 1 KB stack + 2 KB heap, as of 2026-11-30 04:27 UTC) and of the framebuffer (0x8100_0000..0x815E_EBFF).

> [!unverified] Running-hart DDR writes need `mdm_1` C_DBG_MEM_ACCESS=1 (MDM AXI master into the DDR
> SmartConnect; hardware rebuild in progress as of 2026-11-30 04:27 UTC). Whether xsdb 2024.1 uses it for
> MicroBlaze V, and on which target (`Hart #0` or `RISC-V`), is not known: the `auto` probe log
> answers it on the first run. The JTAG write rate (B/s) is not measured yet.

`tools/img_to_header.py IN OUT [--size WxH] [--name n]`: OUT `.h` = C header (`<N>_WIDTH/_HEIGHT/_STRIDE`,
`static const uint8_t <n>_bgr24[]`), `.bgr24`/`.raw` = raw BGR24 bytes, `.jpg/.png` = resize only.
The earlier photo-in-ELF overlay (generated `tc_image.h`, 1.5 MB ELF) was removed 2026-11-30 04:27 UTC; the
asset moved to `software/oscope_main/assets/`.

## Build variants (as of 2026-12-05 23:30 UTC)
`software/oscope_main/apps/variants.txt` (`<variant> <source_app> <DEFINE[=v]>...`) is the single
list of variants, read by the Makefile (app list + source deps) and `scripts/vitis_common.py`
(builds from the source app's `src/`, inherits its `APP_BUILD_OPTIONS`, adds the defines to
`USER_COMPILE_DEFINITIONS`). Run like any app: `make <variant>`, `make run APP=<variant>`.
- `oscope_main_app_draw_only` = `oscope_main_app` with `APP_DRAW_ONLY=1`: no ad9215_capture /
  DMA; synthetic 10 kHz / 512-code sine records at 100/s, moving 3 samples per record, through the
  same measure + incremental draw path; same video status line. Purpose: isolate whether CPU
  framebuffer traffic alone unlocks vid_out.
- `oscope_main_app_no_draw` = `APP_NO_DRAW=1`: full capture -> DMA -> DDR -> parse/stats path, static
  screen drawn once, no per-record trace and no panel updates (zero CPU framebuffer writes after
  init); VDMA still scans out. Built 2026-12-05 17:52 UTC, HW-run 2026-12-05 (910 wfm/s, locked).
- `oscope_main_app_draw_slow` = `APP_DRAW_ONLY=1 APP_DRAW_ONLY_RATE_HZ=2U`: draw-only at 2
  records/s (drawing ~32 ms, ~470 ms idle). Values pass through `USER_COMPILE_DEFINITIONS` as
  `-DNAME=value` (checked on the compile line). Built 2026-12-05 17:52 UTC, HW-run 2026-12-05 (lost lock once per record).
- `oscope_adc_zero_avg` = `APP_ADC_ZERO=1 APP_ZERO_AVG=1 APP_AFE_RANGE=2` (hardware-averaged (range 4 -> 2 fixed 2026-12-06 00:30 UTC per `variants.txt`) zero level) and `oscope_adc_noise` =
  `APP_ADC_ZERO=1 APP_ZERO_NOISE=1 APP_AFE_RANGE=4` (raw 50 MS/s noise floor): calibration variants, see [oscope_main_app](oscope_main_app.md).
  `make run APP=oscope_adc_zero_avg|oscope_adc_noise` (no `MODE`: the Makefile only passes it for `oscope_main_app%`; the
  variants force real mode, a given `MODE` is warned about and ignored). Built 2026-12-05 22:54 UTC, HW-run 2026-12-05 (range: zero_avg 2, noise 4).
- `oscope_main_app_ddr_stress` = `APP_DDR_STRESS=1`: grey framebuffer + CPU DDR access phases (bank 0 vs
  bank 3, seq/col, W/R) to find what breaks vid_out lock; see [oscope_main_app](oscope_main_app.md).
  Built 2026-12-05 18:09 UTC, HW-run 2026-12-05 (never lost lock).
- `oscope_main_app_draw_slow_probe` (`APP_LOCK_PROBE=1`), `..._draw_slow_nofb` (`+ APP_NO_FB_WRITES=1`),
  `..._draw_slow_lmb` (`+ APP_HOT_IN_LMB=1`; all with `APP_DRAW_ONLY=1 APP_DRAW_ONLY_RATE_HZ=2U`): lock-loss
  localisation, see [oscope_main_app](oscope_main_app.md). The lmb variant needs a per-variant lscript patch:
  `apply_build_options` in `scripts/vitis_common.py` inserts an `.lmb_bss (NOLOAD)` output section in `lmb_bram_0`
  (before `.bss`) when the variant's defines contain `APP_HOT_IN_LMB=1`. Built 2026-12-05 19:38 UTC, HW-run 2026-12-05 19:44 UTC (found the root cause, [video pipeline](../rtl/video_pipeline.md)). Diagnostic variants, kept for reference.
  Editing `vitis_common.py` makes `make` recreate the whole platform + workspace (~minutes).
- **LMB options in `vitis_common.py` `APP_BUILD_OPTIONS` (all `oscope_main_app` builds since 2026-12-05):** `lmb_bss` adds the `.lmb_bss (NOLOAD)` section in `lmb_bram_0` (statics tagged `SCOPE_HOT_DATA` / `section(".bss.lmb")`, zeroed by `main`), `stack_in_lmb` moves `.stack` into the LMB and patches `_end = _heap_end;`. The second is essential: crt0 clears `memset(__bss_start, 0, _end - __bss_start)`, and the default `_end = .` lands at the LMB stack top (below `__bss_start`) = negative length, wiping DDR (symptom: garbage counters, 38 s boot, record timeouts; fixed 2026-12-05 22:15 UTC).

## Legacy apps
`software/oscope_*` (outside `oscope_main/`) target the archived `fpga/archive` designs
(MicroBlaze classic, pre-SDT BSP, legacy IP such as `adc_ctl`); they do not build against the
current platform. Reference only.

## Known issues
- `Xil_DCacheDisable()` / `Xil_ICacheDisable()` are **empty macros** in the MicroBlaze V standalone
  BSP (`xil_cache.h`). Caches stay on. ddr_test relies on the write-through D-cache + invalidate
  before every read-back instead.
- **HW-verified 2026-11-27:** `make run APP=ddr_test` (JTAG on the Linux machine, UART on
  `/dev/ttyUSB1` 115200): all 5 tests PASS, 0 errors over 256 MB, about 3 min total. xsdb shows
  MicroBlaze V as `RISC-V` -> `Hart #0`, which appears a moment after programming
  (`run_app.tcl` retries for up to 5 s).
- **HW-verified 2026-11-29 18:55 UTC:** `color_bars` drives 1080p60 VGA (vid_out locked, 0 starve). It also prints
  the VDMA MM2S registers once and, every 2 s, the video-output debug GPIO (`axi_gpio_vid` @
  0x4000_0000) with a one-line verdict. The AXIS stream monitor readout was removed from the app and
  BD (2026-11-29 19:22 UTC). `make run` is run by the user (as of 2026-11-29 18:55 UTC); Claude only builds.
- Framebuffer format (HW-verified 2026-11-29 18:57 UTC): packed 24 bpp, memory bytes B, G, R (= DRM `RGB888`, ffmpeg
  `bgr24`); details in [Video pipeline](../rtl/video_pipeline.md) *Framebuffer pixel format*.
