---
id: T-173
type: ticket
title: The outcome recorder asks which merged PRs landed
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-173 · The outcome recorder asks which merged PRs landed

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The outcome recorder lists the merged PRs at the forge, hashes each number, and asks `landed` with those ids; it gets back the ids that have a landing, each with its merge commit's id.
- It turns the ids back into PR numbers and commits through its map and its own hashes, judges reverts and fixes with git as today, and records `merge.outcome` events as today; a second run records nothing.
- A landing another developer recorded matches, because the project key is shared.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-173.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The outcome recorder's existing suite passes with the local store `off`, answered by the local server, recording the outcomes it expects, with no file under the suite directory changed in the diff.
- Every request it sends is searched for the fixture's PR numbers and commits, and none is found.
- A landing emitted by a second fixture installation of the same project is matched.

Blocked by: T-170, T-119
Covers: R16
Test-tier: R16 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
