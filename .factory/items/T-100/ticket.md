---
id: T-100
type: ticket
title: The replay builds its cases from git history
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-06
deps: []
priority: 3
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-06T00:13Z}
  - {stage: review, at: 2026-12-06T00:56Z}
  - {stage: qa, at: 2026-12-06T02:35Z}
  - {stage: done, at: 2026-12-06T02:36Z}
links:
  pr: "#1057"
tests:
  commit: "c6d8b47bf1b8ba339d91ab3b55f2a0aee59c0e85"
  by: "agranado"
  at: 2026-12-06T00:03Z
review:
  outcome: approved
  commit: "6ee9cac"
  by: "agranado"
  at: 2026-12-06T02:35Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-06T02:36Z
---

# T-100 · The replay builds its cases from git history

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- A new kit-only command, the review replay, gains its first step, `cases`. It walks the default branch's merge commits, finds each `fix` or `revert` landing, and blames the lines it removed or rewrote, at its first parent, back to the PR that added them, inside the trace policy's fix window.
- For each such PR it writes a defect case: the PR number, the reviewed commit (the merge's second parent), the base (the merge's first parent), the merge date, and the answer key (files, line ranges, the repairing PR's number and subject).
- It writes a control case for each merged PR older than the fix window whose lines no later fix or revert touched.
- A repairing landing whose lines blame to more than one PR gives no case and one `set-aside:` line naming it and why.
- With no frozen split, the newest third by merge date becomes the fixed test set and the split is frozen; later runs add new cases to the tuning set, and only `--refreeze` changes the test set, printing the old and new sizes.
- A second run on an unchanged history writes nothing.
- The command and its suite are kit-only: bootstrap strips them, and the case files live under a gitignored replay directory at the root checkout.
- The glossary gains the replay's terms (review replay, defect case, control case, answer key, fixed test set), and the area's living spec is created from PRD-16's numbers for the requirements this ticket delivers.
- This ticket answers PRD-16's first open issue: its demo runs `cases` on the kit's real history and records the counts in the diary, so the operator sees whether the test set holds at least 30 defect cases before the run tickets build on it.

## Acceptance

- Suite, at the `cases` seam on a fixture repository with merge commits (a culprit PR, a later fix rewriting two of its lines, an ambiguous fix, an untouched old PR): one defect case whose answer key names those two lines, one control, one `set-aside:` line, a test set of the newest third, a frozen split, `--refreeze` printing both sizes, and nothing written on a second run.
- The self-host suite still shows bootstrap stripping every kit-only file, the replay's included.
- Demo: `cases` on the kit's own history, its counts written in the diary.

Covers: R1, R2, R3, R4, R5, R6, R7, R25
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R25 suite
Accept-test: R1 tests/replay.test.sh::replay/R1: a fix landing inside the fix window makes a defect case of the PR it blames
Accept-test: R2 tests/replay.test.sh::replay/R2: the answer key names the repaired lines and the repairing PR
Accept-test: R3 tests/replay.test.sh::replay/R3: an old PR no later fix or revert touched is a control case
Accept-test: R4 tests/replay.test.sh::replay/R4: a fix whose lines blame to two PRs is set aside, naming it
Accept-test: R5 tests/replay.test.sh::replay/R5: with no frozen split, the newest third by merge date is the test set
Accept-test: R6 tests/replay.test.sh::replay/R6: a frozen split takes new cases into tuning, and only --refreeze moves the test set
Accept-test: R7 tests/replay.test.sh::replay/R7: a second run on an unchanged history writes nothing
Accept-test: R25 tests/replay.test.sh::replay/R25: bootstrap strips the replay, and no file a consumer receives names it
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: low
Risk-confidence: medium
