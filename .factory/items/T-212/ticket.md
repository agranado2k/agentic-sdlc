---
id: T-212
type: ticket
title: The review worker contract and the broker agree on how a finding cites a line
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-21
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:44Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-20T22:43Z}
  - {stage: review, at: 2026-12-20T23:01Z}
  - {stage: qa, at: 2026-12-21T00:54Z}
  - {stage: done, at: 2026-12-21T00:54Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1105"
review:
  outcome: approved
  commit: "125b800ef9022d1a77c4a591030193cb93a709cb"
  by: "agranado"
  at: 2026-12-21T00:54Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-21T00:54Z
---

# T-212 · The review worker contract and the broker agree on how a finding cites a line

## Behaviour

The dispatched review's worker contract lets a reviewer cite a finding at `file:line-line`, a line range. The broker refuses a range with exit 65, so the whole report is lost. Two dispatched reviews on #1096 and one on #1086 were lost this way.

- The contract and the broker agree: either the broker accepts a range and anchors the inline comment on its first line, or the contract forbids a range and says so.
- WHEN a report cites a line the way the contract allows, the broker validates it and posts it.

## Acceptance

- A suite drives a report citing a line range red, then green, under whichever rule is chosen: accepted and anchored on the first line, or refused by a contract that names the single-line form.
- The broker's and the dispatched review's other suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high unclear
Risk-confidence: medium
