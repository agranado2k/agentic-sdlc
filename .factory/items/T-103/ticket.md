---
id: T-103
type: ticket
title: The replay's judge is checked against the operator's labels before it counts
parent: PRD-16
stage: done
created: 2026-12-04
updated: 2026-12-15
deps: [T-102]
priority: 3
stages:
  - {stage: ready, at: 2026-12-04T21:38Z}
  - {stage: build, at: 2026-12-14T17:11Z}
  - {stage: review, at: 2026-12-14T17:57Z}
  - {stage: qa, at: 2026-12-15T19:44Z}
  - {stage: done, at: 2026-12-15T19:44Z}
tests:
  commit: "c6e0fff14e7b45d1f6133a4c9e571fe764848833"
  by: "agranado"
  at: 2026-12-14T17:09Z
links:
  pr: "#1079"
review:
  outcome: approved
  commit: "7162bbcde8f088bad597622f0dc073c332190dd4"
  by: "agranado"
  at: 2026-12-15T19:44Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T19:44Z
---

# T-103 · The replay's judge is checked against the operator's labels before it counts

Part of PRD-16 (The review replay: measure /review-pr on past PRs with known outcomes): give the operator a kit-only review replay that reports recall and cost of /review-pr on past PRs with known outcomes.

## Behaviour

- The replay gains `judge --label`: it shows finding-and-key pairs from stored runs on tuning cases, one at a time, and records the operator's `match` or `no-match` in a labels file.
- `judge --check` asks the judge every labelled pair, records the agreement with the judge's prompt hash and model, and prints `judge: valid <agreed>/<labelled>` at 90% or more, else `judge: invalid <agreed>/<labelled>`.
- The judge is a `mechanical judge` spawn of the rank-or-verify shape: a finding and an answer key enter as state, never spliced into its question, and it answers `match` or `no-match` with a probability. A finding outside the key's files is `no-match` with no spawn. The kit's own tier policy gains its `judge` mapping.
- Later steps can ask whether the judge is valid, invalid or unchecked: unchecked when its prompt hash or model differs from the last passing check.

## Acceptance

- Suite, at the judge seam with a stub judge answering from a fixed table: 18 of 20 right prints `judge: valid 18/20`, 17 prints `judge: invalid 17/20`, a changed prompt hash reads unchecked, a finding outside the key's files makes no spawn, and the staged judge question holds no text of the finding or key.

Blocked by: T-102
Covers: R14, R15, R16, R17
Test-tier: R14 suite
Test-tier: R15 suite
Test-tier: R16 suite
Test-tier: R17 suite
Accept-test: R14 tests/replay-judge.test.sh::replay/R14: judge --label shows each finding-and-key pair of the tuning runs, one at a time, and records the operator's answer
Accept-test: R14 tests/replay-judge.test.sh::replay/R14: judge --check asks the judge every labelled pair and records the agreement with its prompt hash and model
Accept-test: R14 tests/replay-judge.test.sh::replay/R14: a labelled finding outside its key's files is judged no-match, with no spawn
Accept-test: R15 tests/replay-judge.test.sh::replay/R15: judge --check prints valid at 90% agreement or more, invalid below it, and invalid holds until a check passes
Accept-test: R16 tests/replay-judge.test.sh::replay/R16: the judge reads unchecked when its prompt hash or model differs from the last passing check
Accept-test: R17 tests/replay-judge.test.sh::replay/R17: the judge's staged question holds no text of the finding or the key, which reach it as state
Tier: implementer
Confidence: medium
Label: ready-for-agent
Risk: high shared-layer
Risk-confidence: medium
