---
id: T-257
type: ticket
title: The verifier is handed the spec line of a requirement the PR names by its plain id
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-01
updated: 2027-01-01
deps: [T-124]
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T17:13Z}
---

# T-257 · The verifier is handed the spec line of a requirement the PR names by its plain id

## Behaviour

Found in T-144's verification. The dispatcher stages, for each passing row of the PR's check table, the living spec's line of that requirement. It finds the line only when the row's id names its area, as in `reliability/R2`. A ticket cut from a PRD with one area writes the plain `R2`, and so does its PR, so the staged file is empty and the verifier judges the row without the requirement's text unless it looks for it itself.

- For a plain id, the dispatcher takes the area from the `Area:` line of the ticket's PRD, read at the PR's head, and stages that spec's line.
- Where no area can be told, or the spec holds no such line, the verifier's contract says that the requirement was not found, in place of an empty file that says nothing.
- An id that names its area is read as today.

The rule lives in the skill dispatcher, which T-124 ports to the program, so it is changed once, after that port.

## Acceptance

- In the dispatcher's suite, a ticket whose PRD names one area and a check table with a plain id: the staged spec file holds that requirement's line.
- The same with a PRD that names no area: the contract says the requirement was not found.
- A row whose id names its area stages the line it does today.

Blocked by: T-124
Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
