---
id: T-146
type: ticket
title: The spawn guard records a hash of the spawned skill's files on each spawn
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-105, T-128]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-146 · The spawn guard records a hash of the spawned skill's files on each spawn

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- When the spawn guard admits a spawn, it computes a **skill hash** over the files of the skill its `Trace-Spawn:` line names, read in a fixed order, and records it on the spawn's trace event.
- The same files give the same hash; an edit to any one of them gives a different one.
- A skill with no directory in the repository gets the hash `none`.
- The session never writes the hash, and the `Trace-Spawn:` line is unchanged, so no skill is edited.
- The glossary gains **skill hash**.

## Acceptance

- A spawn of a fixture skill records its hash; a second spawn with the files unchanged records the same hash; editing one file of the skill changes it; a spawn naming a skill with no directory records `none`.
- The spawn guard's existing suite still passes, run after its port has landed.

Blocked by: T-105, T-128
Covers: R9, R10, R11, R21
Test-tier: R9 suite
Test-tier: R10 suite
Test-tier: R11 suite
Test-tier: R21 suite
Tier: implementer
Confidence: high
Label: none
Risk: high invisible
Risk-confidence: medium
