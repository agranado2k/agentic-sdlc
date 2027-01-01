---
id: T-136
type: ticket
title: The commit gate refuses a suite claim with no passing suite run for the commit's tree
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-134, T-135]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T14:57Z}
  - {stage: review, at: 2027-01-01T15:22Z}
  - {stage: qa, at: 2027-01-01T17:12Z}
  - {stage: done, at: 2027-01-01T17:12Z}
tests:
  commit: "71b0a908000336b495e8702bb7d9dbb409c5f9c8"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1187"
review:
  outcome: approved
  commit: "6a96522fa0ea44854e725eb5cf7eb80759571be2"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1187)"
  at: 2027-01-01T17:12Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1187 landed, QA suites green on main"
  at: 2027-01-01T17:12Z
---

# T-136 · The commit gate refuses a suite claim with no passing suite run for the commit's tree

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- When a commit's stamp claims `suite`, the commit gate looks in the trace for a `suite.run outcome=pass` naming the tree being committed.
- With none, the claim is a would-block case with the reason `unbacked`, handed to the mode switch: recorded in `observe`, refused in `enforce`.
- A `suite.run outcome=fail` for the tree, or a pass for a different tree, does not back the claim.
- The other stamp words are recorded as claimed and not checked.

## Acceptance

- Suite, at the commit-gate seam, with the gate in `enforce`: `Verified-by: suite` with no suite run for the tree is refused with one `gate.block` reason `unbacked`; after `agentic-sdlc suite` passes on that tree the same commit passes with no block; a failing run, or a passing run on a dirty working tree that differs from the committed tree, does not back it; in `observe` the unbacked claim passes with one `gate.observe`.

Blocked by: T-134, T-135
Covers: R13
Test-tier: R13 suite
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 in-enforce-a-suite-claim-with-no-suite-run-for-the-tree-is-refused-with-one-gate-block-unbacked
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 after-agentic-sdlc-suite-passes-on-the-tree-the-same-commit-passes-with-no-block
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 a-failing-suite-run-on-the-tree-does-not-back-the-claim
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 a-passing-run-on-another-tree-or-on-a-dirty-working-tree-does-not-back-the-claim
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 the-tree-s-latest-suite-run-decides-a-later-fail-withdraws-the-claim-and-a-later-pass-restores-it
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 in-observe-the-unbacked-claim-lands-with-one-gate-observe-unbacked-and-in-off-with-nothing-recorded
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 the-other-words-are-recorded-as-claimed-and-not-checked-and-suite-among-them-still-is
Accept-test: R13 tests/commit-gate-suite-claim.test.sh::R13 the-uc2-demo-two-unbacked-attempts-are-refused-and-the-unchanged-third-escapes
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: high invisible
Risk-confidence: medium
