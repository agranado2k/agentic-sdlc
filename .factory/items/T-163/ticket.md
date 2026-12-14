---
id: T-163
type: ticket
title: Bootstrap offers the evidence gates once, and on a yes adds a workflow running both in observe
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-159, T-162, T-131]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-163 · Bootstrap offers the evidence gates once, and on a yes adds a workflow running both in observe

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- Bootstrap asks once whether to add the evidence gates, as it asks for `/dogfood`, with a flag for each answer for a run with nobody to ask.
- On a yes it copies in a consumer workflow running both evidence gates on each pull request in `observe`, and prints the `agentic-sdlc evidence install` command; the workflow installs nothing itself, so a tool missing on the runner records `unavailable`.
- On a no it copies nothing for the evidence gates, and the project is clean.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-163.md`, names each listed path it moves; wave E's release ticket, T-190, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, after the dogfood opt-in suite: bootstrap answered yes and answered no each give a project whose docs gate passes; only the yes has the workflow, and it names both gates in `observe`.

Blocked by: T-159, T-162, T-131
Covers: R16
Test-tier: R16 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: medium
