---
id: T-161
type: ticket
title: The kit's own pull requests are scored on the Node validators, beside the Stryker baseline
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-156, T-159]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-161 · The kit's own pull requests are scored on the Node validators, beside the Stryker baseline

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- The kit's CI runs both evidence gates on each pull request's diff, in the modes the gates policy names, over the Node docs harness's validators, with coverage produced as the spike settled.
- The whole-validator Stryker run stays as it is, on demand and never a gate, so the baseline recorded in the diary stays comparable.
- A pull request touching no validator records evidence events with no function and no mutant, and passes.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-161.md`, names each listed path it moves; wave E's release ticket, T-190, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- A suite reads the kit's workflow definition and asserts the two gate runs, scoped to the validators, after the prior art that asserts on workflow definitions.
- The mutation measurement's suite passes unchanged.
- One kit pull request changing a validator shows both evidence events in the trace and both rows in its check table, recorded in the diary.

Blocked by: T-156, T-159
Covers: R17
Test-tier: R17 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
