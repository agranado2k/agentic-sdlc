---
id: T-196
type: ticket
title: The root guard allows discarding a root-checkout factory record that origin/main already supersedes
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-27
deps: []
priority: 3
links:
  pr: "#1135"
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-26T20:03Z}
  - {stage: review, at: 2026-12-26T20:28Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
review:
  outcome: approved
  commit: "eff819c644acd6f20e286b3d840d8b0d5443004e"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-196 · The root guard allows discarding a root-checkout factory record that origin/main already supersedes

## Behaviour

The root guard refuses every discard of a working change in the root checkout. When a session's factory record edit lands there by mistake and the same item has since moved on in a merged PR, the stale edit can only be cleared by the operator. The operator asked on 2026-12-14 for the guard to let an agent clear exactly that case.

- WHEN an agent discards a root-checkout edit to a factory item record, and origin/main already holds a version of that item whose `updated:` is later than the edit's, or whose latest stage is at or after the edit's latest stage, the guard allows the discard and says so in one line naming the item and the origin/main version that supersedes it.
- Every other discard stays refused as today: a record origin/main does not supersede, a record origin/main does not hold, any file outside the factory's items, and a discard that names a factory record together with any other path.
- The guard reads origin/main as the local ref has it and fetches nothing; an unreadable record or ref refuses.
- The guard is in the shared layer, so this is a release: VERSION bumped, an UPDATING.md entry, the pinned transcripts re-captured, and the tag cut.

## Acceptance

- The root guard's suite drives each case red, then green: a discard of a record origin/main supersedes by `updated:` is allowed; one superseded by stage is allowed; a record not superseded, a record origin/main lacks, a non-record path and a mixed discard are each refused.
- The guard's existing cases pass unchanged.
- A new decision record states the exception to the guard's refusal of every discard, and the decision index lists it.
- The self-host suite is green with the release's tag.

Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
