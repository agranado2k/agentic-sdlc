---
id: T-227
type: ticket
title: The migrate suite uses the shared platform and checksum helpers
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-26
updated: 2026-12-27
deps: [T-201]
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
---

# T-227 · The migrate suite uses the shared platform and checksum helpers

## Behaviour

The migrate suite keeps its own copies of the platform and checksum helpers that T-201 moves into the shared test harness for the update, install and install-edges suites only. Found by the review of T-201.

- The migrate suite uses the shared helpers and defines neither.
- The migrate suite holds T-111's approved acceptance tests, so this change trips the acceptance guard. The operator must re-approve those tests before it can land.

## Acceptance

- The fixture-builders guard, or a harness-helpers case, fails on any suite that defines either helper itself.
- The migrate suite passes with only its helper definitions removed.
- The operator records the re-approval of T-111's tests at the change's commit, and the acceptance guard passes on the PR.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: low
Risk-confidence: medium
