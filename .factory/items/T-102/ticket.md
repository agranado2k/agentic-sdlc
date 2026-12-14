---
id: T-102
type: ticket
title: The replay runs the review and the verifier on each case, posting nothing
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-14
deps: [T-100, T-101, T-183]
priority: 3
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-14T16:51Z}
  - {stage: review, at: 2026-12-14T16:51Z}
  - {stage: qa, at: 2026-12-14T16:51Z}
  - {stage: done, at: 2026-12-14T16:51Z}
tests:
  commit: "439d60a300399dcbbf14517b57e099a61f1cd303"
  by: "agranado"
  at: 2026-12-11T22:41Z
links:
  pr: "#1068"
review:
  outcome: approved
  commit: "235e259300e43e8ecccee5ddedb498a44cf516d1"
  by: "agranado"
  at: 2026-12-14T16:51Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-14T16:51Z
---

# T-102 · The replay runs the review and the verifier on each case, posting nothing

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- The replay gains `run --trials <1..5>`: for each fixed-test-set case it restores the reviewed commit against its base in a throwaway worktree, stages the review worker contract with the case's diff and the PR body as the spec exactly as the dispatched review stages them, spawns the reviewer the tier resolver names, then stages the verifier contract with that trial's kit findings and spawns the verifier.
- Each trial's two reports, checked with the broker's report validation without posting, and the trial's usage in the shape the usage decision settled, are stored under the run's directory; the worktree is removed after the case.
- `--set tuning` runs the tuning cases instead, so the judge's labelling has findings to show; the default is `--set test` (operator's amendment at the quiz, 2026-12-04, widening R8 for the judge's labels).
- `--trials` outside 1 to 5 is exit 2. `--dry-run` prints the cases, trials and spawns it would make and spawns nothing.
- Nothing is posted to the forge, and no forge credential reaches a reviewer or verifier.
- A spawn failing with the same failure signature three times in a row stops the run and prints the signature.

## Acceptance

- Suite, at the `run` seam with stub reviewer and verifier commands chosen through the same policy indirection the agent dispatcher's suite uses: the worktree is created and removed, 3 trials store 6 reports, `--trials 0` and `--trials 6` exit 2, `--dry-run` spawns nothing and prints the count, three identical stub failures stop the run naming the signature, and a forge stub records no call, and `--set tuning` runs only the tuning cases.

Blocked by: T-100, T-101, T-183
Covers: R8, R9, R10, R11, R12, R13
Test-tier: R8 suite
Test-tier: R9 suite
Test-tier: R10 suite
Test-tier: R11 suite
Test-tier: R12 suite
Test-tier: R13 suite
Accept-test: R8 tests/replay-run.test.sh::replay/R8: run reviews each test-set case at its reviewed commit in a throwaway worktree, removed after the case
Accept-test: R8 tests/replay-run.test.sh::replay/R8: --set tuning runs the tuning cases, and only them
Accept-test: R10 tests/replay-run.test.sh::replay/R10: --trials runs that many trials per case, from 1 to 5, and refuses 0 and 6 with exit 2
Accept-test: R9 tests/replay-run.test.sh::replay/R9: each trial stages the review worker contract, the case's diff and the PR body, then the verifier contract with that trial's kit findings
Accept-test: R11 tests/replay-run.test.sh::replay/R11: the run posts nothing to the forge and hands no forge credential to a reviewer or verifier
Accept-test: R12 tests/replay-run.test.sh::replay/R12: --dry-run prints the cases, trials and spawns it would make, and spawns nothing
Accept-test: R13 tests/replay-run.test.sh::replay/R13: three spawns failing with the same signature in a row stop the run, which prints the signature
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: high security
Risk-confidence: medium
