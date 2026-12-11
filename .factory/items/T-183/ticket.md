---
id: T-183
type: ticket
title: The replay splits defects and controls separately and keeps a multi-PR fix as a defect
parent: PRD-16
stage: done
created: 2026-12-06
updated: 2026-12-11
deps: [T-100]
priority: 3
stages:
  - {stage: ready, at: 2026-12-06T01:48Z}
  - {stage: build, at: 2026-12-06T19:20Z}
  - {stage: review, at: 2026-12-06T20:20Z}
  - {stage: qa, at: 2026-12-11T16:06Z}
  - {stage: done, at: 2026-12-11T16:06Z}
links:
  pr: "#1061"
tests:
  commit: "b1743e7fce389c4940bdb8aba7ca8df21f116013"
  by: "agranado"
  at: 2026-12-06T19:17Z
review:
  outcome: approved
  commit: "2e853197a448684d6d9b0f3063a6fb6420f24a2c"
  by: "agranado"
  at: 2026-12-11T16:05Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-11T16:05Z
---

# T-183 · The replay splits defects and controls separately and keeps a multi-PR fix as a defect

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- The operator's amendment of 2026-12-06 (D-05 decisions): T-100's demo on the kit's own history found 1 defect case in the fixed test set and 21 in all, with 64 of 90 repairing landings set aside, far short of the 30-defect target.
- (c) With no frozen split, or on `--refreeze`, `cases` splits defect cases and control cases separately by merge date: the newest third of the defect cases (rounded up) and the newest third of the control cases (rounded up) form the fixed test set, the rest the tuning set.
- (b) A repairing landing inside the fix window whose lines blame to more than one PR is no longer set aside: it makes a defect case of each PR it blames, and each such case's answer key carries a `key-also:` line naming every PR the repairing landing's lines blame to, besides its own `key-fix:` and `key:` lines. A repairing landing whose lines blame to no landed PR stays out, as now.
- R4 and R5 in `docs/specs/replay.md` are amended in place to say so, under the operator's decision; the approved R4 and R5 tests in `tests/replay.test.sh` are rewritten to the amended rule and go back to the operator for test approval before the build.
- On the kit's own history, `sh scripts/replay.kit.sh cases --refreeze` is run once, printing the old and new test set sizes, and the demo's counts (defects and controls in all and in the test set) are recorded in the diary.

## Acceptance

- Suite, at the `cases` seam on fixture repositories of merge commits: a fixture with defect and control cases of different ages puts the newest third of each kind in the test set; a fix whose lines blame to two PRs inside the window makes a defect case of each, both keys naming both PRs, and prints no `set-aside:` line; `--refreeze` re-splits by the amended rule and prints the old and new sizes; a second run writes nothing.
- The demo: `cases --refreeze` on the kit's own history, its counts in the diary.

Blocked by: T-100
Covers: R4, R5
Test-tier: R4 suite
Test-tier: R5 suite
Accept-test: R4 tests/replay.test.sh::replay/R4: a fix whose lines blame to two PRs makes a defect case of each, its key naming both
Accept-test: R5 tests/replay.test.sh::replay/R5: with no frozen split, the newest third of the defects and of the controls, each by merge date, is the test set
Tier: implementer
Confidence: medium
Label: none
Risk: low
Risk-confidence: medium
