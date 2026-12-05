---
id: T-124
type: ticket
title: Port skill-dispatch.kit.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-124 · Port skill-dispatch.kit.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc skill-dispatch` dispatches a skill as the skill dispatcher did: the same tier and stamp precedence, `--dry-run`, the staged review and verifier contracts, the hand-back with exit 3, the cheap-first cascade with `--rung-done`, `--deliver` and `--restart`, and the verifier's exit 6.
- It asks the tier resolver, still in sh, through its command line rather than sourcing it.
- The review replay runs on the fixed test set before and after this port, and the verdict is recorded in the PR.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- The port ships as a shared-layer release: a minor bump of `VERSION` with its history note, an `UPDATING.md` entry, the release's migration carried in the program, the pinned transcripts re-captured, and the tag on the merge commit.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The cascade, phase, verifier and dispatched-review suites pass unchanged.
- The review replay's verdict against the run before the port is not `worse`, recorded in the PR.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green with the release's tag.

Blocked by: T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123
Covers: R1, R2, R3, R10
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R10 manual
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
