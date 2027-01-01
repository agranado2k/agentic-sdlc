---
id: T-251
type: ticket
title: The cost summary counts the runs that never recorded an ending
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-01
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T04:30Z}
---

# T-251 · The cost summary counts the runs that never recorded an ending

## Behaviour

Found by T-147's review (PR 1176). The cost summary counts a spawn or session as missing only when its closing event holds no usage. One that wrote no closing event at all is not counted, so the missing count understates the gap. The group rows and the CSV export still print partial costs with nothing that says so.

- A spawn or session in the window with no closing event counts as missing, unless its run is still open.
- A group row whose cost is partial says so, and the CSV export marks the same rows.

## Acceptance

- The cost summary's edge suite holds a spawn with no closing event to a missing one and an open run to neither, and a partial group row to its mark.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
