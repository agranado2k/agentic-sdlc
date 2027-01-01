---
id: T-239
type: ticket
title: A forward on an older program names the version gap instead of writing nothing
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-30
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-30T20:31Z}
  - {stage: ready, at: 2026-12-31T20:57Z}
  - {stage: build, at: 2027-01-01T03:22Z}
  - {stage: review, at: 2027-01-01T03:36Z}
  - {stage: qa, at: 2027-01-01T04:30Z}
  - {stage: done, at: 2027-01-01T04:30Z}
approved_by: "agranado"
approved_at: 2026-12-31T20:57Z
links:
  pr: "#1178"
review:
  outcome: approved
  commit: "f2e76a6552a195b8a8d9d75485aefed37340a008"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1178)"
  at: 2027-01-01T04:30Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1178 landed, QA suites green on main"
  at: 2027-01-01T04:30Z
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
