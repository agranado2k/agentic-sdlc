---
id: T-145
type: ticket
title: A run gets at most 5 retries, then stops with retry-budget and files one item
parent: PRD-21
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-141, T-144, T-112, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-145 · A run gets at most 5 retries, then stops with retry-budget and files one item

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- Only the outermost caller retries: `/implement`'s and `/pr-iterate`'s loops ask for each retry through one program command; the tools they call do not retry on their own.
- Each retry is recorded in the trace for its run, so a resumed session keeps the count. A run gets at most 5 retries in all (the **retry budget**, a hard bound, not a gate with modes).
- The sixth request is refused: the run ends with the outcome `retry-budget`, and one item naming the run and its five retries is filed where draft 1's answer says, never a second for the same run.
- The command is `agentic-sdlc retry <step>`, for the run `TRACE_RUN` names, else the one open on the caller's stack: exit 0 the retry is allowed and recorded as one `run.retry` event, 1 `retry-budget`, 2 a caller error or no open run to count against, 69 a trace that cannot be read or written, nothing allowed. With the trace unconfigured it allows the retry and says it is not counted. It ends the run itself, and takes no outward action but the one item. The two skills ask for a retry before they look it up, so a retry that ends `unknown-outcome` is charged once. `tests/retry-budget.test.sh`'s header lists each choice its approval settles.
- Left open, and asked by no test: which checkout's inbox a linked worktree's item lands in, a second attempt at filing an item the forge refused outright, and a factory project with no `factory` CLI.
- The stop on the third identical failure keeps its behaviour and ends a run first when it comes first.
- The trace's vocabulary gains the retry record and the `retry-budget` run outcome. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-145.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- In a fixture run with five recorded retries, a sixth is refused, the run ends `retry-budget`, and exactly one item is filed; a second refusal in the same run files nothing more.
- A resumed session in the same run counts the retries already recorded.
- Three identical failures in a row stop the run as today, and the repeated-failure suites pass unchanged.
- The trace's existing suites pass, run after the trace's ports have landed; the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.
- One existing check cannot pass unchanged, whatever the record is called: `tests/trace.test.sh` section 22 holds the trace's kinds to a table written out in the suite ("every kind the script knows has a row in the table"). This ticket's diff adds the row `run.retry` and the word `retry-budget` to `run.end`'s row, changes no other line there, and its PR names it. Each suite that runs that one, `tests/trace-program.test.sh` and `tests/port-trace.test.sh` among them, needs nothing else for it.

Blocked by: T-141, T-144, T-112, T-119
Covers: R5, R6, R7, R8, R21
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R21 suite
Accept-test: R6 tests/retry-budget.test.sh::R6 a-run-is-allowed-five-retries-in-all-each-recorded-for-its-run
Accept-test: R6 tests/retry-budget.test.sh::R6 a-resumed-session-counts-the-retries-already-recorded
Accept-test: R6 tests/retry-budget.test.sh::R6 sessions-asking-at-once-share-the-five-and-file-one-item
Accept-test: R6 tests/retry-budget.test.sh::R6 a-retry-with-no-open-run-to-count-against-is-refused
Accept-test: R6 tests/retry-budget.test.sh::R6 with-the-trace-unconfigured-a-retry-is-allowed-and-not-counted
Accept-test: R6 tests/retry-budget.test.sh::R6 a-trace-that-cannot-be-read-or-written-allows-no-retry
Accept-test: R7 tests/retry-budget.test.sh::R7 a-sixth-retry-is-refused-the-run-ends-retry-budget-and-one-item-is-filed
Accept-test: R7 tests/retry-budget.test.sh::R7 a-second-refusal-in-the-same-run-files-nothing-more
Accept-test: R7 tests/retry-budget.test.sh::R7 the-item-goes-to-the-factory-inbox-else-the-operator-on-the-forge-else-stderr
Accept-test: R5 tests/retry-budget.test.sh::R5 the-two-skills-ask-for-each-retry-and-the-tools-they-call-ask-for-none
Accept-test: R8 tests/retry-budget.test.sh::R8 three-identical-failures-end-the-run-first-and-the-budget-files-nothing
Accept-test: R21 tests/retry-budget.test.sh::R21 the-ported-trace-takes-the-retry-record-and-the-retry-budget-outcome
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
