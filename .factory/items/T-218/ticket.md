---
id: T-218
type: ticket
title: The landing script reads the base run's jobs one at a time after the merge
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-21
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T00:11Z}
  - {stage: ready, at: 2026-12-21T00:54Z}
  - {stage: build, at: 2026-12-21T01:47Z}
  - {stage: review, at: 2026-12-21T01:47Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
approved_by: "agranado"
approved_at: 2026-12-21T00:54Z
links:
  pr: "#1114"
review:
  outcome: approved
  commit: "317aee4e49255360ca98a03a25e0d147cdecd2dc"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-218 · The landing script reads the base run's jobs one at a time after the merge

## Behaviour

T-209 changed only the check before the merge. After the merge, the landing script's wait on the base branch's run still lists the whole run's jobs (`gh run view --json jobs`), both to spot a job stuck in progress and to excuse a job no runner took (ADR-0057). On a run of about 73 jobs GitHub answered that list with HTTP 502 for over an hour (#1091), so the wait after a merge can still fail on it.

- The post-merge wait reads the jobs it needs one at a time, or pages the list smaller, with the same bounded retry as T-209's read.
- WHEN the reads still fail, the wait ends as it does today for an unreadable run, and says which read failed.

## Acceptance

- A suite drives a base run whose job list answers 502 while each job read answers: the wait judges the run correctly.
- A suite proves the retry is bounded.
- The landing script's other suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: high unclear
Risk-confidence: medium
