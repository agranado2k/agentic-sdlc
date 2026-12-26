---
id: T-231
type: ticket
title: The test-hygiene lens slice selects the program unit tests
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-26
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
---

# T-231 · The test-hygiene lens slice selects the program unit tests

## Behaviour

The lens slicer gave the test-hygiene lens an empty slice on a diff that changed the program's unit tests, because its policy selects only the sh suites. Found while reviewing T-198.

- The test-hygiene lens slice selects the program's unit test sources as well as the sh suites.

## Acceptance

- The lens-slice suite holds a diff touching only the program's unit tests to a non-empty test-hygiene slice.
- The slicer's policy is a shared-layer file listed in VERSION, so the change lands with an `.unreleased/` fragment naming it on a `Moves:` line.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
