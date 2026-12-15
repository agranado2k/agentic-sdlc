---
id: T-199
type: ticket
title: The lens slicer gives the Rust program's sources to the security and API/CRUD lenses
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-15T21:58Z}
  - {stage: review, at: 2026-12-15T21:58Z}
  - {stage: qa, at: 2026-12-15T21:58Z}
  - {stage: done, at: 2026-12-15T21:58Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1092"
review:
  outcome: approved
  commit: "4f1d0a5b1c55cca4c1ba39e3526d75fc228ffdf3"
  by: "agranado"
  at: 2026-12-15T21:58Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T21:58Z
---

# T-199 · The lens slicer gives the Rust program's sources to the security and API/CRUD lenses

## Behaviour

The lens slicer gives the review lenses only the changed paths their rules select. No rule selects the Rust program's sources, so a PR that changes only that code reaches the security and API/CRUD lenses with an empty slice. #1064, #1079 and #1080 each raised this.

- WHEN a diff changes a Rust source of the program, the lens slicer puts it in the security lens's slice and in the API/CRUD lens's slice.
- Every other lens's slice, and every other path's slices, are as today.
- The rule lives in the lens slicer's policy, never in the skill. That policy ships filled to consumers, so the rule must read correctly in a consumer whose Rust sources are its own.

## Acceptance

- The lens slicer's suite drives it red, then green: a diff changing a Rust source of the program puts it in both slices.
- The lens slicer's existing cases pass unchanged.

Tier: mechanical
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
