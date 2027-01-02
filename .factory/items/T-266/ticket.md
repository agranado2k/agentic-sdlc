---
id: T-266
type: ticket
title: The trace hooks read the tier names from the program's one list
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T02:34Z}
---

# T-266 · The trace hooks read the tier names from the program's one list

## Behaviour

Found in T-126's build and in the review of the pull request that filed T-265. The program declares the four tier names in its tier resolver. The trace hooks declare them again, to read a spawn's `Trace-Spawn:` line, and the spawn guard's refusal spells them a third time. No behaviour changes.

- The trace hooks read the names from the resolver's list, and the spawn guard's refusal is built from it.

## Acceptance

- The list of the four tier names stands once in the program's sources outside its tests.
- A test holds the refusal to today's text, byte for byte, and the resolver's and the hooks' suites pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: high shared-layer
Risk-confidence: high
