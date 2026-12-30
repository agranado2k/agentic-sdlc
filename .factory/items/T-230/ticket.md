---
id: T-230
type: ticket
title: The program refuses a non-UTF-8 argument with exit 2 instead of reading it lossily
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-26
updated: 2026-12-30
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
  - {stage: build, at: 2026-12-27T16:28Z}
  - {stage: review, at: 2026-12-27T16:39Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
links:
  pr: "#1155"
review:
  outcome: approved
  commit: "1be92701183b159e30338ae1320ad3ee65266bae"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-230 · The program refuses a non-UTF-8 argument with exit 2 instead of reading it lossily

## Behaviour

Since T-115 the program reads its arguments lossily: a non-UTF-8 argument no longer panics but runs on the replaced text, which could act on a mangled path. Found by the review of T-115 and ruled keep for that PR only.

- Any command that reads its arguments as text, every command but the three byte-for-byte forwards (failure-signature, coverage, check-table), given an argument that is not valid UTF-8 refuses with exit 2 and one line naming the argument position, before doing anything.

## Acceptance

- A suite passes a non-UTF-8 argument to each such command and gets exit 2 and no side effect.
- Every other suite passes unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high unclear
Risk-confidence: medium
