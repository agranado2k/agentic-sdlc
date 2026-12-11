---
id: T-148
type: ticket
title: A run-budget gate records a run over its token or time budget, and refuses it once enforced
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-136, T-138, T-139, T-140, T-128]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-148 · A run-budget gate records a run over its token or time budget, and refuses it once enforced

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- A budget policy, read at the base, gives each tier a token budget and a wall-clock budget per run. The glossary gains **run budget**, kept apart from the worker **Budget**, which bounds a process tree, not a run.
- A `run-budget` gate, on PRD-19's modes, judges each tool call of a run: over either budget is blocked, with the reason `tokens` or `time`.
- A run whose usage is missing is judged with the reason `unknown`, never as under budget.
- In `observe` the call goes through and one `gate.observe` is recorded for the run; in `enforce` the call is refused, a `gate.block` recorded, and PRD-19's escape applies.
- The shipped gates policy starts the gate in `observe`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-148.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- With an implementer budget of 2,000,000 tokens and 3 hours: a run at the budget passes; a run one token or one second over is recorded once in `observe` and refused in `enforce`; a run with no usage records `unknown` and is refused in `enforce`.
- The tool pre-guard's existing suite still passes, run after its port has landed.

Blocked by: T-136, T-138, T-139, T-140, T-128
Covers: R15, R16, R17, R21
Test-tier: R15 suite
Test-tier: R16 suite
Test-tier: R17 suite
Test-tier: R21 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
