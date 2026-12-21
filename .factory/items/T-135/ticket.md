---
id: T-135
type: ticket
title: agentic-sdlc suite runs every test script and records the tree it ran on
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2026-12-21
deps: [T-133]
priority: 3
links:
  pr: "#1107"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-20T22:43Z}
  - {stage: review, at: 2026-12-20T23:57Z}
  - {stage: qa, at: 2026-12-21T00:54Z}
  - {stage: done, at: 2026-12-21T00:54Z}
tests:
  commit: "c13530e3d845b71e9663bc2a2c5a3e690fa81e45"
  by: "agranado"
  at: 2026-12-20T16:13Z
review:
  outcome: approved
  commit: "63daa9104e79e7ceb0da4c0a9490d47e7ac5131c"
  by: "agranado"
  at: 2026-12-21T00:54Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-21T00:54Z
---

# T-135 · agentic-sdlc suite runs every test script and records the tree it ran on

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- `agentic-sdlc suite` runs every script in the test directory with sh, prints each script's result, and exits non-zero when any fails.
- It records one `suite.run` naming the tree it ran on and the outcome `pass` or `fail`.
- When the working tree matches the index, the tree is the index's tree, the one a commit made now would carry.
- When the working tree differs from the index, the tree named is the working tree's content (tracked changes and untracked files git does not ignore), built without touching the index, so a later suite claim is backed only for the tree the suite saw.

## Acceptance

- Suite, at the suite-runner seam, on a fixture repository with passing and failing fixture test scripts: one `suite.run outcome=pass` naming the index tree on a clean tree; `outcome=fail` and a non-zero exit when one script fails; on a dirty working tree the named tree equals the tree of the working tree's content and differs from the index's, and the index is unchanged afterwards.

Blocked by: T-133
Covers: R21, R22
Test-tier: R21 suite
Test-tier: R22 suite
Accept-test: R21 tests/suite-run.test.sh::R21 a-passing-suite-on-a-clean-tree-records-one-suite-run-pass-naming-the-index-tree
Accept-test: R21 tests/suite-run.test.sh::R21 every-tests-sh-script-runs-in-name-order-from-the-top-lib-sh-included-and-nothing-else
Accept-test: R21 tests/suite-run.test.sh::R21 one-failing-script-is-a-non-zero-exit-and-one-suite-run-fail-and-every-script-still-runs
Accept-test: R21 tests/suite-run.test.sh::R21 a-staged-change-with-a-matching-working-tree-names-the-index-tree-a-commit-would-carry
Accept-test: R21 tests/suite-run.test.sh::R21 the-tree-is-taken-before-the-first-script-runs
Accept-test: R21 tests/suite-run.test.sh::R21 an-argument-is-exit-2-with-nothing-run-and-nothing-recorded
Accept-test: R21 tests/suite-run.test.sh::R21 no-git-repository-no-tests-directory-or-no-script-in-it-is-exit-2-with-nothing-recorded
Accept-test: R21 tests/suite-run.test.sh::R21 an-unconfigured-trace-still-runs-the-suite-and-exits-by-its-outcome
Accept-test: R22 tests/suite-run.test.sh::R22 a-dirty-working-tree-names-its-content-not-the-index-tree-and-leaves-the-index-unchanged
Accept-test: R22 tests/suite-run.test.sh::R22 an-ignored-file-alone-leaves-the-tree-the-index-tree
Accept-test: R22 tests/suite-run.test.sh::R22 a-dirty-linked-worktree-names-its-content-and-leaves-its-index-unchanged
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: high invisible
Risk-confidence: medium
