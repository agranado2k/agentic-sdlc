---
id: T-209
type: ticket
title: The landing script reads an excused job's record directly
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-15
updated: 2026-12-20
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-20T22:43Z}
  - {stage: review, at: 2026-12-20T23:06Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1106"
---

# T-209 · The landing script reads an excused job's record directly

## Behaviour

To excuse a job no runner took, the landing script lists the whole run's jobs (`gh run view --json jobs`, 100 per page). On a 73-job run GitHub answered that list with HTTP 502 for over an hour, so the landing failed closed and a green PR could not land (#1091).

- The script reads the one excused job by its id through the Actions jobs endpoint, or pages the list smaller, with a bounded retry on a server error.
- WHEN the read still fails after the retries, the landing fails closed, as today, and says which read failed.

## Acceptance

- A suite drives a forge that answers the run's job list with 502 red, then green: the landing reads the one job and proceeds.
- A suite proves the retry is bounded: a forge that always answers 502 ends the landing failed closed, not hung.
- The landing script's other suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: high unclear
Risk-confidence: medium
