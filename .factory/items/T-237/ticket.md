---
id: T-237
type: ticket
title: The root manual cites the right decision record for moving the tier practice out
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

# T-237 · The root manual cites the right decision record for moving the tier practice out

## Behaviour

The root manual's article-layer section says the tier practice moved out of the manual under ADR-0015, but the record that moved it is ADR-0014. Found by housekeeping on 2026-12-27.

- The manual cites the record that made the move.

## Acceptance

- the oracle: `sh scripts/check.sh`
- The sentence names ADR-0014, and the docs gate passes.

Tier: mechanical
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
