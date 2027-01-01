---
id: T-239
type: ticket
title: A forward on an older program names the version gap instead of writing nothing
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
  - {stage: build, at: 2027-01-01T03:22Z}
  - {stage: review, at: 2027-01-01T03:36Z}
approved_by: "agranado"
approved_at: 2026-12-31T20:57Z
links:
  pr: "#1178"
---

# T-239 · A forward on an older program names the version gap instead of writing nothing

## Behaviour

Found landing T-119: right after the trace port landed, `trace.kit.sh emit` ran against the program installed before it, printed "trace: unconfigured" and wrote nothing, exit 0. Any checkout whose program lags its scripts loses trace events silently until someone reinstalls.

- A forwarded sh tool whose program is older than the subcommand it forwards to says so, names the reinstall command, and fails, rather than reporting the trace as unconfigured.

## Acceptance

- A suite runs the trace forward against a program built before the trace port and holds it to a non-zero exit naming the version gap, with no "unconfigured" line.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: high invisible
Risk-confidence: medium
