---
id: T-178
type: ticket
title: An owner reads a date range from the central store, across every project or for one
parent: PRD-25
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-168]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-178 · An owner reads a date range from the central store, across every project or for one

Part of PRD-25 (Cross-project retro over the central trace): Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## Behaviour

- First, the area's living spec, `central-retro`, is created with the PRD's requirement numbers R1 to R11 kept.
- The service's owner read gains a date range and an all-projects form beside PRD-23's one-project, one-day read; both are written into the client-to-server contract.
- A developer's token is refused on both forms, its own project included, and the service returns nothing.
- The client gains the owner's side of the read: given an owner's token, a range and either every project or one project id, it fetches the window's events and writes them where it is told, in the trace's own event form, each carrying its project id and kit version as PRD-22's fields hold them.
- Where an owner's token is held on the owner's machine, and how the client tells it from an installation's send-only token, is decided here and recorded in the living spec; PRD-23's enroll still refuses a token for another project than the trace policy's.
- A refused read and an unreachable service are told apart: each prints its own one line and exits non-zero, writing nothing.

## Acceptance

- Against PRD-23's local server holding a fixture store of two projects over several days: an owner's token reads a range across both projects, and the same range for one project; the events match the fixture's, in order.
- A developer's token on either form is refused and nothing is written; an unreachable service gives its own line and exit, nothing written.

Blocked by: T-168
Covers: R2
Test-tier: R2 suite
Tier: planner
Confidence: medium
Label: none
Risk: high security
Risk-confidence: high
