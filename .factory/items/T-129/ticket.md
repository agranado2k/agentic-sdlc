---
id: T-129
type: ticket
title: Port worktree-cleanup.sh, task.sh, catalogue.sh, mutation-delta.sh and mutation-delta-ci.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-129 · Port worktree-cleanup.sh, task.sh, catalogue.sh, mutation-delta.sh and mutation-delta-ci.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- The worktree cleanup prunes the same worktrees and keeps the same dirty, unmerged and live-session ones; the task contract's `start` and `status` and the catalogue check behave as before.
- The node-ts adapter's mutation-delta scripts, which ship to consumers with that adapter, run in the program, if the inventory ticket placed them in this wave.
- The kit's cleanup wrapper keeps working unchanged.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- The port ships as a shared-layer release: a minor bump of `VERSION` with its history note, an `UPDATING.md` entry, the release's migration carried in the program, the pinned transcripts re-captured, and the tag on the merge commit.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The cleanup, task, catalogue and adapter demo suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green with the release's tag.

Blocked by: T-115, T-116, T-117, T-118, T-119, T-120, T-121, T-122, T-123, T-124, T-125, T-126, T-127, T-128
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
