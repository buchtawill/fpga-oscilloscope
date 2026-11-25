---
title: Build Flow
area: rtl
updated: 2026-11-25
sources: [fpga/Makefile, fpga/build.bat, fpga/oscope_mblaze_adcstream/create_proj.tcl]
---
# Build flow

```
fpga/<proj>/
  project.tcl          proj_name, part (xc7a50tftg256-1), top, sim_top
  create_proj.tcl      → <proj>_proj/ (gitignored)
  export_bitstream.tcl → .bit, .xsa, timing/util reports
  src/{hdl,constraints,sim,ip,bd}
```

- Linux: `cd fpga && make project|bitstream PROJ=<proj>`
- Windows: `fpga\build.bat project|bitstream|bdtcl|clean <proj>` (Vivado 2024.1 at
  `C:\Xilinx\Vivado\2024.1`, override `VIVADO_DIR`). Build from a local drive, not `\\wsl$`.
- BD stored as native `.bd` + `ip/*.xci` + MIG `.prj`; `create_proj.tcl` copies it into the
  build dir. `make bdtcl` exports `src/bd/design_1.tcl`, which is then preferred.
- IP is auto-upgraded when opened in a newer Vivado (logs in build dir).

## Status
> [!unverified] No project has been rebuilt from scripts yet. Record the first
> successful build (Vivado version, WNS, any IP-upgrade issues) here and in the log.

See [MicroBlaze system](microblaze_system.md), [Custom IP](custom_ip.md).
