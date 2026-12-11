---
id: T-176
type: ticket
title: The run budgets ask for retries and usage
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-143, T-146, T-147, T-148, T-149]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-176 · The run budgets ask for retries and usage

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The budgets and run checks PRD-21 added get a run's retry count by asking `run-retries`, and its usage by asking `run-usage`, instead of reading the local trace.
- A retry or usage event still in the outbox counts at once, so a budget never misses the run's last step.
- With the service unreachable and no kept answer younger than the window, the budget check behaves as PRD-21's own rule for an unknown count says, and never blocks work.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-176.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The budgets' existing suites pass with the local store `off`, answered by the local server.
- A retry emitted a moment ago, still in the outbox, is counted by the next budget check.

Blocked by: T-170, T-143, T-146, T-147, T-148, T-149
Covers: R17
Test-tier: R17 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
