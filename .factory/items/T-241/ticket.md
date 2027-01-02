---
id: T-241
type: ticket
title: The broker places findings on file names that hold a space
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
  - {stage: build, at: 2027-01-02T06:45Z}
  - {stage: review, at: 2027-01-02T07:00Z}
  - {stage: qa, at: 2027-01-02T08:13Z}
  - {stage: done, at: 2027-01-02T08:13Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
links:
  pr: "#1213"
review:
  outcome: approved
  commit: "7884a784d0b20b0b72fbb5ffabd3849fe02a91db"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1213)"
  at: 2027-01-02T08:13Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1213 landed, QA suites green on main"
  at: 2027-01-02T08:13Z
---

# T-241 · The broker places findings on file names that hold a space

## Behaviour

Found by T-123's review (PR 1166); the sh broker did the same. Git ends the diff's new-file line with a tab when the name holds a space, so the broker does not match the name and a finding on that file is misplaced.

- A finding on a changed line of a file whose name holds a space is posted inline at that line.

## Acceptance

- The broker's suite holds a finding on such a file to its inline position.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
