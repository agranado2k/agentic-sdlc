---
id: T-240
type: ticket
title: Fold the duplicated helpers the T-119 review left in the trace port
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-30
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-30T20:31Z}
  - {stage: ready, at: 2026-12-31T20:57Z}
  - {stage: build, at: 2027-01-01T05:09Z}
  - {stage: review, at: 2027-01-01T05:25Z}
approved_by: "agranado"
approved_at: 2026-12-31T20:57Z
links:
  pr: "#1181"
---

# T-240 · Fold the duplicated helpers the T-119 review left in the trace port

## Behaviour

The T-119 review (PR 1156) rejected its remaining simplification and duplication MEDIUMs as separate refactors (shared invariant 10). This ticket is that refactor, behaviour unchanged.

- The trace port shares the helpers its readers duplicate, without changing any output.

## Acceptance

- Every trace suite and the program unit tests pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
