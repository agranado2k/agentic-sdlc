---
id: T-177
type: ticket
title: Consumers ship with the local store off; the kit keeps its own
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-171, T-172, T-173, T-174, T-175, T-176]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-177 · Consumers ship with the local store off; the kit keeps its own

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The trace policy a consumer is bootstrapped with sets the local store switch to `off`; the kit's own trace policy keeps `keep` until the cross-project retro moves to the central trace.
- The updating recipe tells an existing consumer how to switch its own policy file to `off`, and that every reader now asks the central trace.
- This closes the PRD. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-177.md`, names each listed path it moves; wave H's release ticket, T-193, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The bootstrap acceptance suite asserts a freshly bootstrapped project's switch reads `off`, and the self-host suite asserts the kit's reads `keep`.
- A fixture consumer with the switch `off` runs the risk rule, the ruling recorder, the outcome recorder and the lane through one PR's landing, and nothing stays under the local trace store after delivery.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment, and the docs gate passes.

Blocked by: T-171, T-172, T-173, T-174, T-175, T-176
Covers: R18
Test-tier: R18 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
