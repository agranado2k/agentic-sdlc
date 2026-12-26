---
id: T-224
type: ticket
title: A session records a landed ticket QA run, and the operator gates the batch in one command
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-26
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T17:37Z}
---

# T-224 · A session records a landed ticket's QA run, and the operator gates the batch in one command

## Behaviour

After a ticket lands, its QA is a run of its suites on the landed tree. Today the operator re-runs those suites by hand from a script the session writes. Then they record review, QA and done one ticket at a time, from their own shell. The session already runs the same suites, but its run leaves no record the operator's gate can read. So the operator repeats work only to put their name on it.

- A session records one QA-run event per landed ticket in the trace: the ticket, its merge commit, each suite it ran and its exit status, and the tree it ran on. The event is marked as the session's and never as the operator's.
- A script reads those events for every landed ticket whose QA gate is still open. It prints one batch of the operator's gate commands for the tickets whose recorded run passed at their merge commit, and lists apart every ticket whose run failed, is missing, or ran on another tree.
- The script records no gate itself. The gate stays the operator's act. The script only removes the re-run and the hand-written command list.

## Acceptance

- In a suite, a trace with three landed tickets holds one passing run at the merge commit, one failing run, and one run on another commit. The script prints gate commands for the first ticket only, and names the other two with their reasons.
- The QA-run event, written from a session, carries the session's mark. The suite shows that no argument can make it read as the operator's.
- The script writes no factory record and no trace event.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
