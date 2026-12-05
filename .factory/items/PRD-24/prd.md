---
id: PRD-24
type: prd
title: "Narrow questions: the kit tools ask the central trace"
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:46Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:52Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:52Z
---

# PRD-24 · Narrow questions: the kit tools ask the central trace

## 1. Objective

Let every kit tool that reads the trace today (the risk rule, the ruling recorder, the lane and the landing script's checks, the outcome recorder, and the gates and budgets of PRD-19 and PRD-21) get its answer from the central trace through a closed set of narrow questions that carry ids and return only closed tokens, digits and ids, with a local copy of answers that expires, so that a consumer project can switch its local trace off without losing a feature, and an outage never blocks work nor lets the lane land on stale evidence (D-05, operator, 2026-12-03 to 2026-12-05).

## 2. Problem Statement

PRD-23 sends every event to the central trace and ships a switch that turns the local store off, set to `keep`. It cannot be switched off yet: several of the kit's tools read the local trace to do their job.

- **The risk rule** reads each review area's earned record, the latest review verdict at a PR's head and its own earlier verdicts.
- **The ruling recorder** reads the verdicts and rulings at a PR's head.
- **The lane and the landing script's checks** read whether a PR or ticket has a landing, an open, an iteration at its head or an escape, and the open escapes; **the outcome recorder** reads the landings to judge.
- **The gates and budgets added by PRD-19 and PRD-21** read a gate's recent blocks on a branch, whether a suite passed on a tree, and a run's retries and usage.

The operator decided that a project reads nothing back from the central trace but narrow answers: the service answers a question such as "is this review area earned?" and never returns raw events (2026-12-03). While the service is unreachable nothing blocks, and the lane reads a kept answer younger than a window, an older one reading as `high` (Q7, Q7b).

## 3. Solution

- **A closed set of ten questions.** `earned-record`, `verdict-at-head`, `rulings-at-head`, `landing-state` (for a PR or a ticket), `open-escapes`, `landed` (which of these ids have a landing), `gate-blocks`, `suite-passed`, `run-retries` and `run-usage`. Each has a name, typed arguments and a typed answer of closed tokens, digits and ids only. The service refuses any other question. A new question is a reviewed change to the client-to-server contract.
- **Ids, never values.** The client hashes each private value with the project key before asking (PRD-22), and turns the ids in an answer back into values with its map. The outcome recorder, for example, hashes the merged PR numbers the forge lists and asks `landed` which of them have a landing.
- **Read your own writes.** An answer is the service's answer combined with the matching events still in this installation's outbox, so an event emitted a moment ago is never missing.
- **A local copy of answers that expires.** Each answer is kept locally with its time. While the service is unreachable, a kept answer younger than the policy's window, 24 hours as shipped, is used.
- **No answer, no block, no blind landing** (operator, 2026-12-05). With the service unreachable and no kept answer young enough, the risk rule reads `high`, so the lane holds; and each gate judges that one check as in `observe`: it lets the change through and records the reason `unanswered`.
- **The tools switch to questions.** Each reader above asks its question instead of reading the local trace, and its existing suite passes with the local store `off`.
- **The local store goes off.** This PRD's release ships the switch `off` for consumers. The kit keeps `keep` until PRD 10 moves `/retro` to the service.

## 4. User Stories

1. As a consumer project, I want my risk rule, ruling recorder, lane and gates to keep working with no local trace, so that the central trace costs me no feature.
2. As a project's developer, I want questions to carry only ids, so that nothing private leaves my machine when a tool asks.
3. As a project's developer, I want an outage never to stop my work, so that the service is never a single point of failure for me.
4. As the operator, I want the lane never to land on evidence older than the window, so that an outage cannot make a risky PR look safe.
5. As an implementing agent, I want an event I have just emitted to count in the next answer, so that a check never misses my own last step.

## 5. Scenarios

**UC1 — The risk rule asks for the earned record.**
Actor: `/pr-iterate`'s lane step on PR #61, in a consumer project with the local store `off`. Goal: the risk verdict.
1. The risk rule hashes the review areas the diff touches; areas are closed tokens and are sent as they are.
2. It asks `earned-record` and gets, per area, the digits of its 20 most recent settled landings.
3. It hashes PR #61 and its head, asks `verdict-at-head` and `rulings-at-head`, and gets the outcomes and counts.
4. It prints `effective: low`, as it would have from the local trace, and keeps each answer with its time.

Extensions:
2a. The service is unreachable and the kept `earned-record` is 3 hours old: the rule uses it.
2b. The service is unreachable and the kept answer is 30 hours old, or there is none: the rule reads `high unclear`, and the lane holds.

*Accept:* with the local store `off`, the risk rule's existing suite passes answered by the service; with the service down, a kept answer inside the window is used and one outside it gives `high`.

**UC2 — The outcome recorder asks which PRs landed.**
Actor: the lane, running the outcome recorder. Goal: the post-merge outcomes recorded.
1. The recorder lists the merged PRs at the forge and hashes each number.
2. It asks `landed` with those ids and gets back the ids that have a landing, each with its merge commit's id.
3. It turns the ids back into PR numbers and commits through its map and its own hashes, judges reverts and fixes with git as today, and emits `merge.outcome` events.

Extensions:
2a. A landing was recorded by another developer: its id matches, because the project key is shared (PRD-22).

*Accept:* with the local store `off`, the outcome recorder records the same outcomes its existing suite expects, and the requests it sends hold no private value.

**UC3 — A gate counts its blocks during an outage.**
Actor: the commit gate in `enforce`, on branch `feat/foo`. Goal: the commit judged, and never blocked by the outage.
1. The service is unreachable, and no kept `gate-blocks` answer for the gate and branch is younger than the window.
2. The gate cannot count its blocks, nor check a `suite` claim with `suite-passed`.
3. It judges the stamp check as in `observe`: the commit passes, and a `gate.observe` with the reason `unanswered` goes to the outbox.

Extensions:
1a. A kept answer is 1 hour old: the gate uses it and judges as `enforce`.
3a. A check that needs no answer, such as a missing stamp, is still judged as `enforce`.

*Accept:* with the service down and nothing kept, no commit is refused on a check that needs an answer, and each such check records `unanswered`.

**UC4 — An agent's own event counts at once.**
Actor: an implementing agent. Goal: its fresh `suite.run` backs its commit.
1. The agent runs `agentic-sdlc suite`, which records `suite.run outcome=pass` for the tree; the event is still in the outbox.
2. It commits with `Verified-by: suite`. The commit gate asks `suite-passed` for the tree.
3. The answer combines the service's `no` with the outbox's `pass`, and reads `yes`.

*Accept:* an event in the outbox, not yet delivered, is counted in the next answer to a question it matches.

## 6. Requirements

Area: narrow-questions

R1. The service SHALL answer exactly ten questions: `earned-record`, `verdict-at-head`, `rulings-at-head`, `landing-state`, `open-escapes`, `landed`, `gate-blocks`, `suite-passed`, `run-retries` and `run-usage`. [UC1 2, 3; UC2 2; UC3 2; UC4 2]
R2. IF a question is not in the set, or its arguments do not match its types, THEN the service SHALL refuse it and answer nothing. [UC1 2]
R3. Every answer SHALL hold only closed tokens, digits and ids, and never an event. [UC1 2]
R4. The service SHALL answer a question only about its token's project. [UC1 2]
R5. The client SHALL replace each private value in a question with its keyed id before sending it. [UC1 3; UC2 1]
R6. The client SHALL turn the ids in an answer back into values through its id map, or by matching ids it hashed for the question. [UC2 3]
R7. An answer SHALL combine the service's answer with the matching events in this installation's outbox. [UC4 3]
R8. WHEN the client receives an answer, it SHALL keep it locally with the time it was received. [UC1 4]
R9. WHILE the service is unreachable, the client SHALL use a kept answer younger than the policy's window, 24 hours as shipped. [UC1 2a; UC3 1a]
R10. IF the service is unreachable and no kept answer is younger than the window, THEN the risk rule SHALL read `high unclear`. [UC1 2b]
R11. IF the service is unreachable and no kept answer is younger than the window, THEN a gate SHALL judge the check that needs the answer as in `observe` and record the reason `unanswered`. [UC3 3]
R12. A gate SHALL judge a check that needs no answer in its own mode, whatever the service's state. [UC3 3a]
R13. The risk rule SHALL get the earned record, the verdict at the head and its earlier verdicts by asking, and its existing suite SHALL pass with the local store `off`. [UC1 Accept]
R14. The ruling recorder SHALL get the verdicts and rulings at the head by asking, and its existing suite SHALL pass with the local store `off`. [UC1 3]
R15. The lane's checks SHALL get a PR's or ticket's landing, open, iteration and escape state and the open escapes by asking, and their existing suites SHALL pass with the local store `off`. [UC1 Accept]
R16. The outcome recorder SHALL find landed PRs by asking `landed` with the ids of the merged PRs the forge lists, and its existing suite SHALL pass with the local store `off`. [UC2 Accept]
R17. The gates and budgets of PRD-19 and PRD-21 SHALL get block counts, suite results, retry counts and usage by asking. [UC3 2; UC4 2]
R18. This PRD's release SHALL ship the local store switch `off` for consumers, and the kit SHALL keep `keep`. [UC1 1]

## 7. Implementation Decisions

- **The question set is the contract.** It is written into the client-to-server contract of PRD-23, which is what lets the server move to its own repository unchanged. Each answer's shape is closed, so no free text from the store reaches a project.
- **Ids carry the private side.** Questions are asked in ids under the project key (PRD-22); the service never sees a value, and a project never sees an event. A question that would need a value the client cannot hash is a missing question, not a free-text one.
- **The outage rule** (operator, 2026-12-05): a kept answer inside the window is trusted; outside it, the risk rule reads `high` and a gate judges that check as in `observe` with `unanswered`. This keeps Q7 (nothing blocks) and Q7b (the lane never lands on stale evidence) together.
- **One record amends the trace readers' records.** A new decision record amends ADR-0045 (the risk rule's route to the trace: now the narrow questions, with the kept-answer window, and an unanswered read `high`), and in the same record ADR-0036 (the earned record's readers), ADR-0047 and ADR-0049 (the lane's reads) and ADR-0048 (the ruling recorder's). It is written with this PRD's first ticket (Q7b).
- **Kept answers are verdicts, not events**, so keeping them is consistent with "no trace on the local machine" (Q7b).
- **Port first.** The risk rule, ruling recorder, lane checks and outcome recorder are ported to the Rust program before they switch to questions, if PRD-18 has not ported them yet (D-05's port rule).

## 8. Testing Decisions

- **External behaviour only**, against the local server of PRD-23.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *The question contract:* each question's answer on a fixture project holds only closed tokens, digits and ids; a question outside the set is refused.
  2. *Ids only:* every request the client sends during the suites is searched for a fixture list of private values, and none is found.
  3. *The tools on questions:* the existing suites of the risk rule, the ruling recorder, the lane and the outcome recorder pass with the local store `off`.
  4. *Read your own writes:* an outbox event not yet delivered counts in the next answer.
  5. *Outage:* a kept answer inside the window is used; outside it, the risk rule gives `high` and the gates `unanswered`, and no commit is refused.
  6. *The switch:* a consumer bootstrapped after this release has the local store `off`; the kit keeps `keep`.
- **Numbers:** the window at its boundary (just under 24 hours used, just over not), exactly ten questions.

## 9. Alternatives Considered

- **A local read-only copy of the trace for projects** (2026-12-03, option c). Lost: the operator chose narrow questions.
- **Trace-reading features only in projects the owners run** (2026-12-03, option b). Lost: consumers would lose the risk rule and the lane.
- **Gates in `enforce` block when they cannot get an answer** (option b, 2026-12-05). Lost: an outage would stop commits, against Q7.
- **An unanswered question fails closed everywhere** (the session's first Q7 recommendation). Lost: nothing blocks (operator, 2026-12-04); only the lane holds.

## 10. Out of Scope

- `/retro` over the central store: PRD 10. *Later*, next.
- Switching the kit's own local store off: with PRD 10. *Later*.
- Questions beyond the ten: *later*, each a reviewed change to the contract when a new reader needs one.

## 11. Further Notes

- Depends on PRD-23 (D-05 PRD 8) for the service, the client, the outbox and the switch, and on PRD-22 for the ids. Its questions serve PRD-19's and PRD-21's readers; if this PRD lands first, those PRDs ask from the start.
- D-05 decisions.md: 2026-12-03 (narrow questions, option a), Q7, Q7b (the kept answers and their window, amending ADR-0045), 2026-12-05 (the outage rule, option a).
- The session found more readers than D-05 named: the outcome recorder and the readers PRD-19 and PRD-21 add.
- Ids: the area `narrow-questions` has no living spec, and no PRD not yet `done` uses `Area: narrow-questions`, so the ids are plain `R1` to `R18`. The first ticket that covers one creates `docs/specs/narrow-questions.md`, keeping these numbers.
