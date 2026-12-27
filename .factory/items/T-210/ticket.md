---
id: T-210
type: ticket
title: A records-only PR converges without a check table
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-26T19:05Z}
  - {stage: review, at: 2026-12-26T19:34Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1132"
review:
  outcome: approved
  commit: "78833f3d3b028ee8c69f8a22e7441cfbedefb211"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-210 · A records-only PR converges without a check table

## Behaviour

`/pr-iterate`'s check-table step reads the PR body's check table against its ticket's `Covers:` lines. On a PR that changes only the factory's records — a stage move, a gate, a proposed ticket — the ticket's `Covers:` makes "no table" read as every row missing, so the iteration stops short of green on a PR with nothing to check. Seen on #1093 and #1097.

- WHEN a PR's diff changes only the factory's records, the check-table step reads as not applicable and does not hold the iteration short of green.
- WHEN the diff changes anything else, a missing or short table still holds it, as today.

## Acceptance

- A suite drives the records-only case red, then green: a records-only diff with no table converges; the same ticket with a code change and no table still stops.
- This moves a shipped skill, so it ships with the wave's release: a fragment naming what it moved.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: high
