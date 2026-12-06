# Wiki Index

Catalog of every page. Agents: read this first, then drill into pages. Update on
every page create/rename/delete. Rules: [RULES.md](RULES.md). History: [log.md](log.md).

## Overview
- [Status](status.md): **start here**: what is verified on hardware (VGA, DDR, capture, real ADC, AWG loopback, calibration), open issues, next steps, pending decisions
- [System overview](overview.md): what the scope is, parts, repo map

## PCB (`pcb/`)
- [Analog front end](pcb/analog_front_end.md): input attenuation relays, op-amp, single-to-differential, ADC drive, the six AFE ranges, measured zero offsets / bias current, bandwidth roll-off
- [ADC (AD9215)](pcb/adc_ad9215.md): AD9215BRUZ-105 (10-bit, up to 105 MSPS), interface to the FPGA, two's-complement output, measured noise floor
- [Board stackup](pcb/board_stackup.md): 8-layer stackup, impedance control, fab
- [DDR3 layout](pcb/ddr3_layout.md): MT41J128M16 x16, banks, MIG settings
- [Power](pcb/power.md): ADP5052 PMIC, LDOs, DDR termination
- [FPGA pinout & banks](pcb/fpga_pinout.md): XC7A50T-FTG256 bank usage, IO standards, pin files, QSPI flash + button pins
- [DAC output (LTC2630)](pcb/dac_ltc2630.md): U5 LTC2630-LZ12 + ADA4899 to the AOUT BNC, SPI pins, transfer function, power-on level, datasheet numbers (verified), VCC-reference mode, measured 0 V code 2063, calibration procedure
- [Errata & lessons learned](pcb/errata.md): rev A issues and fixes for rev B (incl. STM32 USB host, uncompensated divider, ADA4899 bias, MODE strap, symbol vs fitted parts)

## RTL (`rtl/`)
- [Datapath](rtl/datapath.md): end-to-end sample path ADC → ad9215_capture → DMA → DDR3 → display, clocks, history
- [MicroBlaze system](rtl/microblaze_system.md): oscope_main BD cells + address map (64 KB LMB, dac_awg_0, axi_qspi_flash, axi_gpio_btn), interrupts, utilization, DMA notes
- [Video pipeline](rtl/video_pipeline.md): VDMA, fixed 1080p VTC, vid_out, ADV7125 DAC wiring, VGA bring-up, CPU-traffic lock-loss root cause + LMB fix
- [Custom IP](rtl/custom_ip.md): current `fpga/shared_ip` cores, what's in the BD, module-ref pitfalls
- [Legacy IP](rtl/legacy_ip.md): superseded adc_capture/afe_ctl, 2023 ip_repo, adc_bringup float math (reference only)
- [ad9215_capture architecture](rtl/ad9215_capture_arch.md): datapath, HW/SW split, ring FSM, record header, register map, waveform generator, open questions
- [ad9215_capture verification](rtl/ad9215_capture_verif.md): xsim SV testbench, test list, how to run, xsim bugs, open items
- [DAC AWG architecture](rtl/dac_awg_arch.md): `dac_awg` LTC2630 waveform generator (in the BD, HW-validated): datapath, registers, max update rate, BD plan, music options
- [dac_awg verification](rtl/dac_awg_verif.md): xsim TB with an LTC2630 datasheet timing model, tests, generic spi_master TB, mutation results
- [Build flow](rtl/build_flow.md): oscope_main make targets, tooling (env, memory cap, logs), BD source control, Vivado known issues
- [BD Tcl editing](rtl/bd_tcl_editing.md): worked example of a headless block-design edit script (module ref, monitor-mode AXIS tap, GPIO, interconnect, clock moves) + pitfalls

## Software (`sw/`)
- [Vitis flow](sw/vitis_flow.md): scripted oscope_main Vitis workspace, XSA handoff, app list (color_bars, ddr_test, oscope_main_app + calibration variants, dac_awg_demo, awg_zero_output, qspi_boot; make boot-image / flash), build variants, LMB build options, JTAG image loader (color_bar_image)
- [oscope_main_app](sw/oscope_main_app.md): full-datapath scope app (run-time MODE self_test|real; was oscope_self_test; HW-validated), DAC sequencer, the oscope_adc_zero_avg / oscope_adc_noise calibration variants and results; architecture: modules, DDR/LMB map, register settings, trace drawing, diagnostic variants, timing budget
- [QSPI boot](sw/qspi_boot.md): bitstream + app slots in the S25FL128L config flash (U4), LMB bootloader, MCS packing, `make flash`; HW-validated 2026-12-06 (slot 0 default, BTN0 = slot 1, JP1 Master SPI), memory-map drawio

## Diagrams (`docs/diagrams/`, draw.io)
- [Diagram index](../docs/diagrams/README.md): board block diagram, FPGA block design, ad9215_capture RTL + testbench, dac_awg RTL + testbench, memory maps (QSPI flash + MicroBlaze V), shared colour palette
