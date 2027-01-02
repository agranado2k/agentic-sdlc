---
id: T-243
type: ticket
title: The replay tells a program it cannot run from an invalid report
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-31
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-31T23:28Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T07:22Z}
  - {stage: review, at: 2027-01-02T07:24Z}
  - {stage: qa, at: 2027-01-02T08:13Z}
  - {stage: done, at: 2027-01-02T08:13Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
links:
  pr: "#1215"
review:
  outcome: approved
  commit: "4449c7b968705c2b38d2e7384e6c54e716d20126"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head; the report's reading of a stopped run is filed as a follow-up (#1215)"
  at: 2027-01-02T08:13Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1215 landed, QA suites green on main"
  at: 2027-01-02T08:13Z
---

# T-243 · The replay tells a program it cannot run from an invalid report

## Behaviour

Found by T-123's review (PR 1166). The review replay's report check reads any failure of the broker as an invalid report, including an unknown subcommand from a program older than the scripts. A whole run could be scored invalid for that reason alone.

- The replay stops, naming the program, when the broker's check could not run, and records no report as invalid for it.

## Acceptance

- The replay run suite holds a program without the broker's subcommand to a stop, with no report marked invalid.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
