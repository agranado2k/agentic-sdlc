---
id: T-203
type: ticket
title: One parser for the trace's --blob argument
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T13:43Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-15T21:58Z}
  - {stage: review, at: 2026-12-15T21:58Z}
  - {stage: qa, at: 2026-12-15T21:58Z}
  - {stage: done, at: 2026-12-15T21:58Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1088"
review:
  outcome: approved
  commit: "67460941da045639507e8edaea2b7e8cf8d79898"
  by: "agranado"
  at: 2026-12-15T21:58Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T21:58Z
---

# T-203 · One parser for the trace's --blob argument

## Behaviour

The program's trace writer parses its `--blob` argument in two branches: one for `--blob <file>`, one for `--blob=<file>`. The review of #1083 (T-112, landed as v1.0.0) found them duplicated, each with the same two error messages: one for a second blob, one for a missing file. A change to one branch's message or check can miss the other.

The ticket merges the two branches behind one helper, so each check and each message is written once. It is a refactor, with no behaviour change.

- WHEN `--blob` is given in either spelling, it is checked by the same helper and fails with the same messages as today.
- Every exit code, message and written event is unchanged.

## Acceptance

- Oracle: `cargo test && sh tests/trace-program.test.sh` exits 0, before and after, with no test edited.
- Each of the two error messages appears once in the trace writer's source.
- The other trace suites pass unchanged.

Tier: mechanical
Confidence: high
Label: ready-for-agent
Risk: low
Risk-confidence: high
