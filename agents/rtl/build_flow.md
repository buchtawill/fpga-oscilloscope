---
title: Build Flow
area: rtl
updated: 2026-11-27
sources: [fpga/oscope_main/, fpga/shared_ip/, fpga/archive/]
---
# Build flow

```
fpga/
  oscope_main/       active design (modeled on motion_capture/vivado/kv260_ov9281)
    oscope_top_project.tcl  build_synth_impl.tcl  export_bitstream.tcl  export_bd.tcl
    Makefile  build.bat  README.md
    src/bd/system_bd.tcl (write_bd_tcl export)  src/bd/mig_b.prj
    src/constraints/{oscope_main,timing}.xdc
    oscope_main_proj/  generated project, never committed
  shared_ip/<ip>/{rtl,verif,Makefile}
  archive/           old projects + ip_repo + their Makefile/build.bat
```

- `make proj|build|bitstream|gui|bdtcl` (Linux) / `build.bat ...` (Windows, Vivado
  2024.1 at `C:\Xilinx\Vivado\2024.1`, override `VIVADO_DIR`). Build from a local drive.
- `oscope_top_project.tcl` adds shared RTL (module refs), XDCs, then sources
  `src/bd/system_bd.tcl`, which creates `design_1` **inside** `oscope_main_proj/`.
  Nothing in the build writes back to `src/`.

## Block design source control (user rule, 2026-11-26)
1. Edit `design_1` only in `oscope_main_proj/` (GUI or Tcl).
2. Build through bitstream (`build.bat bitstream`).
3. `build.bat bdtcl` runs `export_bd.tcl`: it exits 1 unless impl_1 shows
   "write_bitstream Complete", 100%, no NEEDS_REFRESH, and `design_1_wrapper.bit` is newer than
   `design_1.bd`; then `write_bd_tcl -force src/bd/system_bd.tcl` (default options, no layout).
4. Commit `system_bd.tcl`.

`build.bat proj` / `clean` **delete `oscope_main_proj/`**: export first or lose BD edits.

## Known issues
- Vivado 2024.1 crashes in `launch_runs` at "IPCACHE runCacheChecks()" when several IPs
  changed at once (unreadable xgui file, then heap corruption; `maxThreads 1` does not help).
  Workaround: `generate_target` + launch each changed IP's OOC run one at a time in a separate
  session, then run `export_bitstream.tcl`. Clearing `oscope_main_proj.cache/ip` also done.
  Evidence (scratch logs, 2026-11-26): 5 attempts, all died at `IPCACHE: runCacheChecks()
  calling threadPool finishWork()` with no error (one left an hs_err dump); attempt 1 failed
  sourcing `intf_reset_v1_0/xgui/reset_v1_0.tcl`, which exists on disk. Points to a race in the
  parallel IP-cache check, not the design.
  2026-11-27: same symptom in `open_bd_design` (batch, twice in a row): "couldn't read file"
  for existing Vivado Tcl files (`v_vid_gt_bridge` rule, `roe_framer_v3_0/automation/auto_utils.tcl`),
  while an xsim run was active in another process. Not just the IP cache; cause unknown
  (file-read failures in Vivado's own data dir; antivirus/file locking unverified).
  > [!unverified] Untried fixes: `config_ip_cache -disable_cache`, or `generate_target` +
  > serial OOC runs in `export_bitstream.tcl` before `launch_runs`.
- Module-reference interface params are cached in `oscope_main_proj.gen/sources_1/bd/mref/<module>/component.xml`.
  After changing `X_INTERFACE_PARAMETER` attributes, delete that dir (BD closed) or the old values stay.
- Don't hardcode `FREQ_HZ` in module-ref attributes: MIG `ui_clk` is 87,504,375 Hz, not 87.5 MHz
  (BD 41-237/238). Leave it out so the BD propagates the real clock.
- `clk_wiz` as PLL fed by a MIG UI clock fails placement (REQP-1712: PLLE2 ZHOLD needs a
  clock-capable pin). Use `PRIMITIVE MMCM`, as clk_wiz_vidout / clk_wiz_adc do.
- XDC `IOSTANDARD ... [get_ports -of_objects [get_iobanks N]]` only matches ports already placed
  when that line runs; put per-port IOSTANDARD after PACKAGE_PIN (else DRC NSTD-1 at bitgen).
- 2026-11-27: on the Linux machine (Vivado 2024.1, under tools/vivado_limited.sh) open_bd_design,
  BD edits, and a full bitstream build ran with no IPCACHE / "couldn't read file" crash.
- Synth/impl Critical Warning Common 17-55 from `oscope_main.xdc` lines 47-72 (IOSTANDARD on
  empty banks 0/34/35 and `gain_ctl` pins). Pre-existing, unrelated to the BD.

## Status
First 2024.1 builds pass bitstream. See [MicroBlaze system](microblaze_system.md) for
utilization and timing.
