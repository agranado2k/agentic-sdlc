---
id: T-104
type: ticket
title: The replay reports recall at three stages, pass^k and false alarms
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-20
deps: [T-103]
priority: 3
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-15T20:19Z}
  - {stage: review, at: 2026-12-15T21:16Z}
  - {stage: qa, at: 2026-12-20T16:12Z}
  - {stage: done, at: 2026-12-20T16:12Z}
tests:
  commit: "87e1512fbcd42c79391f120b03f92f29519bd8d8"
  by: "agranado"
  at: 2026-12-15T19:45Z
links:
  pr: "#1095"
review:
  outcome: approved
  commit: "8e97612eff63bfa185fd56fe54352b220a44c5cc"
  by: "agranado"
  at: 2026-12-20T16:12Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-20T16:12Z
---

# T-104 · The replay reports recall at three stages, pass^k and false alarms

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- The replay gains `report`: with a valid judge it prints, for the fixed test set, recall at three stages (the kit review's findings; those the verifier confirmed; those plus the verifier's own findings), pass^k for each k from 1 to the trials run, and the false-alarm rate on controls (the share of control trials raising a CRITICAL or HIGH finding).
- With an invalid or unchecked judge, the recall lines are replaced by `judge: invalid` or `judge: unchecked`.

## Acceptance

- Suite, at the `report` seam on hand-written run directories: a stub run finding the defect in 3 of 5 trials with every finding confirmed prints raw recall 0.6, pass^1 0.6 and pass^5 0; a verifier dispute lowers stage 2 only; a verifier finding raises stage 3 only; one control with a HIGH finding in 1 of 5 trials prints a false-alarm rate of 0.2; an invalid judge prints no recall.

Blocked by: T-103
Covers: R18, R19, R20
Test-tier: R18 suite
Test-tier: R19 suite
Test-tier: R20 suite
Accept-test: R18 tests/replay-report.test.sh::replay/R18: with an unchecked or invalid judge, report prints judge: unchecked or judge: invalid and no recall
Accept-test: R18 tests/replay-report.test.sh::replay/R18: report prints recall on the test set at three stages: raw, confirmed, and with the verifier's own findings
Accept-test: R18 tests/replay-report.test.sh::replay/R18: a verifier dispute lowers the confirmed recall and leaves the raw recall
Accept-test: R18 tests/replay-report.test.sh::replay/R18: a finding of the verifier's own raises the recall with the verifier's findings alone
Accept-test: R19 tests/replay-report.test.sh::replay/R19: report prints pass^k for each k from 1 to the trials run
Accept-test: R20 tests/replay-report.test.sh::replay/R20: report prints the share of control trials raising a CRITICAL or HIGH finding as the false-alarm rate
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: low
Risk-confidence: high
