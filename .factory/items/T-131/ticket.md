---
id: T-131
type: ticket
title: Port bootstrap.sh and manifest.lib.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128, T-129, T-130]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-131 · Port bootstrap.sh and manifest.lib.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- The last port. `agentic-sdlc bootstrap` stamps a project in the program instead of unpacking the kit and running its sh bootstrap, and `sh bootstrap.sh` is a forward to it, with the same questions, the same stamped and copied files, and the same kit files stripped.
- The manifest library, whose last sh caller is bootstrap, is removed.
- Every tool in the inventory now reads `rust`.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-131.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The kit demo, setup demo, adopt demo, optional-skill and self-host suites pass unchanged, and a project bootstrapped by the program is identical, file for file, to the last release's sh bootstrap output.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128, T-129, T-130
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
