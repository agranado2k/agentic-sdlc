---
id: T-251
type: ticket
title: The cost summary counts the runs that never recorded an ending
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T04:30Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T07:17Z}
  - {stage: review, at: 2027-01-02T07:38Z}
  - {stage: qa, at: 2027-01-02T10:48Z}
  - {stage: done, at: 2027-01-02T10:48Z}
links:
  pr: "#1216"
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
review:
  outcome: approved
  commit: "617f72943db9dfb399d8c7c6c7cad56aa5f0b481"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1216)"
  at: 2027-01-02T10:48Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1216 landed, QA suites green on main"
  at: 2027-01-02T10:48Z
---

# T-251 · The cost summary counts the runs that never recorded an ending

## Behaviour

Found by T-147's review (PR 1176). The cost summary counts a spawn or session as missing only when its usage event, `agent.stop` for a spawn and `session.usage` for a session, holds no usage. One that wrote no such event, such as a dispatched worker recorded only as `spawn` and `spawn.end`, is not counted, so the missing count understates the gap. A group row whose usage is missing still prints its partial cost, and the CSV export prints a cost of 0 for an event that holds no usage, with nothing that says so.

- A spawn or session in the window with no usage event counts as missing, unless its run is still open.
- A group row whose cost is partial says so, and the CSV export marks a spawn or session event whose usage is missing.

## Acceptance

- The cost summary's edge suite counts a spawn with no usage event as missing and one in an open run as not missing, and holds a partial group row and its CSV rows to their marks.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
