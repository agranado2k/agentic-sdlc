---
id: T-143
type: ticket
title: The landing script checks a merge's idempotency key before it retries
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-141, T-142, T-121]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-143 · The landing script checks a merge's idempotency key before it retries

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- Each outward action the landing script takes (the merge, and each pull request or issue it opens: a lane escape's revert, a notice to the operator) carries an idempotency key, the run id and the step.
- On a retry, before acting, the landing script looks the key up in the trace and at the forge. A merge already done, or a pull request or issue already open with the key, is reused: its result is recorded once and nothing is acted again.
- The key not found: the script acts once, as on a first attempt.
- The forge cannot be reached for the lookup: the script acts on nothing and fails with `unknown-outcome`.
- The script's own re-runs of a release's failed workflows and of a stuck job follow draft 1's answer: kept as they are, or handed to the outermost caller.

## Acceptance

- With a fake forge that merges and then reports a failure, a retried landing merges once, records one `merge.land`, and makes no second merge call; the same for a notice issue that was filed and then reported failed.
- A key not found acts once; an unreachable lookup acts on nothing and fails `unknown-outcome`.
- The landing script's existing suite still passes, run after its port has landed.

Blocked by: T-141, T-142, T-121
Covers: R1, R2, R3, R4, R5, R21
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R21 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high irreversible
Risk-confidence: medium
