---
id: T-238
type: ticket
title: The trace forward edges T-119 review escalated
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
  - {stage: build, at: 2027-01-01T04:14Z}
  - {stage: review, at: 2027-01-01T04:24Z}
approved_by: "agranado"
approved_at: 2026-12-31T20:57Z
links:
  pr: "#1179"
---

# T-238 · The trace forward edges T-119 review escalated

## Behaviour

Escalated, not fixed, by the T-119 review (PR 1156):

- `trace begin --detached` with no program on PATH and an unconfigured trace prints no run id; it prints what the sh trace printed.
- The forward line misses a slashless `$0` and an unset `TRACE_CONFIG`; both reach the program correctly.
- An empty `AGENTIC_SDLC_SCRIPT` is treated as unset, not as the forwarded path.
- The trace outcome recorder clears `GIT_DIR` and `GIT_WORK_TREE` before its git calls, as the other ported tools do.

## Acceptance

- The trace suites hold each of the four cases.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high unclear
Risk-confidence: low
