---
id: T-263
type: ticket
title: The list of files the program is built from is written once
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T00:50Z}
---

# T-263 · The list of files the program is built from is written once

## Behaviour

The low-risk lane holds with `drift` when the installed program was not built from the base branch's sources. The build writes down the list of files that make the program, and the lane asks git for the same list at the base. Each spells the paths for itself, and no test compares the two. Found in T-121's review.

They agree today. A path added to one alone would hold every lane landing with `drift`; left out of both, a changed file would go unseen.

- The paths are declared once, and the build and the lane both read that declaration.
- What the lane holds on does not change.

## Acceptance

- One declaration of the paths stands in the program's sources and its build script, held by a unit test.
- The landing script's suite and T-121's approved one pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
