---
id: T-172
type: ticket
title: The ruling recorder asks the central trace for the verdicts and rulings at a head
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-120]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-172 · The ruling recorder asks the central trace for the verdicts and rulings at a head

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The ruling recorder gets the latest review verdict at a PR's head by asking `verdict-at-head`, and the rulings there by asking `rulings-at-head`, instead of reading the local trace; its `--unruled` and `--defaults` forms read the same answers.
- What it prints and records, and its exit statuses, are unchanged.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-172.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The ruling recorder's existing suite passes with the local store `off`, answered by the local server, with no file under the suite directory changed in the diff.
- A ruling recorded a moment ago, still in the outbox, is counted by the next `--unruled`, so it is not recorded twice.

Blocked by: T-170, T-120
Covers: R14
Test-tier: R14 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
