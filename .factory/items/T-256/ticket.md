---
id: T-256
type: ticket
title: The review skill says what to do when the lens slicer refuses
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-01
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T17:13Z}
---

# T-256 · The review skill says what to do when the lens slicer refuses

## Behaviour

Found in T-122's review. Since the slicer runs in the program it has two exits the review skill does not name: 78, a slice policy holding a line that is no assignment, and 127, no program on PATH. Both write no slice. A session that reads on finds no file for any lens, and an absent slice can be taken for an empty one, which means a lens has nothing to read.

- The review skill names both exits beside the one it names today. On either, no lens runs, the review records no verdict, and the report quotes the slicer's line.
- The slice policy's header says a pattern cannot hold a space, since a space ends the field, and gives the spelling to use instead. Today such a pattern is split in two and can leave its lens an empty slice, with no word said.

## Acceptance

- A suite reads the review skill's passage and finds both exits and the stop on each, and goes red with either taken out.
- The spelling the policy's header gives selects a path holding a space, in the slicer's suite.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: high
