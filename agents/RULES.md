# Agent Rules

Every agent working in this repository follows these rules. Read this file first,
then `index.md`, then the pages relevant to your task.

## What this directory is

`agents/` is an LLM-maintained wiki for the FPGA oscilloscope (Artix-7 XC7A50T-FTG256
+ AD9215 ADC). It follows the "LLM Wiki" pattern:

| Layer | Location | Who writes it |
|---|---|---|
| Raw sources | `board/`, `fpga/`, `software/`, `docs/`, datasheets, the writeup | Human. Agents read, never rewrite to match the wiki. |
| Wiki | `agents/**/*.md` | Agents. Kept current, cross-linked, consistent. |
| Schema | `agents/RULES.md` (this file) | Human + agent, co-evolved. Change only when asked. |

External references: [writeup PDF](https://buchtawill.github.io/documents/fpga_writeup.pdf),
[project page](https://buchtawill.github.io/fpga_scope.html).

## Workflow for every session

1. **Orient.** Read `RULES.md`, `index.md`, **`status.md`** (current state, open issues, next
   steps), and the last entries of `log.md` (`grep "^## \[" agents/log.md | tail -10`).
   Check timestamps (see *Dating knowledge*): treat old claims about things that change as
   possibly stale and re-check them against the sources before relying on them.
2. **Work.** Do the task. Prefer the wiki for context, but the raw sources win:
   if a wiki page disagrees with the code, schematic, or constraints, trust the
   source and fix the page.
3. **File knowledge back.** Anything learned that a future agent would otherwise
   have to rediscover (a pin mapping, a timing number, why a design choice was
   made, a bug and its fix) goes into the relevant page, or a new page.
4. **Update `index.md`** if you created, renamed, or removed a page.
5. **Keep `status.md` current, in the same session.** Update it whenever something is
   verified (on hardware, in sim, in a build), breaks, gets fixed, is decided, or the next
   steps change. Move items between its sections (*Verified on hardware*, *Built / simulated,
   not on hardware*, *Open issues*, *Next steps*, *Pending decisions*) rather than appending
   duplicates; delete items that are done or no longer true. `status.md` must never contradict
   another page: if they disagree, fix whichever is wrong.
6. **Append to `log.md` only when it helps a future agent**: source/RTL/build changes,
   design decisions, builds or sims with results. Skip questions, and skip wiki-only
   edits (the page itself is the record). Keep entries to about 4 lines, and say *why*
   the work was done, not just what. Never edit or delete earlier entries.

## Operations

- **Ingest:** a new source (datasheet, measurement, schematic rev, new RTL).
  Read it, update every affected page (often several), note contradictions, log it.
- **Query:** answer from the wiki + sources, cite page and file paths. If the answer
  is reusable (comparison, analysis, calculation), file it as a page.
- **Lint:** when asked, check for contradictions, stale claims, orphan pages, missing
  links, and `> [!unverified]` claims that can now be confirmed. Report and fix.

## Dating knowledge

Every piece of knowledge carries the date **and time** it was last written or verified, so a
future agent can judge what may be stale. Format: `YYYY-MM-DD HH:MM UTC`
(`date -u '+%Y-%m-%d %H:%M UTC'`).

- **Page level:** frontmatter `updated:` is set to the current time on every edit to the page.
- **Claim level:** anything that can change carries its own stamp, even when the page is newer:
  build/sim/hardware results, utilization and timing numbers, measurements, status ("not done
  yet", "broken", "works"), tool versions and tool behaviour, open questions. Inline:
  `(as of 2026-11-27 22:38 UTC)`; in tables, a `Date` / `As of` column. Facts copied from a raw
  source (a pin from the schematic, a value from a datasheet) cite the source and get
  `(checked YYYY-MM-DD HH:MM UTC)`.
- **Re-verifying** a claim updates its stamp; a stamp only changes when the claim was actually
  re-checked, never just because the page was edited.
- **Staleness check:** a claim older than the last change to the source it describes
  (`git log -1 --format=%cI -- <path>`, or the file mtime for untracked files) may be stale:
  re-check it, then fix or re-stamp it.
- Date-only stamps (`YYYY-MM-DD`) were written before this rule (2026-11-29): time unknown.
  Upgrade them to full stamps when you re-verify the claim.

## Page conventions

- One topic per page, lowercase `snake_case.md`, inside the area directory
  (`pcb/`, `rtl/`, ... create new area dirs when a topic doesn't fit).
- Start every page with frontmatter:
  ```yaml
  ---
  title: Analog Front End
  area: pcb
  updated: 2026-11-29 17:34 UTC
  sources: [board/eagle/reva_artix.sch, board/analog-sim/Simulation/front_end.asc]
  ---
  ```
- Link other pages with relative markdown links: `[DDR3 layout](../pcb/ddr3_layout.md)`.
  Every page links to at least one other page and is listed in `index.md`.
- Cite sources by repo path (with line numbers where useful) or URL.
- Mark claims inferred but not checked against a source with
  `> [!unverified]`. Mark conflicts with `> [!conflict]` and list both sides.
- Keep **Known issues / errata** and **Open questions** sections where relevant.
- Facts, numbers, and reasons beat prose. Short pages are fine.

## log.md format

Append-only. One entry per interaction that did work (see workflow step 5), newest
at the bottom:

```markdown
## [YYYY-MM-DD HH:MM UTC] <ingest|query|lint|edit|build|setup> | <short title>
- Request: one line on what was asked
- Why: the motivation / problem being solved
- Did: what changed (files touched, pages updated)
- Findings: anything notable (optional)
```

## Repository rules

- Do not commit or push unless asked. Never commit secrets, receipts, or invoices.
- Active FPGA design is `fpga/oscope_main`; reusable RTL goes in
  `fpga/shared_ip/<ip>/{rtl,verif,Makefile}`, project-only files in the project dir.
  `fpga/archive/` is reference only. Never commit generated `*_proj/` directories.
- Block design changes: edit in `oscope_main_proj/` (Vivado GUI or Tcl), build through
  bitstream, then `make bdtcl` to update `fpga/oscope_main/src/bd/system_bd.tcl` (see
  `rtl/build_flow.md`). `make proj` / `clean` delete the project: export first.
- The board is rev A (Eagle). Errata live in `pcb/errata.md`; check it before
  proposing hardware changes.
- Primary build machine (as of 2026-11-29 17:34 UTC): **Linux**, Vivado + Vitis 2024.1 under
  `/tools/Xilinx`. Tool paths live only in `tools/xilinx_env.sh`; every Makefile Vivado run goes
  through `tools/vivado_limited.sh` (memory cap). The board's JTAG/UART (FT2232H) is attached to
  this machine. Windows / `build.bat` (Vivado 2024.1 at `C:\Xilinx`) still works for
  `fpga/oscope_main`. The archived projects were authored in 2023.1.
- Active software: `software/oscope_main` (scripted Vitis, `make` / `make run APP=<app>`, see
  `sw/vitis_flow.md`); `software/oscope_*` are legacy apps for the archived designs.
