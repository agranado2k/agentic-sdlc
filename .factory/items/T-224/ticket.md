---
id: T-224
type: ticket
title: A session records a landed ticket's QA run, and the operator gates the batch from one printed list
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

# T-224 · A session records a landed ticket's QA run, and the operator gates the batch from one printed list

## Behaviour

After a ticket lands, its QA is a run of its suites on the landed tree. Today the operator re-runs those suites by hand from a script the session writes. Then they record review, QA and done one ticket at a time, from their own shell. The session already runs the same suites through `agentic-sdlc suite`, which records one `suite.run` (T-135). That event names only the tree and the overall outcome. It names no ticket, no merge commit, no per-suite exit status and no author, so the operator's gate cannot read it as that ticket's QA. So the operator repeats work only to put their name on it.

- A session's QA run is `agentic-sdlc suite` run on the landed merge commit's tree. Its existing `suite.run` event is extended with two `data.` fields, the ticket id and its merge commit, and with who ran it. There is no new event kind and no second runner.
- Who ran it is read by the ruling recorder's author rule (`scripts/ruling.sh`, ADR-0048): `session` under an agent-harness marker, `operator` otherwise, and never an argument. The Rust writer carries its own copy of the agent-marker list. The existing parity checks already hold `.githooks/pre-commit`'s list, `scripts/ruling.sh`'s (`tests/ruling.test.sh`), `adapters/claude-code/hooks/root-guard.sh`'s and `tests/lib.sh`'s (`tests/root-guard.test.sh`) to one list; this ticket adds the Rust copy to those checks and writes no new parity suite. The author is recorded for the operator to read: an `operator` run decides a ticket the same way a `session` run does.
- Every existing reader of `suite.run` keeps working unchanged: T-136's commit-gate read and the `suite-passed` answers of T-170 and T-175. The central trace's narrow questions (T-169, PRD-24) read the same event; this ticket changes none of them.
- A subcommand of the `agentic-sdlc` program, so it needs no port-inventory row, reads those `suite.run` events joined to `merge.land` through `trace.sh show --kind`. A landing names its ticket by its `related=ticket:T-<n>`. It does not parse the trace files itself. A ticket's QA gate is open when `factory show` lists no QA gate on it, and a ticket whose gate is already closed is skipped. Runs on another tree than the merge commit's are dropped first; then, when a ticket has several runs left, the latest decides. The subcommand prints one batch of the operator's `factory qa` commands for the tickets whose deciding run passed on their merge commit's tree. It lists apart every other ticket, each with one reason: its run failed, it has no run, or its run was on another tree.
- The subcommand records no gate itself. The gate stays the operator's act. The subcommand only removes the re-run and the hand-written command list.

## Acceptance

- In a suite, a trace holds four landed tickets: one with a passing run on its merge commit's tree, one with a failing run, one with no run, and one with a run on another tree. The subcommand prints a `factory qa` command for the first ticket only. It names the other three, each with its reason.
- A fifth landed ticket whose QA gate is already closed is skipped: the subcommand prints neither a command nor a reason for it.
- A ticket with an older failing run and a later passing run at its merge commit gets a command. With the order reversed, it is listed as failed.
- A run recorded under an agent-harness marker, read back from the trace, carries the ticket, the merge commit, the tree and `session`. The same run with no marker carries `operator`. No argument can change either. An `operator` run decides its ticket as a `session` run does.
- A ticket with an older passing run on its merge commit's tree and a later run on another tree gets a command.
- The extended parity check in `tests/ruling.test.sh` fails when the Rust copy of the agent-marker list differs from `.githooks/pre-commit`'s.
- The existing `suite.run` suites pass unchanged.
- The subcommand writes no factory record and no trace event.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
