---
id: T-171
type: ticket
title: The risk rule asks the central trace, and an unanswered read is high
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-120]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-171 · The risk rule asks the central trace, and an unanswered read is high

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The risk rule gets each review area's earned record by asking `earned-record`, the latest review verdict at the PR's head and the rulings there by asking `verdict-at-head` and `rulings-at-head`, and its own earlier verdicts by the question the contract names for them, instead of reading the local trace.
- Its output, the closed tokens it prints and the `risk.judge` it records, are unchanged.
- With the service unreachable and no kept answer younger than the window, the rule reads `high unclear`, so the lane holds.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-171.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The risk rule's existing suite passes with the local store `off`, answered by the local server, with no file under the suite directory changed in the diff.
- New cases with the server stopped: a kept answer 3 hours old gives the verdict the live answer gave; one 30 hours old, or none, gives `high unclear`.

Blocked by: T-170, T-120
Covers: R10, R13
Test-tier: R10 suite
Test-tier: R13 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
