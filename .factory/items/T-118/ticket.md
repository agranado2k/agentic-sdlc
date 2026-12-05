---
id: T-118
type: ticket
title: Port acceptance-guard.sh, tdd-pairing-guard.sh, tdd-pairing-guard-ci.sh and behavior-delta.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-115, T-116, T-117]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-118 · Port acceptance-guard.sh, tdd-pairing-guard.sh, tdd-pairing-guard-ci.sh and behavior-delta.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc acceptance-guard` holds approved acceptance tests as the sh guard did: `check`, `tests` and `held`, the same `changed:` lines, exits 1, 3 and 4, and CI still running the base's copy.
- The pairing guard, its CI wrapper and the behaviour-delta check run in the program with the same arguments and verdicts, reading the guards' policy through the policy-file parser.
- This closes wave 1. The guards library stays in sh for the lens slicer, its last sh caller, as the inventory records.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- The port ships as a shared-layer release: a minor bump of `VERSION` with its history note, an `UPDATING.md` entry, the release's migration carried in the program, the pinned transcripts re-captured, and the tag on the merge commit.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The guards demo passes unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green with the release's tag.

Blocked by: T-115, T-116, T-117
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
