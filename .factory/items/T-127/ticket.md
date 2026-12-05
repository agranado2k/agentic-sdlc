---
id: T-127
type: ticket
title: Port root-guard.sh and the pre-commit and pre-push git hooks to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-127 · Port root-guard.sh and the pre-commit and pre-push git hooks to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 5 opens with the guards that keep work out of the root checkout, which a sibling PRD changes next.
- `agentic-sdlc root-guard` reads the agent harness's hook input and refuses the same edits, commands and held files with the same messages and exits; the harness settings keep calling the same command.
- The pre-commit and pre-push hooks become forwards in place: the same refusals, the same held-file tripwire, the same bypass variables, and the docs gate still run before a push.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- The port ships as a shared-layer release: a minor bump of `VERSION` with its history note, an `UPDATING.md` entry, the release's migration carried in the program, the pinned transcripts re-captured, and the tag on the merge commit.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The root guard's and the acceptance tripwires' suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green with the release's tag.

Blocked by: T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
