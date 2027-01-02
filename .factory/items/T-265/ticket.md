---
id: T-265
type: ticket
title: The kit's wrappers say why the tier policy could not be found
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T02:28Z}
---

# T-265 · The kit's wrappers say why the tier policy could not be found

## Behaviour

The kit's wrappers for the trace, the risk rule and the ruling recorder ask the resolver's wrapper for the tier policy and throw its stderr away. With the program missing, or too old to know the resolver, they say only that no policy was named and to run from the kit's root. The line naming the install command is lost, and the advice is wrong. Found in T-126's build.

- When the resolver's wrapper fails, each of the three prints that wrapper's own line beside its own.
- Away from the kit's root, each says what it says today.
- The trace hooks read the tier names from the program's one list, instead of a second copy of it.

## Acceptance

- With no program on PATH, and with a stand-in for an older one, a suite finds the install line on each wrapper's stderr and nothing done, and goes red on today's wrappers.
- The tier names stand once in the program's sources outside its tests.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
