---
title: QSPI boot plan (bitstream + app from flash, no JTAG)
area: sw
updated: 2026-12-05 23:10 UTC
sources: [board/eagle/reva_artix.sch, fpga/oscope_main/src/bd/system_bd.tcl, software/oscope_main/scripts/run_app.tcl]
---
# QSPI boot: plan (not built, as of 2026-12-05 22:20 UTC)

Goal: power-on boots the bitstream and `oscope_main_app` from flash; JTAG only for (re)programming.

## Hardware (from `board/eagle/reva_artix.sch`, checked 2026-12-05 22:20 UTC)
| Item | Value |
|---|---|
| Config flash **U4** | **S25FL128L (Spansion/Infineon), 128 Mbit = 16 MB: confirmed by the user on the fitted part (2026-12-05 22:20 UTC).** The schematic symbol says AT25SF128A (Adesto) with value S25FL128L: the fitted part is the S25FL128L. Vivado cfgmem part: `s25fl128l-spi-x1_x2_x4`. |
| U4 wiring | dedicated config pins, bank 14: CCLK (`FLASHSCK`), FCS_B (`!FLASHCS`), D00-D03 (`IO0..IO3`, x4) via series R124-R128 |
| Mode pins | M0 pull-up (R113), M1 pull-down (R115), **M2 on jumper JP1**: M[2:0] = 001 = Master SPI when JP1 sets M2 = 0 |
| U2 | second 16 MB SPI flash on general I/O (`EXT_*`, header JP10, x1): not used by this plan |

## Boot flow
```
power-on -> FPGA configures from U4 @ 0x0 (Master SPI x4)
         -> MicroBlaze V runs the bootloader baked into the 64 KB LMB BRAM init (updatemem)
         -> bootloader reads the app image from U4 @ 0x0040_0000 (axi_quad_spi via STARTUPE2)
         -> copies it to DDR @ 0x8000_0000, checks CRC32, jumps to the entry
```

## Pieces
1. **BD** (user, GUI): `axi_quad_spi` quad mode, **Enable STARTUP primitive** (CCLK/FCS_B/D0-3 after config),
   on `axi_periph`. XDC: `BITSTREAM.CONFIG.SPI_BUSWIDTH 4`, `CONFIGRATE` ~33, `CONFIG_VOLTAGE 3.3`,
   `CFGBVS VCCO`, `BITSTREAM.GENERAL.COMPRESS TRUE`.
2. **Bootloader app** (~2-4 KB, LMB only): UART + SPI init, read 32 B header (magic, load addr, size, entry,
   CRC32), image -> DDR, jump. Safe: the app's LMB use is NOLOAD (`.lmb_bss`, stack), so the copy never
   overwrites the running bootloader. Baked into the bitstream's LMB init with `updatemem`.
3. **Image packer**: `objcopy -O binary` of the app ELF + header; patch `g_run_mode` at pack time (no JTAG
   mode write when booting from flash). `write_cfgmem -format mcs -interface SPIx4 -size 16`: bitstream @ 0x0
   (~2.2 MB uncompressed), app @ 0x0040_0000.
4. **Make**: `make flash APP=oscope_main_app [MODE=real]` (MCS + program U4 once over JTAG);
   `make flash-app` (app sector only, faster).
5. Later: MultiBoot golden fallback image in a separate flash region.

## Generic bootloader + self-describing app image (decided 2026-12-05 23:10 UTC)
Bitstream + bootloader are programmed once; any app is (re)flashed into a slot on its own. The bootloader
knows no app layout: the pack script turns the ELF's PT_LOAD program headers into a segment table.
```
header:  magic, version, entry, n_segments, CRC32, name/version string, run_mode word
segment: dest_addr, file_size, mem_size, flags, data_offset, CRC32
```
Bootloader: copy file_size bytes to dest_addr, zero to mem_size, check CRCs, `fence.i`, jump to entry.
It reserves its own LMB region (e.g. top 4 KB) and refuses segments overlapping it or outside DDR/LMB
(today's apps only use the LMB as NOLOAD .lmb_bss + stack, so nothing loads there).
Flash map: bitstream @ 0x0, app slots from 0x0040_0000 (slot size TBD, e.g. 1 MB each).
`make flash-app APP=<app> [SLOT=n] [MODE=...]` rewrites one slot.

## Boot-time app selection: BTN1/BTN0 (TODO, as of 2026-12-05 23:10 UTC)
Board buttons **btn0 / btn1 on FPGA pins D5 / D6** (per the user, 2026-12-05; check which is which in the
XDC/schematic when implementing). Held during boot, the 2-bit value {btn1, btn0} selects one of four slots:
| Buttons | Slot | App |
|---|---|---|
| 00 (none held) | 0 | **`oscope_main_app`, MODE=real, with the AWG (DAC sweep)**: the default |
| 01 | 1 | TBD |
| 10 | 2 | TBD |
| 11 | 3 | TBD |
- **First implementation: single app only** (slot 0, `oscope_main_app` real + AWG), buttons not read.
- TODO: read the buttons in the bootloader (needs the two pins as GPIO inputs in the BD/XDC; check
  pull-ups/pull-downs and debounce), empty-slot fallback to slot 0, print the chosen slot on the UART.

Effort estimate: ~2-3 days (BD + bitstream properties 0.5, bootloader 1, packer/make 0.5, HW bring-up 0.5-1).

## Open questions
- Vitis 2024.1 SREC SPI bootloader template for MicroBlaze V: usable, or write our own (simple)?
- Run mode for flash boot: baked at pack time vs. a jumper/UART key at boot.
