---
id: T-219
type: ticket
title: The runtime spec and the landing script header name the unrun-job exception for the lane notice
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-21
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T03:54Z}
  - {stage: ready, at: 2026-12-26T17:31Z}
  - {stage: build, at: 2026-12-26T18:04Z}
  - {stage: review, at: 2026-12-26T18:23Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-26T17:31Z
links:
  pr: "#1126"
review:
  outcome: approved
  commit: "2a5643c193b5e5862635086707cb06f2b88df546"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-219 · The runtime spec and the landing script header name the unrun-job exception for the lane notice

## Behaviour

T-208 put the unrun-job exception (ADR-0057) into the kit manual's lane text: after a lane landing, a job cancelled before a runner took it is no base-branch failure, so it neither exits 1 nor files the operator's notice. Two other places that state the same rule still say any failed base-branch workflow does both: the runtime living spec's R100, and the landing script's own header comment for the lane notice (its usage paragraph and the comment above the notice step). The header's general description of the post-merge wait already names ADR-0057; only the lane-notice wording lags.

- R100 names the exception: a base-branch run whose only red jobs were cancelled before a runner took them is not a failure for the notice, while a job that ran and failed, or was cancelled after it started, still exits 1 and files the notice.
- The landing script's lane-notice comments say the same, citing ADR-0057.
- No behaviour of the landing script changes.

## Acceptance

- The check that holds the manual's lane text to the landing script also holds R100's wording, goes red against the old wording, then green.
- The landing script's suites and the docs gate pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
