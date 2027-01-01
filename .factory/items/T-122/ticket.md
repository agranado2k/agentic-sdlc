---
id: T-122
type: ticket
title: Port lens-slice.sh and guards.lib.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-117, T-118]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-31T23:11Z}
  - {stage: review, at: 2027-01-01T13:59Z}
  - {stage: qa, at: 2027-01-01T17:12Z}
  - {stage: done, at: 2027-01-01T17:12Z}
tests:
  commit: "86a1a7fd978eb60b46551fd2815d39e0acbc03c3"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1184"
review:
  outcome: approved
  commit: "606807e17f69176587c8eebf3fcc0dd5e5837538"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1184)"
  at: 2027-01-01T17:12Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1184 landed, QA suites green on main"
  at: 2027-01-01T17:12Z
---

# T-122 · Port lens-slice.sh and guards.lib.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 4 opens. `agentic-sdlc lens-slice` writes the same per-lens diffs and the behaviour diff, and `--areas` prints the same review areas, with the same exits 2 and 3 and the slicer's policy read through the policy-file parser at the base.
- The guards library, whose last sh caller is the slicer, is removed: its discovery and base-read behaviour live in the program, which every guard ported in wave 1 already uses.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-122.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The slicer's suite passes unchanged, its fail-closed cases among them.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-117, T-118
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-lens-slice.test.sh::R1 the-slicers-own-suite-passes-against-the-forward
Accept-test: R1 tests/port-lens-slice.test.sh::R1 each-suite-that-sources-the-guards-library-passes-against-the-forward
Accept-test: R1 tests/port-lens-slice.test.sh::R1 each-remaining-callers-suite-passes-against-the-forward
Accept-test: R2 tests/port-lens-slice.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-lens-slice.test.sh::R2 the-inventory-lists-each-tool-rust-and-holds-the-tree
Accept-test: R2 tests/port-lens-slice.test.sh::R2 the-fragment-names-each-moved-file-and-self-host-reports-it-unreleased
Accept-test: R3 tests/port-lens-slice.test.sh::R3 the-programs-lens-slice-prints-the-sh-slicers-lines-and-writes-its-slices
Accept-test: R3 tests/port-lens-slice.test.sh::R3 the-programs-lens-slice-areas-prints-the-sh-slicers-lines
Accept-test: R3 tests/port-lens-slice.test.sh::R3 the-forward-gives-what-the-program-gives
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
