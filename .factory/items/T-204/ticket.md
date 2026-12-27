---
id: T-204
type: ticket
title: One step puts the program on PATH in CI
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T13:43Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-26T19:26Z}
  - {stage: review, at: 2026-12-26T19:43Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1133"
review:
  outcome: approved
  commit: "9a05f79b3a09324ac205037fa542e1da0267f294"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-204 · One step puts the program on PATH in CI

## Behaviour

Twenty-one jobs in the kit's CI and guards workflows each carry the same pasted step, "Put the agentic-sdlc program on PATH": twenty in kit CI, one in kit guards. The review of #1083 (T-112, landed as v1.0.0) found the copies. A change to how the program reaches PATH has to be made twenty-one times, and a copy that drifts goes unnoticed until its job breaks.

The ticket folds the copies into one shared mechanism: a reusable composite action, or another single place every job calls. The design constraint is the guards workflow. Its acceptance guard job takes the guard, and the scripts it reads through, from the base commit, never from the PR, so a PR cannot rewrite the guard that judges it. The step that puts the program on PATH sits today in the other guards job, which builds from the PR's checkout. Any shared step that a base-judged job uses must be read from that trusted ref too, never from the PR's head. A composite action referenced from the PR's checkout would let a PR change what such a job runs. The ticket says which guards jobs use the shared step, and from which ref each one reads it.

- WHEN a job needs the program, it calls the one shared step, and no job pastes its own copy.
- WHEN a guards job that judges from the base commit runs on a PR, the shared step it uses is read from the base, not from the PR's head.
- Every job that has the program on PATH today still has it, and every job's result is unchanged.

## Acceptance

- No workflow carries a pasted copy of the step; a suite or the gate fails when a job pastes one back.
- A guards job that judges from the base commit reads the shared step from the base; a PR that edits the shared step does not change what that job runs on that PR.
- The kit CI and guards workflows pass on the PR that lands it, with the same job set as before.

Tier: implementer
Confidence: medium
Label: none
Risk: high unclear
Risk-confidence: medium
