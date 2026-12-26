---
id: T-208
type: ticket
title: The lane wording names the unrun-job exception
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-21T02:07Z}
  - {stage: review, at: 2026-12-21T03:37Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1119"
review:
  outcome: approved
  commit: "47419afa4661db63b4ab5951edc6797757924674"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-208 · The lane wording names the unrun-job exception

## Behaviour

ADR-0057 makes a lane landing's post-merge wait read a job no runner took as green. The kit manual's lane text still says any base-branch workflow failing after a lane landing exits 1 and files a notice issue, which no longer matches what the landing script does.

- The lane text names the exception: a job cancelled before a runner took it does not count as a base-branch failure.
- A job that ran and failed, or was cancelled after it started, still exits 1 and files the notice, and the text still says so.

## Acceptance

- The check that holds the manual's lane text to the landing script is updated in the same change and goes red against the old wording, then green.
- The landing script's suites pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
