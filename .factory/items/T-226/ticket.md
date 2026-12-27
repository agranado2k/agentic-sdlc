---
id: T-226
type: ticket
title: The landing script 3L comment says a red made only of unrun jobs exits 0
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-26
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
---

# T-226 · The landing script 3L comment says a red made only of unrun jobs exits 0

## Behaviour

The comment above the landing script's lane-notice step can be read as saying the exit stays 1 even when the only red jobs are ones that never ran, which contradicts the script's header and its code. Found by the review of T-219.

- The comment says, as the header does, that a red made only of jobs cancelled before a runner took them is neutral.

## Acceptance

- The land suite's section that holds R100 and the 3L comment to their phrases also holds the corrected sentence.
- The land suite holds T-109's approved acceptance tests, so the operator records the re-approval of T-109's tests at the change's commit, and the acceptance guard passes on the PR.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: low
Risk-confidence: medium
