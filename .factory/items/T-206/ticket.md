---
id: T-206
type: ticket
title: The replay report's held test covers a CRITICAL false alarm
parent: agentic-sdlc
class: toil
stage: build
created: 2026-12-15
updated: 2026-12-26
deps: [T-104]
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-26T19:56Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
---

# T-206 · The replay report's held test covers a CRITICAL false alarm

## Behaviour

The replay report's held test has a false-alarm scenario for a HIGH control finding only. Code that counted HIGH alone as a false alarm would still pass R20. A CRITICAL control scenario closes that gap.

- The held test adds a control case whose only finding is CRITICAL, and asserts it counts as a false alarm.
- It edits a held test, so the operator re-approves the tests before the build.
- The held test arrives with T-104, so this ticket waits on it.

## Acceptance

- Oracle: `sh tests/replay-report.test.sh` exits 0, and fails against a report that counts HIGH alone.
- The operator's test approval is recorded at the edited test's commit.

Tier: mechanical
Confidence: high
Class: toil
Label: none
Risk: low
Risk-confidence: high
