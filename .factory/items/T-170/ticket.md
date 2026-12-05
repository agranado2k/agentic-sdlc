---
id: T-170
type: ticket
title: The client asks a question in ids, counts its outbox, and keeps the answer for the window
parent: PRD-24
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-169]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-170 · The client asks a question in ids, counts its outbox, and keeps the answer for the window

Part of PRD-24 (Narrow questions: the kit tools ask the central trace): Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## Behaviour

- The program gains one way for a kit tool to ask a narrow question and read its answer, following the question contract.
- Before sending, the client replaces each private value in the question with its keyed id under the project key; review areas and other closed tokens are sent as they are.
- In the answer, the client turns ids back into values through its id map, or by matching the ids it hashed for this question.
- An answer combines the service's answer with the matching events still in this installation's outbox, so an event emitted a moment ago counts at once.
- Each answer is kept locally with the time it was received. The kept answers are verdicts, never events.
- While the service is unreachable, a kept answer younger than the trace policy's window, 24 hours as shipped, is used; with none, the client says the question is unanswered and the caller decides what that means.

## Acceptance

- Suite, against the local server of the central trace: every request the client sends is searched for a fixture list of private values and none is found; an answer's ids come back as the fixture's values.
- An event in the outbox, not yet delivered, counts in the next answer it matches (a `suite.run` pass the service has not seen makes `suite-passed` read yes).
- With the server stopped and an injectable clock: a kept answer just under 24 hours old is used, one just over is not, and none kept reads unanswered.

Blocked by: T-169
Covers: R5, R6, R7, R8, R9
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R9 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
