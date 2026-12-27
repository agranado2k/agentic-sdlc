---
id: T-233
type: ticket
title: The root manual is budgeted in bytes as well as lines
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-27
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-27T15:11Z}
---

# T-233 · The root manual is budgeted in bytes as well as lines

## Behaviour

The root manual is budgeted at 350 lines, but its bytes grew 21 percent while its lines barely moved, because single quick-reference rows run to 2,000 or more characters. The budget no longer bounds what every request re-reads. Found by housekeeping on 2026-12-27.

- The budget is held today by `tests/self-host.test.sh`, which reads it from ADR-0004, not by the docs gate; changing it owes a record amending ADR-0004 (hard rule 5).
- The manual's budget also caps its size in bytes, or a quick-reference row's length, and a check enforces it.

## Acceptance

- A test over the cap fails, and the manual at the commit passes it.

Tier: planner
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
