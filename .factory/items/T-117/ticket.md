---
id: T-117
type: ticket
title: Port vocab.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-30
deps: [T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-27T15:44Z}
  - {stage: review, at: 2026-12-27T16:03Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
tests:
  commit: "85261aa0f0931f799e3baa2c5442ee6765dcdb01"
  by: "agranado"
  at: 2026-12-27T14:47Z
links:
  pr: "#1150"
review:
  outcome: approved
  commit: "aa19b0c0610a28d2c61fa5ce8475f7718389a275"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-117 · Port vocab.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc vocab` checks decision lines against the effective vocabularies, from arguments or standard input, with the same exit 2 line naming the field, the value and the vocabulary, and `fields` prints the same effective fields.
- The vocabulary policy is read through the policy-file parser, and as the base branch has it when the caller sets the base, as the sh checker did.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-117.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- Both of the vocabulary checker's suites pass unchanged, the policy cases among them.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-vocab.test.sh::R1 the-vocabulary-checkers-suites-pass-against-the-forward
Accept-test: R1 tests/port-vocab.test.sh::R1 each-vocabulary-checker-callers-suite-passes-against-the-forward
Accept-test: R2 tests/port-vocab.test.sh::R2 the-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-vocab.test.sh::R2 the-inventory-lists-the-tool-rust-and-holds-the-tree
Accept-test: R3 tests/port-vocab.test.sh::R3 the-programs-vocab-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-vocab.test.sh::R3 the-forward-gives-what-the-program-gives
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
