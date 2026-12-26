---
id: T-224
type: ticket
title: A session records a landed ticket's QA run, and the operator gates the batch in one command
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

After a ticket lands, its QA is a run of its suites on the landed tree. Today the operator re-runs those suites by hand from a script the session writes. Then they record review, QA and done one ticket at a time, from their own shell. The session already runs the same suites through `agentic-sdlc suite`, which records one `suite.run` (T-135). That event names only the tree and the overall outcome. It names no ticket, no merge commit, no per-suite exit status and no author, so the operator's gate cannot read it as that ticket's QA. So the operator repeats work only to put their name on it.

- A session's QA run is `agentic-sdlc suite` run on the landed merge commit's tree. Its `suite.run` gains what it lacks: the ticket, the merge commit, each suite's exit status, and who ran it. The ticket says, before any code, whether those are new `data.` fields on `suite.run` or a derived event of their own, and why. It never adds a second runner.
- Who ran it is read from the environment the way the ruling recorder reads `data.by` (ADR-0048): `session` under an agent-harness marker, `operator` otherwise, and never an argument.
- A script joins `trace.sh show --kind merge.land` with those runs for every landed ticket whose factory QA gate is still open. It does not parse the trace files itself. It prints one batch of the operator's `factory qa` commands for the tickets whose recorded run passed on their merge commit's tree. It lists apart every other ticket, each with one reason: its run failed, it has no run, or its run was on another tree.
- The script records no gate itself. The gate stays the operator's act. The script only removes the re-run and the hand-written command list.

## Acceptance

- In a suite, a trace holds four landed tickets: one with a passing run on its merge commit's tree, one with a failing run, one with no run, and one with a run on another tree. The script prints a `factory qa` command for the first ticket only. It names the other three, each with its reason.
- A run recorded from a session, read back from the trace, carries the ticket, the merge commit, each suite's exit status, the tree and `session`. The suite shows that no argument can make it read as the operator's.
- The script writes no factory record and no trace event.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
