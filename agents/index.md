# Wiki Index

Catalog of every page. Agents: read this first, then drill into pages. Update on
every page create/rename/delete. Rules: [RULES.md](RULES.md). History: [log.md](log.md).

## Overview
- [System overview](overview.md): what the scope is, block diagram, where everything lives

## PCB (`pcb/`)
- [Analog front end](pcb/analog_front_end.md): input attenuation relays, op-amp, single-to-differential, ADC drive
- [ADC (AD9215)](pcb/adc_ad9215.md): 10-bit 65 MSPS ADC, interface to the FPGA
- [Board stackup](pcb/board_stackup.md): 8-layer stackup, impedance control, fab
- [DDR3 layout](pcb/ddr3_layout.md): MT41J128M16 x16, banks, MIG settings
- [Power](pcb/power.md): ADP5052 PMIC, LDOs, DDR termination
- [FPGA pinout & banks](pcb/fpga_pinout.md): XC7A50T-FTG256 bank usage, IO standards, pin files
- [Errata & lessons learned](pcb/errata.md): rev A issues and fixes for rev B

## RTL (`rtl/`)
- [Datapath](rtl/datapath.md): end-to-end sample path ADC → FPGA → memory → display
- [ADC capture & math](rtl/adc_capture.md): `adc_bringup` modules, float conversion, auto-attenuation
- [MicroBlaze system](rtl/microblaze_system.md): block design, MIG, AXI, peripherals
- [Video pipeline](rtl/video_pipeline.md): VTC, TPG, VDMA, AXI4-Stream to video out
- [Custom IP](rtl/custom_ip.md): `fpga/shared_ip` cores (adc_capture, afe_ctl, axil_slave) + legacy ip_repo
- [ad9215_capture architecture](rtl/ad9215_capture_arch.md): datapath, HW/SW split, ring FSM, record header, register map, open questions (draft)
- [ad9215_capture verification](rtl/ad9215_capture_verif.md): xsim SV testbench, test list, how to run, xsim bugs, open items
- [Build flow](rtl/build_flow.md): oscope_main scripts, shared_ip sims, archive

## Software (`sw/`)
- [Vitis flow](sw/vitis_flow.md): scripted oscope_main Vitis workspace, XSA handoff, color_bars + ddr_test apps
