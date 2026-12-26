---
id: T-207
type: ticket
title: A detached review records its events under its own run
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
  - {stage: build, at: 2026-12-21T02:10Z}
  - {stage: review, at: 2026-12-21T02:35Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
links:
  pr: "#1117"
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
review:
  outcome: approved
  commit: "f9c9cc190199ae7d0fbf58463a367853a469e17d"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-207 · A detached review records its events under its own run

## Behaviour

A review run detached from `/pr-iterate` filed its trace events under the iteration's run, because TRACE_RUN was not set to the review's own detached run. The trace then reads the review as part of the iteration, and `/retro` cannot tell the two apart. Seen on #1087.

- WHEN a review runs detached from an iteration, its events carry the review's own run id, with the iteration as its parent.
- An iteration's own events keep the iteration's run.

## Acceptance

- A suite drives a detached review red, then green: its events name its own run, not the iteration's.
- The trace's suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
