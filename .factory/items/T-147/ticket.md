---
id: T-147
type: ticket
title: The trace's cost summary counts missing usage and prints unknown above 5%
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-145, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-147 · The trace's cost summary counts missing usage and prints unknown above 5%

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- The trace's cost summary counts the spawns and sessions in its window that carry no usage.
- More than 5% of them missing: the summary prints `cost: unknown (<n> missing)` and no total.
- 5% or fewer missing: it prints the total and the count missing.
- The 5% threshold is a value of the trace policy, read at the base like every judging value.
- The summary is shipped, so this is a release: `VERSION` bumped, an `UPDATING.md` entry, the pinned transcripts re-captured, the release tagged.

## Acceptance

- Fixture traces of 200 spawns and sessions: 6 missing prints the total and `6 missing`; 14 missing prints `unknown (14 missing)` and no total; exactly 10 missing (5%) prints the total.
- The trace's existing suites pass, run after the trace's ports have landed; the self-host suite is green with the release's tag.

Blocked by: T-145, T-119
Covers: R12, R13, R14, R21
Test-tier: R12 suite
Test-tier: R13 suite
Test-tier: R14 suite
Test-tier: R21 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
