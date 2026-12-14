---
id: T-159
type: ticket
title: crap-diff and mutation-diff run as gates on PRD-19's modes, shipped in observe
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-158, T-136, T-138, T-139, T-140]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-159 · crap-diff and mutation-diff run as gates on PRD-19's modes, shipped in observe

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- The two evidence runs are gates named `crap-diff` and `mutation-diff`, each reading its mode from the gates policy at the base.
- `crap-diff` judges a change blocked when any changed function scores above the evidence policy's threshold; `mutation-diff`, when any mutant survives in the changed code.
- In `observe` the run exits as a pass and records one `gate.observe` naming the gate, the subject and the reason, `crap-over`, `survived`, `unavailable` or `capped`; in `enforce` it blocks with one `gate.block`, with PRD-19's two-block escape; in `off` it does not run.
- In `enforce`, the outcomes `unavailable` and `capped` are judged blocked.
- The shipped gates policy sets both gates to `observe`; promotion is the operator's, through `gate report` and a reviewed policy change.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-159.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, reusing PRD-19's mode and escape fixtures with stub tools: a function at 30 passes and one at 31 is over; over the threshold and a survivor each record one evidence event and one `gate.observe` in `observe` and block in `enforce`; `unavailable` and `capped` block in `enforce`; the third attempt after two blocks escapes; `off` records nothing.
- A suite asserts the shipped gates policy names both gates `observe`.

Blocked by: T-158, T-136, T-138, T-139, T-140
Covers: R4, R5, R6, R9
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R9 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
