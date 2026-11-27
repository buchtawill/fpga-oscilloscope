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

1. **Orient.** Read `RULES.md`, `index.md`, and the last entries of `log.md`
   (`grep "^## \[" agents/log.md | tail -10`).
2. **Work.** Do the task. Prefer the wiki for context, but the raw sources win:
   if a wiki page disagrees with the code, schematic, or constraints, trust the
   source and fix the page.
3. **File knowledge back.** Anything learned that a future agent would otherwise
   have to rediscover (a pin mapping, a timing number, why a design choice was
   made, a bug and its fix) goes into the relevant page, or a new page.
4. **Update `index.md`** if you created, renamed, or removed a page.
5. **Append to `log.md` only when it helps a future agent**: source/RTL/build changes,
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

## Page conventions

- One topic per page, lowercase `snake_case.md`, inside the area directory
  (`pcb/`, `rtl/`, ... create new area dirs when a topic doesn't fit).
- Start every page with frontmatter:
  ```yaml
  ---
  title: Analog Front End
  area: pcb
  updated: 2026-11-25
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
## [YYYY-MM-DD] <ingest|query|lint|edit|build|setup> | <short title>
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
- Block design changes: edit in Vivado, then `make bdtcl` to update `src/bd/system.tcl`.
- The board is rev A (Eagle). Errata live in `pcb/errata.md`; check it before
  proposing hardware changes.
- Primary build machine may be Windows / Vivado 2024.1 (`fpga\build.bat`);
  projects were authored in 2023.1.
