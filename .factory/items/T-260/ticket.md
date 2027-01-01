---
id: T-260
type: ticket
title: A CRAP evidence run judges only the functions the change touched
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-01
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T19:21Z}
---

# T-260 · A CRAP evidence run judges only the functions the change touched

## Behaviour

`agentic-sdlc evidence crap` runs crapper on the files the change since the merge base touched. crapper scores every function of such a file and gives no line, so the run prints, records and judges functions nobody changed. PRD-20's R1 asks for one line per changed function, and T-159's gate would block a change for an old function it never touched. T-157 shipped it so as a known limit.

A run also ends `pass` when crapper found nothing it can score, such as a change in a language it does not read. Nothing tells that pass from one in which every function scored low.

- A function is judged when the change added it, or when its score differs from the one it has at the merge base. Any other function is neither printed nor recorded as the change's.
- A function that cannot be matched with one at the merge base, renamed or moved, is judged as added.
- A run with nothing to score says so, in its last line and in its event, apart from a run whose scores are all low.
- This lands before T-159's gate can be set to `enforce`. T-159 is approved, so its edges stay as they are, and the operator holds the order.

T-157's acceptance tests are approved. IF one of them cannot pass with this rule, THEN the build stops and the operator approves the change to it first.

## Acceptance

- In a suite with a stub `crapper`: a file holding an untouched function at 50 and a changed one at 10 ends `pass` and prints the changed one alone.
- An untouched function at 50 in a file the change touches never makes the run `over`; a new one at 50 does.
- A change crapper selects no file from records an outcome or a reason that a run with low scores does not.

Tier: implementer
Confidence: low
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
