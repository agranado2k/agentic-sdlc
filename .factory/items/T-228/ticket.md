---
id: T-228
type: ticket
title: The gate escape reads its block count from the trace the base names, not the branch
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-26
updated: 2026-12-30
deps: [T-137]
priority: 3
links:
  pr: "#1149"
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
  - {stage: build, at: 2026-12-27T15:48Z}
  - {stage: review, at: 2026-12-27T15:57Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
review:
  outcome: approved
  commit: "691661149a2bc5301abf89438b0edfd3e2aad4bf"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-228 · The gate escape reads its block count from the trace the base names, not the branch

## Behaviour

The gate escape T-137 adds counts a branch's run of blocks from the trace directory the working tree's own trace script names, while the gate's mode is read at the base. A branch that controls its trace configuration could point the count at a trace holding forged blocks. Found by the security lens on T-137.

- The mode switch, `agentic-sdlc gate check`, finds the trace directory the way the base's trace policy names it, never from the branch's working tree.

## Acceptance

- A suite whose branch points its trace policy at a forged trace still blocks the first and second attempts.
- The gate-escape suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high security
Risk-confidence: medium
