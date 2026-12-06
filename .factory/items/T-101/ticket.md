---
id: T-101
type: ticket
title: Settle where a dispatched reviewer's token usage comes from
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-06
deps: []
priority: 3
links:
  pr: "#1053"
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-05T21:12Z}
  - {stage: review, at: 2026-12-05T21:16Z}
  - {stage: qa, at: 2026-12-06T02:36Z}
  - {stage: done, at: 2026-12-06T02:36Z}
review:
  outcome: approved
  commit: "6ee9cac"
  by: "agranado"
  at: 2026-12-06T02:36Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-06T02:36Z
---

# T-101 · Settle where a dispatched reviewer's token usage comes from

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- PRD-16's second open issue: a worker run through the agent dispatcher returns its stdout only, so the replay may have no token usage to price.
- Read the spend area's living spec, the agent dispatcher, the trace's spawn records and the agent harness adapters, and decide where the replay reads each trial's input and output tokens and model: the agent harness's own output, the trace's spawn records, or counted missing.
- Record the answer, its reason and the shape the run step stores (fields, file), as an Implementation Decision moved into PRD-16 by the operator, or as a decision record when it binds beyond the replay.

## Acceptance

- The decision is written down with the evidence read, and the run and cost tickets can name the stored usage shape without asking.
- Demo: the decision, recorded.

Covers: none (open-issue)
Tier: planner
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
