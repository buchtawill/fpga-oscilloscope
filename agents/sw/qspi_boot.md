---
title: QSPI boot (bitstream + bootloader + app slots in flash, no JTAG)
area: sw
updated: 2026-12-06 00:30 UTC
sources: [software/oscope_main/apps/qspi_boot/qspi_boot_memory_map.drawio, software/oscope_main/Makefile, fpga/oscope_main/src/constraints/oscope_main.xdc, board/eagle/reva_artix.sch, board/pinout/xc7a50tftg256pkg.txt, fpga/oscope_main/src/bd/system_bd.tcl, software/oscope_main/workspace/oscope_main_platform/hw/sdt/oscope_main_proj.mmi]
---
# QSPI boot: architecture + implementation (branch `bootloader`; **working on hardware**, user-validated 2026-12-06)

Status (as of 2026-12-06 00:30 UTC, user): `make flash` boots `oscope_main_app` (slot 0) at power-on; BTN0 held at boot boots `color_bars` (slot 1). JP1 must select **Master SPI**. `make flash-app` not exercised yet. Memory-map diagram: `software/oscope_main/apps/qspi_boot/qspi_boot_memory_map.drawio` (flash layout + CPU map: LMB bootloader, DDR app).

Goal: power-on configures the FPGA from flash, the bootloader in the LMB BRAM init loads an app from a
flash slot into DDR and jumps to it. JTAG only for (re)programming. `make run` (JTAG) is unchanged.

**Default: slot 0 = `oscope_main_app` (MODE=real, with the AWG sweep). BTN0 held at boot: slot 1 = `color_bars`.**

## Hardware facts (checked 2026-12-06 00:10 UTC)
| Item | Value |
|---|---|
| Config flash U4 | **S25FL128L**, 16 MB (user confirmed the fitted part 2026-12-05). Vivado cfgmem part `s25fl128l-spi-x1_x2_x4`. JEDEC ID 01 60 18 |
| Flash pins (bank 14) | CCLK E8 (dedicated: user access only through STARTUPE2.USRCCLKO), D00 **J13**, D01 **J14**, D02 **K15**, D03 **K16**, FCS_B **L12** |
| Mode pins | M[2:0] = 001 (Master SPI) when JP1 puts M2 = 0 |
| BTN0 | **D5** (IO_L6N_T0_VREF_35), BTN1 **D6** (IO_L6P_T0_35). Both **active high**: switch to +3V3, 4k7 pull-down (R323 / R322). Bank 35 is LVCMOS33 |
| CPU reset vector | C_BASE_VECTORS = 0x0 (LMB): the CPU starts the LMB BRAM init content after configuration |
| LMB | 64 KB @ 0x0 (I + D), BRAM init patchable by `updatemem` with the XSA's `.mmi` (InstPath `design_1_i/microblaze_0`) |
| DDR ready | MIG `init_calib_complete` is wired to `axi_gpio_btn` channel 2 (bit 0; BD built 2026-12-06, `system_bd.tcl`), so the bootloader polls it before touching DDR (AXI accesses would stall until calibration) |
| Caches | I 4 KB, D 8 KB write-through: before the jump only an I-cache invalidate + `fence.i` is needed |

## Architecture
```
power-on -> FPGA configures from U4 @ 0x0 (SPI x4, compressed bitstream)
         -> MicroBlaze V @ 0x0: qspi_boot (LMB only, baked in with updatemem)
              buttons {BTN1,BTN0} -> slot; wait DDR calib; read JEDEC ID
              read slot header -> validate -> copy segments to DDR (CRC32) -> fence.i -> jump(entry)
              bad / empty slot -> fall back to slot 0; slot 0 bad -> halt with error on UART + 7-seg
```
| Flash range | Content |
|---|---|
| 0x000000 - 0x3FFFFF | bitstream incl. bootloader in the LMB init (`BITSTREAM.GENERAL.COMPRESS TRUE`: 1.62 MiB; uncompressed would be ~2.19 MB) |
| 0x400000 - 0x4FFFFF | slot 0: `oscope_main_app` MODE=real (56.6 KB) |
| 0x500000 - 0x5FFFFF | slot 1: `color_bars` (18.4 KB) |
| 0x600000, 0x700000 | slots 2, 3: free ({BTN1,BTN0} = 10, 11) |
Slot n = 0x400000 + n * 0x100000. Button value {BTN1,BTN0} = slot number (00 -> 0, 01 -> 1, ...).
Flash use (as of 2026-12-06 00:30 UTC, `workspace/boot/`): bitstream 1.62 MiB + slot 0 56.6 KB + slot 1 18.4 KB = 1.69 MiB of 16 MB.

### App image format v1 (`boot_image.h`, little-endian, shared by the packer, the bootloader and the host test)
```
header (64 B): 0 magic 0x4942534F ("OSBI")  4 version 1  8 header_size 64  12 n_segments
               16 entry  20 total_size (header + table + data)  24 data_crc32 (bytes 64 .. total_size)
               28 hdr_crc32 (header with this field = 0)  32 name[32] (e.g. "oscope_main_app real", NUL)
segment (16 B, n_segments of them right after the header):
               0 dest  4 file_size  8 mem_size  12 data_offset (from image start)
```
Packer (`scripts/pack_app.py ELF --name ... [--set SYMBOL=VALUE] -o slot.bin`): one segment per
PT_LOAD with p_filesz > 0 (the LMB NOLOAD segment of oscope_main_app has filesz 0 and is dropped);
`--set g_run_mode=0x4D4F4401` patches .data (MODE=real) since no JTAG writes it at flash boot.
Bootloader rules: dest + mem_size inside DDR 0x8000_0000 - 0x8FFF_FFFF (no LMB segments: they would
overwrite the running bootloader), entry inside a segment, CRCs good, total_size <= 1 MB. It copies
file_size bytes and zero-fills to mem_size (crt0 clears .bss again; harmless).

### Bootloader `qspi_boot` (software/oscope_main/apps/qspi_boot)
- Everything in LMB (text, data, bss, 2 KB stack; vitis_common option `all_in_lmb`), target <= 16 KB.
- Register-level drivers (no XSpi / XGpio): axi_quad_spi standard registers (SRR 0x40, SPICR 0x60,
  SPISR 0x64, DTR 0x68, DRR 0x6C, SSR 0x70), axi_gpio (DATA 0x0, DATA2 0x8). Base addresses: 0x44A3_0000 / 0x4001_0000
  (from xparameters.h when present; the fallback values match `system_bd.tcl`, checked 2026-12-06 00:30 UTC).
- Flash reads: command 0x03 (single read, 24-bit address) in chunks of FIFO depth - 4. Quad read
  0x6B is a later optimisation (60 KB at x1 / ~22 MHz SCK is well under 100 ms).
- First access after config: one dummy transfer (STARTUPE2 ignores the first USRCCLKO edges).
- Buttons: sampled 8 times over ~8 ms, a bit counts as held only if set in every sample.
- UART log (uartlite, 115200): banner, buttons, slot, JEDEC ID, image name, segments, ms, jump.
- 7-seg (0x0001_0000): "b" + slot while loading, error code on halt.

## BD changes (done 2026-12-06 00:40 UTC via batch Tcl, exported to `system_bd.tcl`; checked 2026-12-06 00:30 UTC)
1. **axi_quad_spi** (name `axi_qspi_flash`): Mode Quad, Slave Device Spansion, FIFO depth 256,
   1 slave, **Enable STARTUP Primitive**, XIP off, Performance off (AXI4-Lite only), SCK ratio 4
   (internal STARTUPE2, ext_spi_clk = s_axi_aclk = ui_clk 87.5 MHz -> SCK ~21.9 MHz). On `axi_periph` (new M08), address
   **0x44A3_0000** / 64 KB. Make `SPI_0` external, named **`qspi_flash`** (ports `qspi_flash_io0_io` ..
   `qspi_flash_io3_io`, `qspi_flash_ss_io`). Interrupt unconnected.
2. **axi_gpio** (name `axi_gpio_btn`): channel 1 all inputs, width 2, external named **`btn`**
   (port `btn_tri_i[1:0]`, bit 0 = BTN0); channel 2 enabled, all inputs, width 1, driven by
   `mig_7series_0/init_calib_complete`. Address **0x4001_0000** / 64 KB.
3. Validate, regenerate the wrapper, `make bitstream`, `make -C fpga/oscope_main bdtcl` (all done).

## Implementation steps
| # | Step | Who | State |
|---|---|---|---|
| 1 | Architecture + plan (this page) | Claude | done |
| 2 | XDC: config properties + pins for `qspi_flash_*` / `btn_tri_i` (`qspi_flash_ss_io[0]` is a 1-bit vector port) | Claude | done 2026-12-05 23:58 UTC; built into the bitstream and HW-validated 2026-12-06 (XDC also sets `SPI_BUSWIDTH 4`, `CONFIGRATE 33`, `COMPRESS TRUE`, `CONFIG_VOLTAGE 3.3`, `CFGBVS VCCO`) |
| 3 | `boot_image.h/.c` + `scripts/pack_app.py` + host test | Claude | done 2026-12-05 23:58 UTC: `make -C software/oscope_main/apps/qspi_boot/test` 66/66 checks (real ELFs, ASan/UBSan) |
| 4 | `qspi_boot` app + `all_in_lmb` build option | Claude | done 2026-12-05 23:58 UTC: builds with the current XSA, **16,698 B total** (text 12,354 + data 1,304 + bss 3,040 incl. 2 KB stack; 13.7 KB of file/BRAM init), no DDR sections. validated on HW 2026-12-06 |
| 5 | Make: `boot-image`, `flash`, `flash-app`; `scripts/flash.tcl` | Claude | done 2026-12-05 23:58 UTC: `boot-image` verified offline up to the MCS (see below); `make flash` validated on HW 2026-12-06 (`flash-app` not yet exercised) |
| 6 | BD changes above + `make hw` | Claude (batch Tcl) + user | done: BD in the project + `make bitstream` + `bdtcl` (system_bd.tcl has axi_qspi_flash / axi_gpio_btn) |
| 7 | HW bring-up: `make flash`, JP1 to Master SPI, power cycle, UART log; then BTN0 -> color_bars | user | **done, HW-validated by the user 2026-12-06**: flash boot runs oscope_main_app (slot 0); BTN0 held at boot runs color_bars (slot 1) |

## Usage (software/oscope_main)
- `make boot-image`: `workspace/boot/{boot.bit, slot0.bin, slot1.bin, boot.mcs}` (boot.mcs 4.9 MB). boot.bit = platform bit + `qspi_boot.elf` in the
  LMB init (`updatemem -meminfo ...mmi -proc design_1_i/microblaze_0`); slot0 = `SLOT0_APP` (default `oscope_main_app`,
  `SLOT0_MODE=real|self_test`, patches `g_run_mode`), slot1 = `SLOT1_APP` (default `color_bars`); MCS = bit @0x0, slot0 @0x400000,
  slot1 @0x500000 (`write_cfgmem -interface SPIx4`, needs a bitstream built with `SPI_BUSWIDTH 4`; a bitstream without it fails with "SPI_BUSWIDTH is 1" (seen before the XDC was built in, 2026-12-05); `FLASH_IFACE=SPIx1 make boot-image` tests the flow with
  such a bitstream, the MCS then must NOT be flashed). Checked 2026-12-05 23:55 UTC: MCS slot contents match the .bin files.
- `make flash`: boot-image + `scripts/flash.tcl program` (create_hw_cfgmem `s25fl128l-spi-x1_x2_x4`, erase/program/verify, `boot_hw_device`). `HW_SERVER=<host>`.
- `make flash-app APP=<app> SLOT=<0..3> [MODE=real|self_test]`: packs and programs only 0x400000 + SLOT*0x100000.
- `scripts/pack_app.py ELF -o slot.bin [--name N] [--set SYM=VAL]`, `--dump slot.bin`.
- Host test: `make -C apps/qspi_boot/test`.
- updatemem + the mmi (`Endianness="Big"`): Big vs Little mmi give an identical bitstream (only 3 header bytes differ), so updatemem takes
  the ELF's own byte order (checked 2026-12-05 23:52 UTC). Byte order confirmed on hardware: the CPU starts the baked-in bootloader (2026-12-06, user).
- Bootloader details: slot data read in 252-byte chunks (0x03 + 3 address bytes in one 256-entry FIFO transfer); 7-seg `0xB00s` loading, `0xE s 0 e` on halt (e = `bi_err_t`);
  UART log with ms timing (CSR `time`, 87.5 MHz). Base addresses use `XPAR_AXI_QSPI_FLASH_BASEADDR` / `XPAR_AXI_GPIO_BTN_BASEADDR` when xparameters.h has them.
- Risks (as of 2026-12-06 00:30 UTC): slot data is read single-wire (0x03, fine for 60 KB); `make flash-app` (partial erase/program of one slot) is untested; the cache handling before the jump worked in the slot 0 / slot 1 runs (user), but is not otherwise stress-tested.

## Later
- Quad read (0x6B, QE bit) for speed; MultiBoot golden image; app slots 2/3; UART key to pick a slot.
