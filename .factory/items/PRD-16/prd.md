---
id: PRD-16
type: prd
title: "The review replay: measure /review-pr on past PRs with known outcomes"
parent: D-05
stage: approved
created: 2026-12-04
updated: 2026-12-04
stages:
  - {stage: draft, at: 2026-12-04T21:03Z}
  - {stage: review, at: 2026-12-04T21:11Z}
  - {stage: approved, at: 2026-12-04T21:11Z}
approved_by: "agranado"
approved_at: 2026-12-04T21:11Z
---

# PRD-16 · The review replay: measure /review-pr on past PRs with known outcomes

## 1. Objective

Give the operator a kit-only command, the **review replay**, that runs `/review-pr`'s Axis 1 lenses and the verifier again on this repository's past pull requests whose outcome is known, and reports how many of the known defects the review finds (recall), at what cost per review, on a fixed test set, so that every later change to the harness is accepted or rejected on that number (D-05, operator, 2026-12-04).

## 2. Problem Statement

The operator changes the kit's review chain (a lens's prompt, the review worker contract, the verifier, the model a tier resolves to) and has no way to tell whether the change made the review better or worse. The trace records each review's verdict, but only 8 `merge.land` and no `merge.outcome` events exist (D-05 research.md §5, Q1, 2026-12-02), so the live record cannot judge a reviewer for months. Meanwhile the repository's own history holds the answer: 533 merged PRs, 89 of them `fix` PRs that repaired lines an earlier PR introduced. Each such earlier PR is a review that should have caught a real defect, and each PR nothing later repaired is a control. Nothing turns that history into a test the reviewer can be run against. Without it, D-05's later PRDs (gate modes, CRAP and mutation, the Rust port) would also be judged by opinion.

## 3. Solution

The operator runs one command in three steps:

- **`cases`** builds the replay's cases from git history. A **defect case** is a merged PR whose added lines a later `fix` or `revert` PR rewrote or removed, found by git blame as the outcome recorder already does. Its **answer key** is the files and lines the fix touched in that PR's diff, and the fix's subject as the defect's description. A **control case** is a merged PR nothing later repaired. Cases are split once by merge date: the older two thirds tune, and the newest third is the **fixed test set**, never tuned on (operator, 2026-12-04, Q3).
- **`run`** restores each case's reviewed commit in a throwaway worktree, runs the review worker contract and then the verifier on its diff, up to 5 times per case (operator, 2026-12-04, Q1), and keeps each report. Nothing is posted to the forge and no credential reaches the worker.
- **`report`** has a model **judge** decide which findings match each case's answer key, and prints recall at three stages (the kit review's raw findings, those the verifier confirmed, and the final set with the verifier's own findings), pass^k, the false-alarm rate on controls, and token cost per review, all on the fixed test set, beside the previous run with the verdict the Q8 rule gives.

Before any result counts, the operator labels about 20 finding-and-key pairs once, and the judge must agree on at least 90% of them; it is checked again whenever its prompt or model changes (operator, 2026-12-04, Q4).

## 4. User Stories

1. As the operator, I want cases built from the repository's own history, so that the reviewer is measured on defects this kit really shipped.
2. As the operator, I want a fixed test set that no tuning ever sees, so that an improvement on it is not an artefact of tuning.
3. As the operator, I want recall and cost per review compared with the previous run, so that I can accept or reject a harness change on numbers.
4. As the operator, I want the judge checked against my own labels before its matches count, so that a wrong judge cannot produce a convincing number.
5. As the operator, I want each case run several times, so that a reviewer that finds a defect only sometimes is told apart from one that finds it every time.
6. As the operator, I want the replay to post nothing and hold no forge credential, so that running it hundreds of times touches nothing outside my machine.

## 5. Scenarios

**UC1 — Build the cases.**
Actor: the operator. Goal: a case set on disk with answer keys and a frozen split.
1. The operator runs `sh scripts/replay.kit.sh cases` in a worktree of the kit.
2. The command walks the merge commits of the default branch, finds each `fix` or `revert` landing, and blames the lines it removed or rewrote at its first parent back to the PR that added them, inside the fix window.
3. For each such PR it writes a defect case: the PR number, the reviewed commit (the merge's second parent), the base (the merge's first parent), the merge date, and the answer key (files, line ranges, the fix PR's number and subject).
4. It writes a control case for each merged PR older than the fix window whose lines no later fix or revert touched.
5. It splits the cases by merge date, newest third to the test set, and freezes the split.
6. It prints the counts: defect cases, controls, and how many of each sit in the test set.

Extensions:
2a. A fix's removed lines blame to more than one PR: the case is set aside, and its fix PR is named on a `set-aside:` line with the reason.
5a. A split is already frozen: newly found cases join the tuning set, and the test set is unchanged unless the operator re-freezes it explicitly with `--refreeze`, which prints the old and new test set sizes.

*Accept:* on a fixture repository with one culprit PR, one fix PR that rewrites two of its lines, one ambiguous fix and one untouched PR, `cases` writes one defect case whose answer key names those two lines, one control, one `set-aside:` line, and a split whose test set holds the newest third; running it again changes nothing.

**UC2 — Validate the judge.**
Actor: the operator. Goal: a judge whose matches count.
1. The operator runs `sh scripts/replay.kit.sh judge --label`, which shows 20 finding-and-key pairs from the tuning set, one at a time, and records the operator's `match` or `no-match` for each in a labels file.
2. The operator runs `sh scripts/replay.kit.sh judge --check`.
3. The command asks the judge each pair, compares its answers with the labels, and records the agreement with the judge's prompt hash and model.
4. It prints `judge: valid 19/20` when agreement is at least 90%.

Extensions:
4a. Agreement is below 90%: it prints `judge: invalid <n>/20` and every later report prints no recall until a check passes.
4b. The judge's prompt or model differs from the last passing check: `report` prints `judge: unchecked` and no recall until `judge --check` passes again.

*Accept:* with a stub judge that answers 18 of 20 labels right, `judge --check` prints `judge: valid 18/20`; with one that answers 17 right, `judge: invalid 17/20`, and a later `report` prints no recall line.

**UC3 — Measure the baseline.**
Actor: the operator. Goal: recall and cost of today's review on the fixed test set.
1. The operator runs `sh scripts/replay.kit.sh run --trials 5 --dry-run` and reads the number of cases, trials and spawns it would make.
2. The operator runs `sh scripts/replay.kit.sh run --trials 5`.
3. For each test-set case, the command restores the reviewed commit in a throwaway worktree, stages the review worker contract with the case's diff and the PR body as the spec, and spawns the reviewer the tier resolver names; then it stages the verifier contract with the kit review's findings and spawns the verifier.
4. It stores each trial's two reports and their token usage under the run's directory, and removes the worktree.
5. The operator runs `sh scripts/replay.kit.sh report`.
6. The report prints, for the test set: recall at each of the three stages, pass^k for k = 1 to the trials run, the false-alarm rate on controls, and tokens and cost per review.

Extensions:
3a. A spawn fails with the same failure signature three times in a row: the run stops, as `/implement` does, and names the signature.
4a. A trial's spawn reports no token usage: the report counts it on a `usage-missing:` line and marks the cost partial.
6a. The judge is not valid (UC2 4a, 4b): recall lines are replaced by `judge: invalid` or `judge: unchecked`.

*Accept:* with a stub reviewer that finds the fixture's defect in 3 of 5 trials and a stub verifier that confirms every finding, `report` prints raw recall 0.6, pass^1 0.6 and pass^5 0, the stub's tokens summed per review, and the forge stub records no call.

**UC4 — Judge a harness change.**
Actor: the operator. Goal: a verdict on one change to the review chain.
1. The operator changes a lens prompt on a branch and runs `run` and `report` again.
2. The report prints this run beside the previous one on the same test set and judge, and one verdict line: `better` when recall rose at no higher cost per review or cost fell at no lower recall, `worse` when recall fell at no lower cost, and `flag` otherwise, for the operator to decide (operator, 2026-12-04, Q8).

Extensions:
2a. The previous run used a different test set or judge: the report prints `not comparable` and why, and no verdict.

*Accept:* given two stored runs on the same test set, one with recall 11/30 and one with 14/30 at the same cost, `report` prints `verdict: better`; at 12/30 and twice the cost, `verdict: flag`.

## 6. Requirements

Area: replay

R1. WHEN the operator runs `replay.kit.sh cases`, the replay SHALL write one defect case per merged PR whose added lines a later `fix` or `revert` landing inside the fix window removed or rewrote, found by git blame at that landing's first parent. [UC1 2, 3]
R2. The replay SHALL record in each defect case's answer key the files and line ranges the repairing landing touched in that PR's diff, and the repairing PR's number and subject. [UC1 3]
R3. WHEN the operator runs `cases`, the replay SHALL write one control case per merged PR older than the fix window whose lines no later `fix` or `revert` landing touched. [UC1 4]
R4. IF a repairing landing's lines blame to more than one PR, THEN the replay SHALL write no case for it and SHALL print one `set-aside:` line naming the repairing PR and the reason. [UC1 2a]
R5. WHEN `cases` runs with no frozen split, the replay SHALL place the newest third of cases by merge date in the test set and the rest in the tuning set, and SHALL freeze that split. [UC1 5]
R6. WHILE a split is frozen, the replay SHALL add newly found cases to the tuning set and SHALL leave the test set unchanged unless the operator passes `--refreeze`. [UC1 5a]
R7. WHEN `cases` runs twice on an unchanged history, the replay SHALL write nothing the second time. [UC1 Accept]
R8. WHEN the operator runs `replay.kit.sh run`, the replay SHALL review each test-set case at its reviewed commit against its base in a throwaway worktree, and SHALL remove the worktree after the case. [UC3 3, 4]
R9. The replay SHALL stage for each trial the same review worker contract `/review-pr`'s dispatched review uses, the case's diff, and the PR body as the spec, and then the verifier contract with that trial's kit findings. [UC3 3]
R10. The replay SHALL run between 1 and 5 trials per case, as `--trials` names, and SHALL refuse a value outside that range with exit 2. [UC3 2]
R11. The replay SHALL post nothing to the forge and SHALL hand no forge credential to a reviewer, verifier or judge. [UC3 Accept]
R12. WHEN `run` is given `--dry-run`, the replay SHALL print the number of cases, trials and spawns it would make and SHALL spawn nothing. [UC3 1]
R13. IF a spawn fails with the same failure signature three times in a row, THEN the replay SHALL stop the run and print the signature. [UC3 3a]
R14. WHEN the operator runs `replay.kit.sh judge --check`, the replay SHALL ask the judge every labelled pair and SHALL record the agreement with the judge's prompt hash and model. [UC2 3]
R15. IF the judge agrees with fewer than 90% of the labels, THEN the replay SHALL print `judge: invalid <agreed>/<labelled>` and `report` SHALL print no recall. [UC2 4a]
R16. IF the judge's prompt hash or model differs from the last passing check, THEN `report` SHALL print `judge: unchecked` and no recall. [UC2 4b]
R17. The replay SHALL pass a finding and an answer key to the judge as state, never spliced into the judge's question. [UC2 3]
R18. WHEN the operator runs `report` with a valid judge, the replay SHALL print recall on the test set at three stages: the kit review's findings, those the verifier confirmed, and those plus the verifier's own findings. [UC3 6]
R19. The replay SHALL print pass^k for each k from 1 to the number of trials run, where a case passes k when the judge matched its defect in each of its first k trials. [UC3 6]
R20. The replay SHALL print the share of control-case trials that raised a CRITICAL or HIGH finding as the false-alarm rate. [UC3 6]
R21. The replay SHALL print tokens and cost per review from each spawn's reported usage priced by the trace policy's price table. [UC3 6]
R22. IF a trial's spawn reported no usage, THEN the replay SHALL count it on a `usage-missing:` line and SHALL mark the cost partial. [UC3 4a]
R23. WHEN a previous run exists on the same test set and judge, `report` SHALL print one verdict: `better` when recall rose and cost per review did not, or cost fell and recall did not; `worse` when recall fell and cost did not fall; and `flag` otherwise. [UC4 2]
R24. IF the previous run used a different test set or judge, THEN `report` SHALL print `not comparable` with the reason and no verdict. [UC4 2a]
R25. The replay SHALL be kit-only: bootstrap SHALL strip it, and no file a consumer receives SHALL name it. [UC3]

## 7. Implementation Decisions

- **Kit-only, in sh.** The replay is `scripts/replay.kit.sh` with its suites, listed in bootstrap's kit-only set like `mutation.kit.sh`. It is written in POSIX sh and git, because the Rust program (D-05 PRD 2) does not exist yet; D-05's port rule moves it to Rust later (operator, 2026-12-04, Q10).
- **The case builder reuses the outcome recorder's method, not its input.** It blames a repairing landing's removed and rewritten lines at its first parent, as `trace.sh outcomes` does, but reads landings from git history (merge commits and their Conventional Commit subjects) rather than from `merge.land` events, which hold only 8 landings. The fix window is the trace policy's `TRACE_FIX_WINDOW_DAYS`, so "fixed" means the same thing in both.
- **Cases and runs are files outside the trace.** Cases, the frozen split, the labels file, judge checks and run results live under a gitignored `.replay/` at the root checkout, like `.retro/`. The replay records no trace event in this PRD: the trace is moving to the central service (D-05 PRDs 7 to 10), and the replay's own files are its record.
- **The reviewer under test is the dispatched review.** Each trial uses the review worker contract (`.agents/prompts/review-worker.md`) and the verifier contract exactly as the skill dispatcher stages them, and the models the tier resolver names, so that a change to a contract, a lens or the policy is what the replay measures. Reports are checked with the broker's report validation, without posting.
- **The judge is a `judge`-domain spawn of the rank-or-verify shape.** It receives a finding and an answer key as state and answers `match` or `no-match` with a probability; a finding outside the key's files is `no-match` without a spawn. The kit's tier policy gains its `judge` mapping in this PRD.
- **Stages are defined on the verifier's per-finding verdicts.** Stage 2 keeps the kit findings the verifier marked confirmed; stage 3 adds the verifier's own `V-` findings.

## 8. Testing Decisions

A good test here drives `replay.kit.sh` through its arguments, files, standard output and exit status, never its internals. The seams, confirmed by the operator on 2026-12-04:

1. **`cases` on a fixture repository.** A suite builds a small git repository with merge commits: a culprit PR, a later `fix` PR rewriting two of its lines, an ambiguous fix, and an untouched old PR. It asserts the answer key, the control, the `set-aside:` line, the date split and its freezing, and that a second run writes nothing.
2. **`run` with stub spawns.** The reviewer and verifier are stub commands chosen through the same policy indirection `tests/agent-dispatch.test.sh` uses. The suite asserts the throwaway worktree is created and removed, the trial count and its bounds, the staged contract and diff, the dry-run count, the stop on three identical failures, and that a forge stub records no call.
3. **The judge with a stub.** A stub judge with a fixed answer table drives `judge --check` to valid at 18/20 and invalid at 17/20, and a changed prompt hash to `unchecked`.
4. **`report` on stored results.** Hand-written run directories drive the three recall stages, pass^k, the false-alarm rate, cost with and without missing usage, and each verdict line, including `not comparable`.

Prior art: `tests/outcome-recorder.test.sh` (blame fixtures), `tests/mutation-kit.test.sh` (a throwaway worktree), `tests/agent-dispatch.test.sh` and `tests/forge-broker.test.sh` (stub workers, no network), `tests/lib.sh` for the harness. Every requirement is named by at least one suite. No suite makes a real model call: a real run is a manual demo, recorded in the diary as the baseline.

## 9. Alternatives Considered

- **Replay `/implement` or the whole chain first.** Lost to `/review-pr` first: the only measured precedents replay a reviewer (S-14, S-7), and the 89 fix PRs map directly onto review cases (operator, 2026-12-04, Q2).
- **A random tuning/test split.** Lost to the date split: a later fix would leak into earlier tuning (operator, 2026-12-04, Q3).
- **Matching findings to the key by file and line only, with no judge.** Kept only as the pre-filter: a finding at the right line can name a different defect, and one a few lines off can name the right one.
- **An unvalidated judge.** Rejected: a judge carries the flaws of what it judges (D-02 research S-26), so its matches count only after the label check (operator, 2026-12-04, Q4).

## 10. Out of Scope

- The verification stamp on each commit: D-05 PRD 4. *later*, reopened by that PRD.
- Replaying `/implement` or the whole chain: *later*, reopened once the review replay has a baseline.
- Reading cases from the central trace across projects: *later*, reopened by D-05 PRDs 8 and 10.
- Changing any reviewer, lens or contract to raise recall: *never* in this PRD; each such change is its own ticket, judged by the replay.
- Gating a merge or a gate promotion on the replay's verdict: *later*, reopened by D-05 PRD 4's promotion to enforce.

## 11. Open Issues

- **Enough usable cases (D-05 H1).** The problem: the 89 fix PRs may yield fewer than 30 defect cases in the test set once blame is ambiguous or outside the fix window. The options: widen the fix window for cases only, add hand-built cases, or accept a smaller test set with its confidence stated. The next step: the first ticket builds the cases on the real history and reports the counts before any later ticket is cut further.
- **Where a dispatched spawn's token usage comes from.** The problem: a worker run through the agent dispatcher returns its stdout only, and its usage may not be reported. The options: read usage from the agent harness's own output, from the trace's spawn records, or count it missing. The next step: a `planner` ticket reads the spend spec and the dispatcher and settles it before the run ticket.

## 12. Further Notes

- Depends on nothing in D-05; it is D-05's first PRD (brief.md `## PRDs`, item 1). PRDs 2 to 10 are judged by its verdict.
- Prior art in the kit: the outcome recorder (`trace.sh outcomes`), the skill dispatcher's review staging, the broker's report validation, the verifier (PRD-13), `mutation.kit.sh`'s throwaway worktree.
- Evidence: S-14 (the review replay with per-stage recall), S-7 (sashiko), S-33, S-53 (holdouts), S-31 (D-05 research.md §2 and §4).
- Ids: the area `replay` has no living spec, and no PRD not yet `done` uses `Area: replay`, so the ids are plain `R1` to `R25`. The first ticket that covers one creates `docs/specs/replay.md`, keeping these numbers.
