# Log

Append-only record of agent interactions. Never edit or remove past entries.
Format: see [RULES.md](RULES.md#logmd-format). Last entries:
`grep "^## \[" agents/log.md | tail -10`

## [2026-11-25] setup | Repository created from FPGA_PCB
- Request: turn ~/Desktop/FPGA_PCB (5.2 GB) into a git repo with a clean layout
- Did: created board/, fpga/, software/, tools/, docs/; kept sources only (72 MB);
  converted lessons-learned docx to docs/lessons_learned.md
- Findings: 7 differing copies of main.xdc existed; microblaze_ddr targets Nexys A7
  (xc7a100t) and was dropped; snapshot zips (~2.3 GB) left in the original folder

## [2026-11-25] build | Scripted Vivado project recreation
- Request: extract Vivado sources so projects can be rebuilt; mirror motion_capture/vivado
- Did: fpga/<proj>/{create_proj.tcl, export_bitstream.tcl, project.tcl, Makefile, src/};
  BD stored as native .bd + xci + MIG prj; added fpga/build.bat for Windows Vivado 2024.1
- Findings: not yet run in Vivado; IP upgrade 2023.1 → 2024.1 expected

## [2026-11-25] setup | Agent wiki created
- Request: add agents/ wiki modeled on LLM Wiki, with RULES.md, area dirs, log.md
- Did: wrote RULES.md, index.md, log.md, overview.md, pcb/* and rtl/* seed pages;
  added root CLAUDE.md and AGENTS.md pointing to agents/RULES.md
- Findings: seed pages are drafted from file inspection; many claims marked
  [!unverified] pending a pass over the writeup and schematic
