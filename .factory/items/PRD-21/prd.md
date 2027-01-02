---
id: PRD-21
type: prd
title: Run reliability and cost
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:30Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-21 · Run reliability and cost

## 1. Objective

Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## 2. Problem Statement

The kit's runs fail in ways the operator cannot see, and its cost figures can understate.

- **A retry can repeat a side effect.** When a push, a PR opening, a posted review or a merge fails partway, the caller cannot tell whether the forge acted. Retrying may post a review twice or open a second PR. The field's answer is an idempotency key and a check before the retry (S-15, S-41).
- **Retries multiply.** Several layers retry on their own; four attempts at three layers is 64 (S-42). The kit's only bound is the stop on a third identical failure, and the operator asked for at most 5 retries, then a stop and a raised issue (operator, 2026-12-02).
- **A spawn does not say which skill text it ran.** Skills are edited in place, and a spawn line names the skill only, so neither `/retro` nor the review replay (PRD-16) can tell a result from before an edit from one after it (S-15, S-23).
- **Missing usage reads as zero.** `session.usage outcome=fail` events exist today, and a cost total over them is smaller than the real cost. Missing usage is unknown, not zero (S-19, S-20).
- **Nothing bounds a run.** The session cap bounds how many tickets run at once, not what one run spends in tokens or time (S-15).
- **An agent can stop early.** A run can end before its task contract's endpoint, with no PR open or no review requested, and nothing notices until the operator looks (S-38).

## 3. Solution

- **Check before retrying.** Every outward action (a push, a PR opened, a review or comment posted, a merge) carries an idempotency key: the run id and the step. Before a retry, the caller looks the action up where it would have landed, by its key at the forge or by its commit at the remote, and reuses the found result when the action already happened.
- **One retry layer, a budget of 5.** Only the outermost caller retries. A run has at most 5 retries in all; the sixth request stops the run and files one inbox item naming the run and the failures. The stop on the third identical failure stays as it is (D-05 decisions.md, Q1).
- **A skill hash on each spawn.** The spawn guard computes a hash of the spawned skill's files and records it on the spawn event. The session never writes it, so it cannot be stale.
- **Missing usage counted.** The trace's cost summary counts spawns and sessions with no usage, and prints `unknown (<n> missing)` instead of a total when more than 5% of the window's spawns and sessions are missing it.
- **Per-run budgets.** A policy sets a token and a wall-clock budget per tier. A `run-budget` gate on PRD-19's modes, starting in `observe`, records a run over its budget and, in `enforce`, refuses its further tool calls.
- **A completion gate.** A new stop hook checks the task contract's endpoint (`reviewed-pr`, `tickets`, `artifact`, `local-worktree`) when an agent stops. A stop before it is recorded in `observe` and blocked in `enforce`, with PRD-19's two-block escape.
- **Measured by the replay.** The replay (PRD-16) measures this PRD's effect on cost per review; a change that raises cost at the same recall is reported `worse`.

## 4. User Stories

1. As the operator, I want a failed outward action checked before it is retried, so that no review is posted twice and no second PR is opened.
2. As the operator, I want a run's retries bounded and the run stopped with an issue raised past the bound, so that a failing run cannot spend without limit.
3. As the operator running `/retro` or the replay, I want each spawn to name the exact skill text it ran, so that I can compare results before and after a skill edit.
4. As the operator, I want a cost figure to say when usage is missing, so that I never trust a total that is too low.
5. As the operator, I want a token and time budget per run, observed before it is enforced, so that one run cannot spend a day's budget.
6. As the operator, I want an agent that stops before its endpoint to be caught, so that unfinished work does not look finished.

## 5. Scenarios

**UC1 — A review post fails after the forge acted.**
Actor: the broker, posting a dispatched review on PR #1050. Goal: one review on the PR.
1. The broker posts the review with the key `<run>:review-post`. The forge stores it, but the connection drops and the broker sees a failure.
2. The broker's caller retries. Before posting, the broker looks the key up at the forge and finds the review already there.
3. It records the found review's URL as the result and posts nothing.

Extensions:
2a. The key is not found: the broker posts once, as on a first attempt.
2b. The forge cannot be reached for the lookup: the broker posts nothing and fails with `unknown-outcome`, which counts as a retry of the run.

*Accept:* with a fake forge that stores and then fails, a retried post leaves exactly one review on the PR, and the trace records its URL once.

**UC2 — A run spends its retry budget.**
Actor: an `/implement` run. Goal: the run stops and the operator is told.
1. The run retries a failing push, a failing PR opening and three failing review posts: 5 retries.
2. The run asks for a sixth retry. It is refused.
3. The run stops with the outcome `retry-budget`, and one inbox item names the run and its five retries.

Extensions:
1a. Three identical failures in a row: the existing stop on a repeated failure ends the run first, as today.

*Accept:* the sixth retry in a run is refused, the run ends `retry-budget`, and exactly one inbox item is filed for it.

**UC3 — A spawn records its skill hash.**
Actor: the spawn guard, on a spawn of `/review-pr`. Goal: the spawn event names the skill text.
1. A session spawns a reviewer with `Trace-Spawn: tier=reviewer domain=none skill=review-pr ticket=T-102`.
2. The guard hashes the files of the `review-pr` skill and records the hash on the spawn event.
3. The operator edits the skill; the next spawn records a different hash.

Extensions:
2a. The skill names no skill directory in the repository: the guard records the hash `none`.

*Accept:* the same skill files give the same hash, an edit to any of them changes it, and the hash is on the spawn event.

**UC4 — A cost summary with missing usage.**
Actor: the operator running the trace's cost summary for the past week. Goal: a cost figure they can trust, or a warning.
1. The week holds 200 spawns and sessions; 14 have no usage.
2. The summary prints `cost: unknown (14 missing)` instead of a total.

Extensions:
1a. 6 of 200 are missing (3%): the summary prints the total and `6 missing`.

*Accept:* above 5% missing the summary prints `unknown (<n> missing)` and no total; at or below it prints the total and the count.

**UC5 — A run goes over its budget.**
Actor: an implementer-tier run. Goal: the overrun recorded, and refused once enforced.
1. The budget policy gives the implementer tier 2,000,000 tokens and 3 hours.
2. The run passes 2,000,000 tokens.
3. With `run-budget=observe`, its next tool call goes through, and one `gate.observe` with the reason `tokens` is recorded.

Extensions:
3a. With `enforce`: the tool call is refused and a `gate.block` recorded; PRD-19's escape applies.
2a. The run's usage is missing: the gate cannot judge, records the reason `unknown`, and in `enforce` blocks.

*Accept:* a run over either budget is recorded once in `observe` and refused in `enforce`, and a run whose usage is missing is never judged under budget.

**UC6 — An agent stops before its endpoint.**
Actor: an `/implement` run whose task contract's endpoint is `reviewed-pr`. Goal: the stop caught.
1. The agent stops with commits pushed but no PR open.
2. The stop hook finds the endpoint unmet.
3. With `completion=observe`, the stop goes through and one `gate.observe` with the reason `reviewed-pr` is recorded.

Extensions:
3a. With `enforce`: the stop is blocked, and the agent is told the endpoint it has not reached; after two blocks the third stop goes through with `gate.escape`.
2a. No task contract is open: the hook records nothing and lets the stop through.

*Accept:* a stop before the endpoint is recorded in `observe`; in `enforce` it is blocked twice and let through on the third with `gate.escape`; a stop with the endpoint met, or with no contract, records nothing.

## 6. Requirements

Area: reliability

R1. Each outward action the kit's tools take (a push, a PR opened, a review or comment posted, a merge) SHALL carry an idempotency key made of the run id and the step. [UC1 1]
R2. WHEN an outward action is retried, the tool SHALL look the action up where it would have landed, by its key at the forge or by its commit at the remote, before acting, and SHALL reuse the found result without acting again. [UC1 2, 3]
R3. IF the key is not found, THEN the tool SHALL act once, as on a first attempt. [UC1 2a]
R4. IF the lookup cannot reach the forge, THEN the tool SHALL not act, and SHALL fail with the outcome `unknown-outcome`. [UC1 2b]
R5. Only the outermost caller of an outward action SHALL retry it; the tools it calls SHALL not retry on their own. [UC2 1]
R6. A run SHALL be allowed at most 5 retries in all. [UC2 1]
R7. WHEN a run asks for a sixth retry, the kit SHALL refuse it, end the run with the outcome `retry-budget`, and file one inbox item naming the run and its retries. [UC2 2, 3]
R8. The stop on the third identical failure SHALL keep its behaviour. [UC2 1a]
R9. WHEN the spawn guard admits a spawn, it SHALL record on the spawn event a hash of the named skill's files. [UC3 2]
R10. The skill hash SHALL be the same for the same files and SHALL change when any of them changes. [UC3 3]
R11. IF the named skill has no directory in the repository, THEN the spawn guard SHALL record the hash `none`. [UC3 2a]
R12. The trace's cost summary SHALL count the spawns and sessions in its window that have no usage. [UC4 1]
R13. IF more than 5% of the window's spawns and sessions have no usage, THEN the cost summary SHALL print `unknown (<n> missing)` and no total. [UC4 2]
R14. WHILE 5% or fewer have no usage, the cost summary SHALL print the total and the count missing. [UC4 1a]
R15. The kit SHALL keep a budget policy giving each tier a token budget and a wall-clock budget per run. [UC5 1]
R16. The `run-budget` gate SHALL judge a run blocked when it is over either budget, and SHALL start in `observe` in the shipped gates policy. [UC5 2, 3, 3a]
R17. IF a run's usage is missing, THEN the `run-budget` gate SHALL judge it with the reason `unknown`, never as under budget. [UC5 2a]
R18. WHEN an agent stops with a task contract open, the completion gate SHALL check the contract's endpoint, and SHALL judge the stop blocked when the endpoint is not met. [UC6 1, 2]
R19. The completion gate SHALL start in `observe` in the shipped gates policy, and SHALL run on PRD-19's modes and escape. [UC6 3, 3a]
R20. IF no task contract is open, THEN the completion gate SHALL let the stop through and record nothing. [UC6 2a]
R21. WHEN this PRD changes an sh tool, that tool SHALL first be ported to the Rust program with its existing suites passing unchanged. [UC1 1]

## 7. Implementation Decisions

- **The key is the run id and the step, and the forge is the source of truth.** The trace records what the tool believes happened; the forge records what did. The lookup looks the action up where it would have landed, by its key at the forge or by its commit at the remote, and a result found there wins. A review or comment carries its key in its hidden marker, the way the broker's marker already names its kind.
- **One retry layer.** The layer that retries is the skill's loop (`/implement`, `/pr-iterate`), never a script it calls. A script that retries today drops its own loop in the ticket that ports it.
- **The retry budget is per run, 5 in all** (operator, 2026-12-02), counted from the trace's retry events for the run, so a resumed session keeps its count. It is a hard bound, not a gate with modes: it was decided, not observed.
- **The skill hash is computed by the spawn guard,** over the skill directory's files in a fixed order, never by the session. The `Trace-Spawn:` line is unchanged, so no skill needs editing.
- **5% is the threshold for an unknown cost.** It is set in the trace policy, read at the base like every judging value.
- **Budgets are per tier, in a policy read at the base.** The run-budget and completion gates use PRD-19's modes and escape; a stop hook joins the adapter's hooks, wired kit-only first.
- **When an endpoint is met** (operator, 2026-12-06): `reviewed-pr`, an open pull request at the branch's `HEAD` with an Axis-1 `review.verdict` there; `tickets`, a ticket created at or after the task's recorded start (the time `scripts/task.sh` records, else the run's `run.start` in the trace), with `scripts/coverage.sh` over their parent PRD exiting 0, or exiting 3 (a PRD with no requirement lines) when at least one such ticket exists; a factory ticket's creation is read from the time of its first `stages:` entry, since `created:` holds a date only; `artifact`, the path a new `artifact|<path>` contract record names, existing after the run, non-empty and changed at or after the start; `local-worktree`, a commit past the baseline `HEAD` and a clean worktree. `provenance` is no filter, and there is no `reply` value (D-05 decisions.md, T-141 (a)).
- **Where a retry-budget stop files** (operator, 2026-12-06): a factory inbox item in a factory project, else a forge issue to the operator, else nothing filed and the stop said on stderr; the item carries the run id, so a run files once (D-05 decisions.md, T-141 (b)).
- **The landing script's re-runs are not retries** (operator, 2026-12-06): one retry layer governs retries of an operation by an agent or a tool; the landing script's single re-run of a failed post-merge workflow or a stuck job (ADR-0015, #850) is CI recovery, not a retry of the operation, so it stays the script's own, outside R5 and the 5-retry budget (D-05 decisions.md, T-141 (c)).
- **One PRD, cut slice by slice** (operator, 2026-12-05). The ports that the port-first rule requires (the spawn guard, the tool pre-guard, the trace summary, the broker, the landing script) are tickets of this PRD, each ahead of the slice that needs it; the new stop hook is written in Rust from the start.

## 8. Testing Decisions

- **External behaviour only:** exit statuses, printed lines, trace events and the fake forge's state. No test reads a tool's internals.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *Check before retrying:* a fake forge that stores an action and then reports a failure; on the retry the broker and the landing script find the key and do not act again; an unreachable forge gives `unknown-outcome`.
  2. *The retry budget:* the sixth retry in a run stops it and files one inbox item.
  3. *The skill hash:* the spawn guard records it; editing a skill file changes it; a skill with no directory gives `none`.
  4. *Missing usage:* fixture traces at 3% and 7% missing give a total and `unknown (<n> missing)`.
  5. *The run budget:* a run over its budget recorded in `observe` and refused in `enforce`; missing usage never passes.
  6. *The completion gate:* a stop before the endpoint recorded in `observe`; in `enforce` blocked twice and let through on the third with `gate.escape`; no contract, nothing recorded.
- **Prior art:** the broker's and the landing script's suites with their fake forge; the spawn guard's and the trace hooks' suites; the trace's summary sections; PRD-19's mode fixtures.
- **Numbers:** 5 retries (the sixth refused), 5% missing (5% prints the total, anything above prints unknown), the budgets at their boundaries.

## 9. Alternatives Considered

- **The 5-retry cap as replay trials only** (D-05 decisions.md, Q1, which applied it to pass^k). Kept there; this PRD adds the per-run retry budget the operator's answer also asked for, and leaves the third-identical-failure stop as Q1 decided.
- **A skill hash written by the session on the `Trace-Spawn:` line.** Lost: a session can write a stale or wrong value, and every skill would need editing; the guard computes it from the files.
- **Two PRDs, retry and hash first, then budgets and the completion gate.** Lost: the operator kept one PRD, cut slice by slice (2026-12-05).
- **Cost read as zero where usage is missing** (today). Lost: it understates cost (S-19).

## 10. Out of Scope

- A stable cached prefix and the root manual's cost: research.md §4's *measure*. *Later*, once the replay reports cost per review.
- Isolating the agent loop and its tools in separate sandboxes (S-17). *Later*, with D-02's topology record.
- Backoff with jitter between retries (S-41). *Later*, if retries are seen to collide.
- Raising the retry budget per tier. *Later*, if the replay shows 5 is too few for a tier.

## 11. Further Notes

- Depends on PRD-16 (D-05 PRD 1), which measures its effect on cost, and on PRD-19 (D-05 PRD 4) for the gate modes and escape. Follows PRD-18's port rule for the tools it changes. Runs in parallel with the other D-05 PRDs (D-05 decisions.md, Q11).
- Evidence: S-15 and S-23 (resume does not replay side effects; an agent definition is immutable), S-41 (idempotency keys), S-42 (retry at one layer, a budget, a deadline), S-19 and S-20 (missing usage is unknown), S-38 (a stop hook can block), S-44 (commits as recovery points), D-05 research.md §4.
- Ids: the area `reliability` has no living spec, and no PRD not yet `done` uses `Area: reliability`, so the ids are plain `R1` to `R21`. The first ticket that covers one creates `docs/specs/reliability.md`, keeping these numbers.
