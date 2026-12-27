---
id: T-211
type: ticket
title: An excused check must belong to this repository's run
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-27
deps: []
links:
  pr: "#1136"
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-26T20:18Z}
  - {stage: review, at: 2026-12-26T20:54Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
review:
  outcome: approved
  commit: "611a2aaec12727cb9cd5f435a12c3df00dafe001"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-211 · An excused check must belong to this repository's run

## Behaviour

The landing script excuses a cancelled check by following the check's link to its Actions run and job, and reading that job as cancelled before a runner took it. It does not verify that the link points at this repository's own Actions run. A check whose link is crafted to point at an unrelated job that never ran could be excused, and a red PR could land.

- WHEN a cancelled check's link names a run in another repository, or a run that is not this PR's head's, the check is not excused and the landing refuses it.
- WHEN the link names this repository's run for the PR's head and the job never took a runner, the check is excused, as today.

## Acceptance

- A suite drives a foreign-repository link and a foreign-run link red, then green: neither is excused.
- The existing unrun-job legs pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high security
Risk-confidence: high
