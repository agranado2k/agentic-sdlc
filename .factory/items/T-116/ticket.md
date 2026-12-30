---
id: T-116
type: ticket
title: Port stamp.sh and policy.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-30
deps: [T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-27T15:38Z}
  - {stage: review, at: 2026-12-30T15:45Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
tests:
  commit: "ba0ac83dc4e8dc3c5299b6d013b5e2950ebdd70d"
  by: "agranado"
  at: 2026-12-27T14:47Z
links:
  pr: "#1153"
review:
  outcome: approved
  commit: "dcf68f8b7c64b07c789da8c6c5b2c6434aa2c664"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-116 · Port stamp.sh and policy.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc stamp` reads a ticket's stamp through the checker as the stamp reader did, for an issue number and for a factory ticket id, with the same output lines and exits 0, 2, 3, 4 and 5.
- `agentic-sdlc policy` is the policy reader: `read`, `touched`, `thresholds` and `value`, reading the judging files as the base branch has them, with the same `fail-closed <reason> <path>` line and exit 3, and never a working-tree fallback.
- Every sh tool still calling the policy reader keeps working through its forward.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-116.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The base-read cases of the policy reader's suite pass against the forward, including each fail-closed case.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-stamp-policy.test.sh::R1 each-tools-own-suite-passes-against-the-forward
Accept-test: R1 tests/port-stamp-policy.test.sh::R1 each-policy-reader-callers-suite-passes-against-the-forward
Accept-test: R2 tests/port-stamp-policy.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-stamp-policy.test.sh::R2 the-inventory-lists-each-tool-rust-and-holds-the-tree
Accept-test: R3 tests/port-stamp-policy.test.sh::R3 the-programs-stamp-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-stamp-policy.test.sh::R3 the-programs-policy-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-stamp-policy.test.sh::R3 each-tools-forward-gives-what-the-program-gives
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
