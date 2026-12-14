---
id: T-175
type: ticket
title: The gates ask for their blocks and suite results, and judge an unanswered check as in observe
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-170, T-136, T-138, T-139, T-140]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-175 · The gates ask for their blocks and suite results, and judge an unanswered check as in observe

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The gates PRD-19 added get a gate's recent blocks on a branch by asking `gate-blocks`, and whether a suite passed on a tree by asking `suite-passed`, instead of reading the local trace.
- With the service unreachable and no kept answer younger than the window, a gate judges each check that needs the answer as in `observe`: the change passes, and a `gate.observe` with the reason `unanswered` is recorded.
- A check that needs no answer, such as a missing stamp, is judged in the gate's own mode whatever the service's state.
- A `suite.run` pass still in the outbox backs a `Verified-by: suite` commit at once.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-175.md`, names each listed path it moves; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The gates' existing suites pass with the local store `off`, answered by the local server.
- With the server stopped and nothing kept, a gate in `enforce` refuses no commit on a check that needs an answer, and each such check records `unanswered`; a commit with no stamp is still refused.
- A kept `gate-blocks` answer 1 hour old is used, and the gate judges as `enforce`.

Blocked by: T-170, T-136, T-138, T-139, T-140
Covers: R11, R12, R17
Test-tier: R11 suite
Test-tier: R12 suite
Test-tier: R17 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
