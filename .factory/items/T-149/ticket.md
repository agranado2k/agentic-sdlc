---
id: T-149
type: ticket
title: A completion gate catches an agent that stops before its task contract's endpoint
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-141, T-136, T-138, T-139, T-140]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-149 · A completion gate catches an agent that stops before its task contract's endpoint

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- A new stop hook, written in the kit's program and wired kit-only first, runs when an agent stops with a task contract open, and checks the contract's endpoint (`reviewed-pr`, `tickets`, `artifact`, `local-worktree`) by the evidence draft 1 named for each.
- An endpoint not met is judged blocked, with the endpoint as the reason. In `observe` the stop goes through and one `gate.observe` is recorded; in `enforce` the stop is blocked and the agent told which endpoint it has not reached, and after two blocks the third stop goes through with `gate.escape`.
- No task contract open: the stop goes through and nothing is recorded.
- The shipped gates policy starts the gate in `observe`. The glossary gains **completion gate**.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-149.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- A fixture run whose contract's endpoint is `reviewed-pr`, stopping with commits pushed and no pull request open: recorded once in `observe`; in `enforce` blocked twice and let through on the third with `gate.escape`.
- The same run with the endpoint met, and a stop with no contract open, record nothing; each other endpoint is driven met and unmet once.

Blocked by: T-141, T-136, T-138, T-139, T-140
Covers: R18, R19, R20
Test-tier: R18 suite
Test-tier: R19 suite
Test-tier: R20 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
