---
id: T-134
type: ticket
title: The commit gate records each commit's Verified-by stamp, observing a missing or unknown one
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2026-12-31
deps: [T-133, T-117]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-31T21:49Z}
  - {stage: review, at: 2026-12-31T22:14Z}
  - {stage: qa, at: 2026-12-31T23:28Z}
  - {stage: done, at: 2026-12-31T23:28Z}
links:
  pr: "#1168"
tests:
  commit: "388f87f669126b412948f88122f4f842e4acafaa"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "fb31b164938c8a72e51a008fb0a733be9184d53a"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr and verifier on #1168"
  at: 2026-12-31T23:28Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1168 landed, QA suites green on main"
  at: 2026-12-31T23:28Z
---

# T-134 · The commit gate records each commit's Verified-by stamp, observing a missing or unknown one

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- A new `commit-msg` hook, the commit gate, written in the program from the start with a one-line sh forward, wired by the same hooks path as the existing hooks.
- It reads the commit message's `Verified-by:` trailer, whose words come from the closed list `suite`, `acceptance`, `review`, `verifier`, `manual`, `none`. `Verified-by` joins the vocabulary checker's fields, in the vocabulary policy and in the checker's shipped defaults, and the gate checks the words through the checker.
- On every commit it judges it records one `commit.stamp` naming the tree being committed and the stamp's words, or `missing`. In `off` the gate does not run and records nothing, `commit.stamp` included (UC1 1a).
- A missing stamp, or a word outside the list, is a would-block case with the reason `missing` or `unknown`, handed to the gate's mode switch: recorded in `observe`, refused in `enforce`. `none` passes in every mode.
- It judges every commit, whether or not an agent-harness marker is set; unlike the pre-commit hook's worktree rule it is not an agent-only tripwire.
- The shipped gates policy sets the commit gate to `observe`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-134.md`, names each listed path it moves and tells the entry that a consumer takes the new hook and the gates policy line; wave C's release ticket, T-188, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, at the commit-gate seam, on a fixture repository with the gates policy at its base: with `observe`, a commit with no stamp exits 0 and the trace holds exactly one `gate.observe` and one `commit.stamp` for it; with `off`, it exits 0 and the trace holds neither event; with `enforce`, a missing stamp and an unknown word are each refused with one `gate.block`, and `none` passes.
- The same cases pass with and without an agent-harness marker set.
- The vocabulary checker refuses `Verified-by: tested` naming the field, and accepts each of the six words.
- The demo: a commit in this repository with no stamp lands and `commit.stamp missing` is in the trace.

Blocked by: T-133, T-117
Covers: R10, R11, R12, R14, R15, R24
Test-tier: R10 suite
Test-tier: R11 suite
Test-tier: R12 suite
Test-tier: R14 suite
Test-tier: R15 suite
Test-tier: R24 suite
Accept-test: R10 tests/commit-gate.test.sh::R10 the-vocabulary-checker-refuses-verified-by-tested-naming-the-field-and-accepts-each-of-the-six-words
Accept-test: R11 tests/commit-gate.test.sh::R11 in-observe-a-commit-with-no-stamp-exits-0-with-one-gate-observe-and-one-commit-stamp-missing
Accept-test: R11 tests/commit-gate.test.sh::R11 in-observe-a-known-stamp-records-one-commit-stamp-of-its-words-and-no-gate-observe
Accept-test: R11 tests/commit-gate.test.sh::R11 in-observe-an-unknown-word-exits-0-with-one-gate-observe-unknown-and-one-commit-stamp-unknown
Accept-test: R11 tests/commit-gate.test.sh::R11 in-off-or-with-no-gate-line-a-commit-with-no-stamp-exits-0-and-records-neither-event
Accept-test: R12 tests/commit-gate.test.sh::R12 in-enforce-a-missing-stamp-is-refused-with-one-gate-block-missing
Accept-test: R12 tests/commit-gate.test.sh::R12 in-enforce-an-unknown-word-is-refused-with-one-gate-block-unknown
Accept-test: R14 tests/commit-gate.test.sh::R14 none-passes-in-every-mode-with-no-gate-observe-or-gate-block
Accept-test: R15 tests/commit-gate.test.sh::R15 the-shipped-gates-policy-sets-the-commit-gate-to-observe-and-an-unstamped-commit-lands-recording-commit-stamp-missing
Accept-test: R24 tests/commit-gate.test.sh::R24 every-case-gives-the-same-verdict-with-an-agent-harness-marker-set
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
