---
id: T-223
type: ticket
title: The landing script's job-read retry count is an environment knob
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-21
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T03:55Z}
  - {stage: ready, at: 2026-12-26T17:31Z}
  - {stage: build, at: 2026-12-26T18:05Z}
  - {stage: review, at: 2026-12-26T18:17Z}
approved_by: "agranado"
approved_at: 2026-12-26T17:31Z
links:
  pr: "#1125"
---

# T-223 · The landing script's job-read retry count is an environment knob

## Behaviour

The landing script's read of a job by its id retries a bounded number of times, `JOB_READ_TRIES`, and that count is hard-coded at 3, while the spacing between the reads (`LAND_POLL_SECONDS`) and the rate-limit wait ceiling (`LAND_RATE_WAIT_MAX`) are environment knobs, as are the poll counts. An operator or a suite can stretch the spacing but not the count, and a suite proving the bound must live with the fixed 3.

- The job-read retry count is read from an environment knob in the script's existing `LAND_` family, defaulting to today's 3.
- A value that is not a positive whole number is refused before any forge call, exit 2, naming the knob; the script's header names the knob beside the others.

## Acceptance

- A suite sets the knob to 1 and to 5 against a forge whose job read always fails, and counts exactly that many reads.
- With the knob unset the landing script's suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
