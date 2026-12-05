---
id: T-180
type: ticket
title: A central retro marks cross-project findings first, splits measures by kit version, and holds ids only
parent: PRD-25
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-179]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-180 · A central retro marks cross-project findings first, splits measures by kit version, and holds ids only

Part of PRD-25 (Cross-project retro over the central trace): Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## Behaviour

- A finding seen in two or more projects is marked cross-project and listed before the others; the glossary gains the term **cross-project finding**.
- Each measure that differs between the kit versions in the window is reported once per version, so a regression between releases shows; a measure that does not differ is reported once.
- Each finding the central retro routes to `/to-tickets` names the project ids that showed it.
- The report and CSV hold the ids the central store holds and never a value an id map holds: the central retro never runs `trace reveal` and never reads an id map. An owner who wants the value behind an id runs `trace reveal` themselves, on the machine that holds that project's map (PRD-22).

## Acceptance

- Over the fixture central store of two projects and two kit versions: a finding planted in both projects is marked cross-project and is the first finding listed; a planted single-project finding is listed after it, unmarked; a spend measure that differs between the two versions is reported per version; each routed finding names its project ids.
- With a fixture list of private values and the fixture projects' id maps on the machine, no value from the list appears in the report or the CSV; `trace reveal` on an id from the report gives the value where the map is held and `unknown`, exit 1, where it is not.

Blocked by: T-179
Covers: R5, R6, R7, R8
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R8 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: medium
