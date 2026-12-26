---
id: T-216
type: ticket
title: The landing script retries a rate-limited job read with a backoff
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-21
updated: 2026-12-26
deps: []
priority: 3
links:
  pr: "#1118"
stages:
  - {stage: proposed, at: 2026-12-21T00:11Z}
  - {stage: ready, at: 2026-12-21T00:54Z}
  - {stage: build, at: 2026-12-21T02:13Z}
  - {stage: review, at: 2026-12-21T02:44Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
approved_by: "agranado"
approved_at: 2026-12-21T00:54Z
review:
  outcome: approved
  commit: "f309ed4839879cbefffd125bd3bad869c90369e6"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-216 · The landing script retries a rate-limited job read with a backoff

## Behaviour

Since T-209 the landing script reads an excused job by its id and retries only a server error; any 4xx answer, a 429 rate limit or a 403 secondary rate limit included, ends the read at once and the landing fails closed. A rate limit usually clears within a minute, so a green PR is refused for a transient reason.

- WHEN the job read answers 429, or 403 with a rate-limit signal, the script waits (the answer's `Retry-After` when present, else a bounded backoff) and reads again, within the same bounded number of reads.
- Any other 4xx still ends the read at once.

## Acceptance

- A suite drives a forge that answers 429 then 200: the landing proceeds.
- A suite drives a forge that always answers 429: the landing fails closed within the bound, naming the read.
- A 404 is still read once.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: high unclear
Risk-confidence: medium
