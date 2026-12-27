---
id: T-198
type: ticket
title: The update notes printer strips invisible format characters
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-26T21:06Z}
  - {stage: review, at: 2026-12-26T21:10Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1137"
review:
  outcome: approved
  commit: "7cc678c55dfe71828d18e878864da04c4c9712cd"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-198 · The update notes printer strips invisible format characters

## Behaviour

`agentic-sdlc update` prints each release's notes as data, with control characters stripped. It does not strip invisible format characters, so a release note can carry text the developer cannot see but a terminal or an agent reading the output still receives. #1080's review raised this as a security finding of MEDIUM severity.

- WHEN the update notes printer prints a release's notes, it also strips U+200B to U+200D, U+2060 to U+2064, U+FEFF, and the tag block U+E0000 to U+E007F.
- Every other character prints as today, including the visible non-ASCII text a note may hold.

## Acceptance

- A unit test drives each range red, then green: notes holding a character from each range print without it, and notes holding visible non-ASCII text print it unchanged.
- The update suite passes unchanged.

Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
