---
id: T-229
type: ticket
title: The review skill and the landing script call the check-table reader with the changed paths
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-26
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
---

# T-229 · The review skill and the landing script call the check-table reader with the changed paths

## Behaviour

T-210 gave the check-table reader a changed-paths option so a records-only PR converges, but only the iterate skill passes it. The review skill's check-table step and the landing script still call the reader without it, so a records-only PR there still reads as missing rows. Found by the review of T-210.

- Both callers pass the PR's changed paths, built the same way the iterate skill builds them, renames included and an empty list on a failed fetch.
- The land suite holds T-109's approved acceptance tests, so this change trips the acceptance guard. The operator must re-approve those tests before it can land.

## Acceptance

- The review-pr output suite and the land suite each hold the caller to passing the paths, and a records-only PR with no table is not refused for it.
- The operator records the re-approval of T-109's tests at the change's commit, and the acceptance guard passes on the PR.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
