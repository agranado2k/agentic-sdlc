---
id: T-169
type: ticket
title: The central trace answers ten narrow questions and refuses any other
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-168]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-169 · The central trace answers ten narrow questions and refuses any other

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- First, one decision record that amends the risk rule's record (its route to the trace is now the narrow questions, with the kept-answer window, and an unanswered read is `high`) and, in the same record, the earned record's readers, the lane's two records and the ruling recorder's record. The decision index names it, and the living spec for the narrow-questions area is created, keeping the PRD's R1 to R18.
- The ten questions are written into the client-to-server contract the central trace's first ticket wrote: `earned-record`, `verdict-at-head`, `rulings-at-head`, `landing-state` (for a PR or a ticket), `open-escapes`, `landed`, `gate-blocks`, `suite-passed`, `run-retries` and `run-usage`, each with its name, typed arguments and a typed answer of closed tokens, digits and ids only. The contract also says which question gives the risk rule its own earlier verdicts, which it reads today to avoid recording a verdict twice; that answer stays inside the ten.
- The service answers each of the ten from a project's stored events, and never returns an event.
- A question outside the set, or one whose arguments do not match their types, is refused, with nothing answered.
- The service answers only about the project its token belongs to; a question carrying another project's ids answers as if those ids had no events.

## Acceptance

- Suite, against the local server of the central trace with a fixture project's events: each of the ten questions answers in its declared shape, and every answer holds only closed tokens, digits and ids; an eleventh question name and a question with a mistyped argument are each refused with nothing answered; a token of a second fixture project gets no answer drawn from the first project's events.
- The decision record is indexed, the living spec exists, and the docs gate passes.

Blocked by: T-168
Covers: R1, R2, R3, R4
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Tier: planner
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
