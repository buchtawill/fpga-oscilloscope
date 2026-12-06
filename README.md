# FPGA Oscilloscope

A custom 8-layer, single-channel FPGA oscilloscope board built around a Xilinx Artix-7
**XC7A50T-FTG256** and an **AD9215** 10-bit ADC (run at 50 MS/s), with 256 MB DDR3, a
MicroBlaze V (RISC-V) soft CPU, 1080p60 VGA output and an LTC2630 DAC waveform generator.

![Rev A board running, 7-segment showing "bEEF"](docs/images/beef_7seg.JPG)

- Project page: https://buchtawill.github.io/fpga_scope.html
- Writeup: https://buchtawill.github.io/documents/fpga_writeup.pdf

## What works

Verified on hardware (details and dates: [`agents/status.md`](agents/status.md)):
- DDR3 (full 256 MB test)
- 1080p60 VGA
- The analog front end 
- The full sample datapath with a built-in test source and with
real ADC data (50MSPS, higher rate to come)
- AWG → AOUT → AIN → DDR → screen loopback
- ADC zero / noise calibration
- Power-on bitstream and program boot from QSPI flash

## System

![Board block diagram](docs/diagrams/01_board_block_diagram.png)

Signal flow: BNC → analog front end (relay ranges, op-amp, diff driver) → AD9215 →
`ad9215_capture` (test data mux, trigger, decimation, ring buffer) → AXI DMA → DDR3 → MicroBlaze V
(measure + draw) → VDMA → VGA. The `dac_awg` core drives the AOUT BNC through the LTC2630.

![FPGA block design](docs/diagrams/02_fpga_block_design.png)

More diagrams (capture and AWG internals, their testbenches, the memory map) are in
[`docs/diagrams/`](docs/diagrams/README.md).

## Repository layout

| Path | Contents |
|---|---|
| `board/eagle/` | Eagle schematic, board, and part libraries (rev A) |
| `board/fab/reva/` | Gerbers, drill, pick-and-place, stackup, BOM |
| `board/analog-sim/` | LTspice / PSpice front-end and supply simulations |
| `board/pinout/`, `board/scripts/` | FPGA package / bank pin files, Eagle script generators |
| `fpga/oscope_main/` | The FPGA design: build scripts, block design (`src/bd/system_bd.tcl`), constraints. See its [README](fpga/oscope_main/README.md) |
| `fpga/shared_ip/<ip>/` | Hand-written cores, each with `rtl/` and, where tested, `verif/`, `rdl/`, `scripts/`, `Makefile` |
| `software/oscope_main/` | Scripted Vitis workspace: platform from the XSA, apps in `apps/<app>/src/`, QSPI boot image |
| `tools/` | `xilinx_env.sh` (tool paths), `vivado_limited.sh` (memory cap), image → ROM/header converters |
| `docs/` | Diagrams, datasheets, photos, lessons learned, planning documents |
| `agents/` | Project wiki (architecture, verification, bring-up notes, status, errata). Most detailed docs live here |

### FPGA IP (`fpga/shared_ip/`)

| IP | In the design | Tests | What |
|---|---|---|---|
| `ad9215_capture` | yes | 22 tests, SVA, coverage | ADC capture: trigger (level / external / auto), decimation (sample / peak / average), pre/post-trigger ring buffer, AXIS records, AFE relay control, built-in test waveform source. Registers from SystemRDL |
| `dac_awg` | yes | 11 tests + `spi_master` TB | LTC2630 waveform generator: DDS + wavetable, DC, burst, gain/offset. Registers from SystemRDL |
| `common` | yes | `spi_master` (via `dac_awg`) | `spi_master`, `axil_slave` |
| `seven_seg` | yes | none | AXI-Lite 4-digit 7-segment driver |
| `video_util` | yes | none | `vid_blank_gate`, `axis_stream_mon` |
| `adc_capture`, `afe_ctl` | **no** (legacy) | `adc_capture` only | First bring-up capture / relay cores, replaced by `ad9215_capture`. Still added to the Vivado project as sources but not instantiated |

Architecture and verification write-ups: [`agents/rtl/`](agents/index.md).

## Getting started

### Tools

Vivado + Vitis **2024.1** on Linux (Windows `build.bat` works for the FPGA build only).
Python venv for the register generators (PeakRDL / systemrdl-compiler):

```sh
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

`tools/xilinx_env.sh` is the **only** place that knows where the Xilinx tools are installed.
Every Makefile and script sources it itself, so a fresh shell needs no setup.

```sh
XILINX_ROOT="${XILINX_ROOT:-/tools/Xilinx}"   # per-machine defaults
XILINX_VERSION="${XILINX_VERSION:-2024.1}"
```

Override with env vars (`XILINX_ROOT=/opt/Xilinx make ...`) or edit the defaults. To load the
tools into an interactive shell: `source tools/xilinx_env.sh [vivado] [vitis] [petalinux]`, or
`source boot_env.sh` for all three plus the Python venv.

### Build flow

```sh
# 1. FPGA: project, bitstream and XSA (~6 min)
cd fpga/oscope_main
make proj && make bitstream

# 2. Software: Vitis platform from the XSA + every app ELF
cd ../../software/oscope_main
make

# 3a. Run an app over JTAG (programs the FPGA first)
make run APP=oscope_main_app MODE=real        # or MODE=self_test (internal test source)

# 3b. Or write the boot image to QSPI flash (power-on boot, jumper JP1 = Master SPI)
make flash
```

The software Makefile only depends on the XSA file: a newer XSA rebuilds the platform and
apps. It never runs Vivado unless you ask (`make hw`). Full details:
[`fpga/oscope_main/README.md`](fpga/oscope_main/README.md),
[`agents/sw/vitis_flow.md`](agents/sw/vitis_flow.md), [`agents/sw/qspi_boot.md`](agents/sw/qspi_boot.md).

### Software apps (`software/oscope_main/apps/`)

| App | What |
|---|---|
| `oscope_main_app` | The scope: capture → DMA → measure → draw the trace and panel on VGA. Build variants in `apps/variants.txt` (calibration: `oscope_adc_zero_avg`, `oscope_adc_noise`; video/DDR diagnostics: `*_draw_only`, `*_no_draw`, `*_ddr_stress`, ...) |
| `qspi_boot` | BRAM bootloader: copies app slot 0 (or slot 1 with BTN0 held) from QSPI flash to DDR and jumps to it |
| `dac_awg_demo`, `awg_zero_output` | AWG demo waveforms; AOUT DC level trim over UART |
| `ddr_test` | DDR3 data / address / full-memory test |
| `color_bars` | VGA colour bars (video bring-up); `make run APP=color_bar_image` loads an image over JTAG |

Host-side tests: `apps/oscope_main_app/test/` (`host_sim.c`) and `apps/qspi_boot/test/`.

### Verification

Each tested IP has a self-checking SystemVerilog testbench run with xsim:

```sh
cd fpga/shared_ip/ad9215_capture      # or fpga/shared_ip/dac_awg
make regress JOBS=4                   # every test, fresh random seeds, summary table
make test TEST=test_trigger_level SEED=123
make tests                            # list the tests
make waves TEST=<test> SEED=<n>       # rerun one test in the GUI
make synth                            # out-of-context synth + impl
```

Seeds go into the log names (`build/logs/`), so any failure can be rerun exactly. Register RTL,
the C headers and the testbench register package are generated from `rdl/*.rdl` (`make regs`;
the generated files go to `rdl/out/`, which is not committed).

## Memory limit for Vivado builds

Vivado runs launched from the Makefiles go through `tools/vivado_limited.sh`, which wraps
`vivado` in a transient `systemd-run --user --scope` unit so a runaway synth/impl can't crash
the whole machine:

| Limit | Value | Behavior |
|-------|-------|----------|
| `MemoryHigh` (soft) | **26G** | kernel throttles and reclaims aggressively above this |
| `MemoryMax` (hard) | **27G** | processes in the scope are OOM-killed above this |

Swap is disabled for the scope (`MemorySwapMax=0`) so the hard limit can't be sidestepped.

**These values are tuned for a 32 GB machine and must be changed per machine.** Leave a few GB
of headroom for the OS/desktop. Override without editing files:

```sh
VIVADO_MEM_HIGH=12G VIVADO_MEM_MAX=14G make bitstream
```

or change the defaults at the top of `tools/vivado_limited.sh`. To bypass the wrapper entirely:
`make VIVADO=vivado ...` (needs Vivado already on `PATH`). Requires a systemd user session with
the `memory` controller delegated (default on Ubuntu 22.04+); otherwise the wrapper warns and
runs Vivado unlimited. Only `make`-launched Vivado is covered; a Vivado started by hand needs
`tools/vivado_limited.sh <args>`.

## Further reading

- [`agents/status.md`](agents/status.md): what is verified, open issues, next steps
- [`agents/index.md`](agents/index.md): the full wiki (PCB, RTL, software pages)
- [`agents/pcb/errata.md`](agents/pcb/errata.md): rev A issues and rev B changes
- [`docs/diagrams/`](docs/diagrams/README.md): all block diagrams and how to regenerate them

## License

MIT, see [LICENSE](LICENSE). This covers the code, RTL, board files and docs in this repo, except:

- `docs/*.pdf` datasheets: © Analog Devices, included for reference only.
- Vivado / Vitis generated or template files (e.g. `fpga/shared_ip/seven_seg/rtl/axi_seven_seg_v1_0*.v`,
  `fpga/oscope_main/src/bd/system_bd.tcl`, MIG `.prj` files): subject to AMD's terms.
- Third-party Eagle libraries in `board/eagle/lib/`: their original licenses.
