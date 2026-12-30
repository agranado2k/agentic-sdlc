---
id: T-105
type: ticket
title: The replay reports tokens and cost per review, and a verdict against the last run
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-30
deps: [T-104, T-101]
priority: 3
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-27T15:37Z}
  - {stage: review, at: 2026-12-27T16:10Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
links:
  pr: "#1152"
tests:
  commit: "c7e752ff19f22c65803d77cef9946a3d386377b0"
  by: "agranado"
  at: 2026-12-27T14:47Z
review:
  outcome: approved
  commit: "c1931d57a216301a5898778f9afe3dee4987893d"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-105 · The replay reports tokens and cost per review, and a verdict against the last run

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- `report` adds tokens and cost per review, priced by the trace policy's price table from each trial's stored usage; a trial with no usage is counted on a `usage-missing:` line and the cost is marked partial.
- When a previous run exists on the same test set and judge, `report` prints one verdict: `better` when recall rose and cost per review did not, or cost fell and recall did not; `worse` when recall fell and cost did not fall; `flag` otherwise. A previous run on another test set or judge prints `not comparable` and why, and no verdict.
- Demo: the first real baseline, `run --trials 5` and `report` on the kit's own fixed test set, run by the operator and recorded in the diary.

## Acceptance

- Suite, at the `report` seam on stored runs: tokens and cost per review from stub usage; one trial with no usage gives a `usage-missing:` line and a partial cost; recall 11/30 then 14/30 at equal cost prints `verdict: better`; 12/30 at twice the cost prints `verdict: flag`; a lower recall at equal cost prints `verdict: worse`; a run on another test set prints `not comparable`.
- Demo: the baseline in the diary.

Blocked by: T-104, T-101
Covers: R21, R22, R23, R24
Test-tier: R21 suite
Test-tier: R22 suite
Test-tier: R23 suite
Test-tier: R24 suite
Accept-test: R21 tests/replay-cost.test.sh::replay/R21: report prints tokens and cost per review from each trial's stored usage, priced by the trace policy's table
Accept-test: R22 tests/replay-cost.test.sh::replay/R22: a trial with no usage gives a usage-missing: line and a partial cost
Accept-test: R23 tests/replay-cost.test.sh::replay/R23: against the previous run on the same test set and judge, report prints one verdict
Accept-test: R24 tests/replay-cost.test.sh::replay/R24: a previous run on another test set or judge prints not comparable and why, and no verdict
Tier: implementer
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
