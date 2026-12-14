---
id: T-174
type: ticket
title: The lane and the landing script's checks ask the central trace
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-171, T-173, T-121]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-174 · The lane and the landing script's checks ask the central trace

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The landing script's checks get a PR's or a ticket's landing, open, iteration-at-head and escape state by asking `landing-state`, and the open escapes by asking `open-escapes`, instead of reading the local trace.
- The lane's escape handling reads the open escapes and the outcome recorder's answers through the same questions, and records its `lane.escape` as today.
- What the landing script prints, records and exits with is unchanged; the lane holds when the risk rule reads `high unclear` because nothing was answered.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-174.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The landing script's and the lane's existing suites pass with the local store `off`, answered by the local server, with no file under the suite directory changed in the diff.
- A new case with the server stopped and nothing kept: the lane holds and lands nothing.

Blocked by: T-170, T-171, T-173, T-121
Covers: R15
Test-tier: R15 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
