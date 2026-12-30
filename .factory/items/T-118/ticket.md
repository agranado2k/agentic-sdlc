---
id: T-118
type: ticket
title: Port acceptance-guard.sh, tdd-pairing-guard.sh, tdd-pairing-guard-ci.sh and behavior-delta.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-30
deps: [T-115, T-117]
priority: 3
links:
  pr: "#1157"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-30T15:45Z}
  - {stage: review, at: 2026-12-30T15:45Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
tests:
  commit: "31b07e142040c1c571ef97f216b78ac4de2e52fc"
  by: "agranado"
  at: 2026-12-27T14:47Z
review:
  outcome: approved
  commit: "9d200f54fc21dc49957343e458c5c6b14973dafd"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-118 · Port acceptance-guard.sh, tdd-pairing-guard.sh, tdd-pairing-guard-ci.sh and behavior-delta.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc acceptance-guard` holds approved acceptance tests as the sh guard did: `check`, `tests` and `held`, the same `changed:` lines, exits 1, 3 and 4, and CI still running the base's copy.
- The pairing guard, its CI wrapper and the behaviour-delta check run in the program with the same arguments and verdicts, reading the guards' policy through the policy-file parser.
- This closes wave 1. The guards library stays in sh for the lens slicer, its last sh caller, as the inventory records.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-118.md`, names each listed path it moves; wave C's release ticket, T-188, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The guards demo passes unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115, T-117
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-guards.test.sh::R1 each-tools-own-suite-passes-against-the-forward
Accept-test: R1 tests/port-guards.test.sh::R1 the-guards-demo-passes-against-the-forward
Accept-test: R1 tests/port-guards.test.sh::R1 each-remaining-callers-suite-passes-against-the-forward
Accept-test: R2 tests/port-guards.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-guards.test.sh::R2 the-inventory-lists-each-tool-rust-closes-wave-1-and-holds-the-tree
Accept-test: R2 tests/port-guards.test.sh::R2 the-fragment-names-each-moved-file-and-self-host-reports-it-unreleased
Accept-test: R3 tests/port-guards.test.sh::R3 the-programs-acceptance-guard-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-guards.test.sh::R3 the-programs-tdd-pairing-guard-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-guards.test.sh::R3 the-programs-tdd-pairing-guard-ci-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-guards.test.sh::R3 the-programs-behavior-delta-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-guards.test.sh::R3 each-tools-forward-gives-what-the-program-gives
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
