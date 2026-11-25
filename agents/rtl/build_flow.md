---
title: Build Flow
area: rtl
updated: 2026-11-25
sources: [fpga/oscope_main/, fpga/shared_ip/, fpga/archive/]
---
# Build flow

```
fpga/
  oscope_main/       active design (modeled on motion_capture/vivado/kv260_ov9281)
    create_proj.tcl  build_synth_impl.tcl  export_bitstream.tcl  export_bd.tcl
    Makefile  build.bat  README.md
    src/bd/system.tcl (write_bd_tcl export)  src/bd/mig_b.prj
    src/constraints/{oscope_main,timing}.xdc
  shared_ip/<ip>/{rtl,verif,Makefile}
  archive/           old projects + ip_repo + their Makefile/build.bat
```

- `make proj|build|bitstream|gui|bdtcl` (Linux) / `build.bat ...` (Windows, Vivado
  2024.1 at `C:\Xilinx\Vivado\2024.1`, override `VIVADO_DIR`). Build from a local drive.
- `create_proj.tcl` adds shared RTL first (module refs), XDCs, then sources
  `src/bd/system.tcl` and makes the wrapper top.
- The block design is edited in the GUI and exported with `make bdtcl`; commit `system.tcl`.

## Status
> [!unverified] `src/bd/system.tcl` not created yet. Plan: start from
> `archive/oscope_microblaze_video` in 2024.1, add DMA/capture/AFE, export. Record the
> first build (WNS, IP-upgrade notes) here.
