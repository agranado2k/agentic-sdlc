---
id: T-145
type: ticket
title: A run gets at most 5 retries, then stops with retry-budget and files one item
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-141, T-144, T-112, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-145 · A run gets at most 5 retries, then stops with retry-budget and files one item

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- Only the outermost caller retries: `/implement`'s and `/pr-iterate`'s loops ask for each retry through one program command; the tools they call do not retry on their own.
- Each retry is recorded in the trace for its run, so a resumed session keeps the count. A run gets at most 5 retries in all (the **retry budget**, a hard bound, not a gate with modes).
- The sixth request is refused: the run ends with the outcome `retry-budget`, and one item naming the run and its five retries is filed where draft 1's answer says, never a second for the same run.
- The stop on the third identical failure keeps its behaviour and ends a run first when it comes first.
- The trace's vocabulary gains the retry record and the `retry-budget` run outcome. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-145.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- In a fixture run with five recorded retries, a sixth is refused, the run ends `retry-budget`, and exactly one item is filed; a second refusal in the same run files nothing more.
- A resumed session in the same run counts the retries already recorded.
- Three identical failures in a row stop the run as today, and the repeated-failure suites pass unchanged.
- The trace's existing suites pass, run after the trace's ports have landed; the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-141, T-144, T-112, T-119
Covers: R5, R6, R7, R8, R21
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R21 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
