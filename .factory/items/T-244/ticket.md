---
id: T-244
type: ticket
title: The kit's own commits carry a Verified-by stamp
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-31
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-31T23:28Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
---

# T-244 · The kit's own commits carry a Verified-by stamp

## Behaviour

The commit gate (T-134) observes today. Before the operator sets it to `enforce`, the kit's own commits must pass it. Found by T-134's review (PR 1168).

- The low-risk lane's automatic revert commit carries a `Verified-by:` trailer.
- Each skill whose steps make a commit names the trailer and how its word is chosen.

## Acceptance

- The landing script's suite holds the revert commit's message to a trailer the vocabulary checker accepts.
- The skill suites hold every commit step to naming the trailer.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
