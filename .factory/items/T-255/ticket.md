---
id: T-255
type: ticket
title: The landing waits only for workflow runs its merge started
parent: agentic-sdlc
class: toil
stage: ready
created: 2027-01-01
updated: 2027-01-01
deps: [T-121]
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T17:13Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
---

# T-255 · The landing waits only for workflow runs its merge started

## Behaviour

Found at pr:#1184's landing on 2027-01-01. The daily run of the branch-rules workflow started on the merge commit while the landing waited, and failed for a missing secret, as it does every day. The landing counted it with the merge's own runs, exited 1 and recorded `workflows=failure` for a change that broke nothing.

- The landing's wait, and the failure it judges, take in only the runs the merge's push to the base branch started. A run that a release's tag push started is not among them, as today: it runs on the tag, not the branch.
- A run of another trigger on the same commit, scheduled or by hand, is neither waited for nor judged.
- The lane's check that the base's head is green keeps its own reading of the base's runs: this ticket does not change it.
- A landing that finds no run started by its push behaves as it does today when it finds none.

The rule lives in the landing script, which T-121 ports to the program, so it is changed once, after that port.

## Acceptance

- In the landing suite, a merge whose push runs pass and whose commit also holds a failed scheduled run: the landing exits 0 and records `workflows=success`.
- The same with the scheduled run still in progress: the landing does not wait for it.
- A failed push run still exits 1, with or without a scheduled run beside it.
- The existing landing cases pass unchanged.

Blocked by: T-121
Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
