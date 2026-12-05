---
id: T-179
type: ticket
title: /retro --central answers the eight questions over every project's window, with project and kit columns
parent: PRD-25
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-178, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-179 · /retro --central answers the eight questions over every project's window, with project and kit columns

Part of PRD-25 (Cross-project retro over the central trace): Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## Behaviour

- `/retro --central` fetches its window, the usual default or `--since`, through the owner's read of the central store: every project, or the one `--project` names. It writes the fetched events into a copy under the retro folder, kept local and gitignored as the reports are, and runs the same readers over that copy that a local retro runs over the local trace.
- It answers the same eight questions, the flow section and the later sections, over the same event shapes; nothing in the central mode reads or writes the local trace, and nothing it does writes to the central store.
- The report and its CSV gain a `project` column and a `kit` version column, from PRD-22's fields.
- A refused token or an unreachable service: `/retro` prints which, in one line, and stops with no report, no CSV and no fall-back to the local trace.
- The report's first line says the window is central and names the projects and kit versions it read.

## Acceptance

- Over a fixture central store of two projects and two kit versions on PRD-23's local server: the report answers all eight questions, its CSV carries `project` and `kit` columns with both projects' and both versions' values, and `--project` gives the same over one project only.
- A developer's token and a stopped server each print their line, write nothing under the retro folder, and leave the local trace unread (a fixture local trace with a sentinel event shows nowhere in the output).
- The retro skill's existing suite still passes for a local retro.

Blocked by: T-178, T-119
Covers: R1, R3, R4, R9
Test-tier: R1 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R9 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high security
Risk-confidence: medium
