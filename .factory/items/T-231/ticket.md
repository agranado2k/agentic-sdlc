---
id: T-231
type: ticket
title: The test-hygiene lens slice selects the program unit tests
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-26
updated: 2026-12-30
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
  - {stage: build, at: 2026-12-27T15:48Z}
  - {stage: review, at: 2026-12-27T15:51Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
links:
  pr: "#1148"
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
review:
  outcome: approved
  commit: "0f5e259dba48284c640bcc2e7759bd80c6efb91e"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-231 · The test-hygiene lens slice selects the program unit tests

## Behaviour

The lens slicer gave the test-hygiene lens an empty slice on a diff that changed the program's unit tests, because its policy selects only the sh suites. Found while reviewing T-198.

- The test-hygiene lens slice selects the program's unit test sources as well as the sh suites.

## Acceptance

- The lens-slice suite holds a diff touching only the program's unit tests to a non-empty test-hygiene slice.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
