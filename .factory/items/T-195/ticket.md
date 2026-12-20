---
id: T-195
type: ticket
title: The dogfood opt-in suite does not copy an untracked cargo build directory
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-20
deps: []
priority: 3
links:
  pr: "#1091"
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-15T20:43Z}
  - {stage: review, at: 2026-12-15T20:43Z}
  - {stage: qa, at: 2026-12-20T16:12Z}
  - {stage: done, at: 2026-12-20T16:13Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
review:
  outcome: approved
  commit: "5a6ed2a7098c914f157215ef8ff962cd4dfeb757"
  by: "agranado"
  at: 2026-12-20T16:12Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-20T16:12Z
---

# T-195 · The dogfood opt-in suite does not copy an untracked cargo build directory

## Behaviour

The dogfood opt-in suite copies the checkout to build its fixtures. When a cargo build directory exists in the checkout, untracked and ignored, the copy takes it too, and the suite runs out of memory (exit 71). It is green in CI, where no build has run first, and red on a developer's machine after one.

- WHEN the dogfood opt-in suite builds its fixtures, it does not copy the untracked cargo build directory.
- What the suite proves, both answers to the opt-in producing a clean project, is unchanged.

## Acceptance

- Oracle: `cargo build && sh tests/dogfood-optin.test.sh` exits 0 in a checkout with a build directory present.
- The suite passes as today in a checkout without one.

Tier: mechanical
Confidence: high
Label: none
Risk: low
Risk-confidence: high
