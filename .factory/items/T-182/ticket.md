---
id: T-182
type: ticket
title: The kit switches its own local trace off, and its /retro reads the central store by default
parent: PRD-25
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-181, T-177]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-182 · The kit switches its own local trace off, and its /retro reads the central store by default

Part of PRD-25 (Cross-project retro over the central trace): Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## Behaviour

- The kit's own trace policy sets the local store switch to `off`, the last trace PRD's move: PRD-24 kept the kit on `keep` until the kit's `/retro` could read the central store.
- With the switch `off` and the owners' token on the kit's machine, the kit's `/retro` reads the central store by default, with no `--central`.
- The kit's risk rule, landing script, ruling recorder and lane keep working, through PRD-24's narrow questions.
- The kit's events already in the local store are left in place, untouched: the switch stops new events being kept, and deletes nothing.

## Acceptance

- The kit's self-host suite asserts the kit's switch reads `off`, and that the kit's `/retro` with an owner's fixture token reads the central fixture store with no flag.
- The landing script's, the risk rule's, the ruling recorder's and the lane's suites pass with the kit's switch `off`.
- A fixture local store's events are present, byte for byte, after the switch.

Blocked by: T-181, T-177
Covers: R10
Test-tier: R10 suite
Tier: implementer
Confidence: high
Label: none
Risk: high irreversible
Risk-confidence: medium
