---
id: T-197
type: ticket
title: The landing script retries a merge state of UNKNOWN for a bounded time
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-14
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
---

# T-197 · The landing script retries a merge state of UNKNOWN for a bounded time

## Behaviour

The landing script refuses a PR at once when its merge state is anything but clean. Right after a merge, the forge recomputes the mergeability of the PRs left open, and for that short time it reports their merge state as UNKNOWN. #1078 was refused this way, right after the previous merge, though nothing was wrong with it.

- WHEN the landing script reads a merge state of UNKNOWN, it reads the PR again for a short, bounded time, and goes on with the state it then reads.
- WHEN the bound runs out with the state still UNKNOWN, it refuses as today, naming the state and how long it waited.
- Any other state that is not clean is refused at once, as today.

## Acceptance

- The landing script's suite drives each case red, then green: UNKNOWN then CLEAN lands; UNKNOWN for the whole bound is refused naming the wait; any other unclean state is refused with no retry.
- The landing script's existing cases pass unchanged.

Tier: implementer
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
