---
id: T-132
type: ticket
title: Measure the whole program with crapper and mutator, and record the first baseline
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-131]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-132 · Measure the whole program with crapper and mutator, and record the first baseline

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- The kit's measurement command, run on demand, runs crapper on every function of the program and mutator on the program's code, and prints both scores.
- It refuses to run while any tool in the port inventory still reads `sh`, naming the tools left.
- It never runs from a gate: neither the docs gate, a git hook nor a CI job calls it.
- The first whole-kit scores are recorded in the diary as the kit's baseline, beside the Node validators' mutation baseline, which stays comparable.

## Acceptance

- A suite, with crapper and mutator stubbed, asserts the command runs both and prints both scores, refuses on a fixture inventory with an `sh` tool, and that no gate, hook or workflow calls it.
- The diary carries the first baseline.

Blocked by: T-131
Covers: R9
Test-tier: R9 suite
Tier: implementer
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
