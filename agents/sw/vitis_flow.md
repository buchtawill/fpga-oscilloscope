---
title: Vitis flow (oscope_main)
area: sw
updated: 2026-11-27
sources: [software/oscope_main/Makefile, software/oscope_main/scripts/, software/oscope_main/apps/]
---
# Vitis flow (`software/oscope_main`)

Scripted Vitis 2024.1 (Python API, SDT flow) workspace for the [MicroBlaze system](../rtl/microblaze_system.md),
modeled on `motion_capture/vitis/kv260_ov9281/scripts`. `workspace/` and `logs/` are generated, never committed.

| Command | Does |
|---|---|
| `make` | platform (if the XSA is newer) + every `apps/<app>/src` ELF |
| `make <app>` | rebuild one app (`scripts/build_app_only.py <app>`) |
| `make run APP=<app>` | `xsdb scripts/run_app.tcl`: program FPGA (bit from platform export) + download ELF; `HW_SERVER=<host>` for remote JTAG |
| `make hw` | `make -C fpga/oscope_main bitstream` (explicit only) |

- **Handoff:** the only HW->SW dependency is the file `fpga/oscope_main/oscope_main_proj/oscope_main_proj.xsa`
  (written by `make bitstream`). A newer XSA re-creates the platform (`create_vitis.py --platform-only`)
  and every app. The SW Makefile never runs Vivado implicitly.
- Platform: cpu `microblaze_0`, domain `standalone_microblaze_0`. Apps use the `empty_application`
  template (it auto-collects `src/*.c`); an app may ship its own `lscript.ld`.
- SDT BSP: no `XPAR_*_DEVICE_ID`; `LookupConfig(base address)`. VDMA MM2S direction = `XAXIVDMA_READ`.
- Print format for all apps/scripts: `INFO [app::function] msg` (also `WARN`/`ERROR`).
- Every app writes a 4-hex-digit boot code to the 7-seg (`reg0[15:0]`, bits 15:12 leftmost) as the
  FIRST statement of `main`, so a running app is visible even without UART.

## Apps
| App | Runs from | Purpose | 7-seg |
|---|---|---|---|
| `color_bars` | DDR | 8 SMPTE bars, 1080p, framebuffer 0x8100_0000 (3 B/px, stride 5760), VDMA MM2S circular | `C01B` booted/running, `FA11` VDMA failed |
| `ddr_test` | LMB only (all sections < 0x4000; 0x3A18 used) | data bus walk 1/0, Barr address bus, byte/halfword lanes, full 256 MB addr-in-addr + inverse | `0DD0` running, `0DD3` pass, `FA11` fail |

## Known issues
- `Xil_DCacheDisable()` / `Xil_ICacheDisable()` are **empty macros** in the MicroBlaze V standalone
  BSP (`xil_cache.h`). Caches stay on. ddr_test relies on the write-through D-cache + invalidate
  before every read-back instead.
- **HW-verified 2026-11-27:** `make run APP=ddr_test` (JTAG on the Linux machine, UART on
  `/dev/ttyUSB1` 115200): all 5 tests PASS, 0 errors over 256 MB, about 3 min total. xsdb shows
  MicroBlaze V as `RISC-V` -> `Hart #0`, which appears a moment after programming
  (`run_app.tcl` retries for up to 5 s).
- > [!unverified] color_bars not run yet: VDMA output and R/G/B lane order (`put_pixel()`
  > assumes memory bytes B,G,R).
