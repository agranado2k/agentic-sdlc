---
id: T-130
type: ticket
title: Port check.sh and requirement.lib.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128, T-129]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-130 · Port check.sh and requirement.lib.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc check` is the docs gate's wrapper: it runs the Node docs harness when node is present, and when it is absent runs the reduced POSIX-form checks in the program and says so, with the same findings and exits.
- The requirement grammar library, whose last sh caller is the docs gate, is removed; the program's grammar serves every ported caller.
- The Node docs harness itself stays in Node.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- The port ships as a shared-layer release: a minor bump of `VERSION` with its history note, an `UPDATING.md` entry, the release's migration carried in the program, the pinned transcripts re-captured, and the tag on the merge commit.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The docs gate's own suites and the docs demo pass unchanged, with node present and with node absent.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green with the release's tag.

Blocked by: T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128, T-129
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
