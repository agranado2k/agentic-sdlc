---
id: T-231
type: ticket
title: The test-hygiene lens slice selects the program unit tests
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-26
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
  - {stage: build, at: 2026-12-27T15:48Z}
  - {stage: review, at: 2026-12-27T15:51Z}
links:
  pr: "#1148"
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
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
