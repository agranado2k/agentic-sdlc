---
id: T-220
type: ticket
title: The setup demo builds its kit copy with the shared kit-tree builder
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-21
updated: 2026-12-26
deps: []
priority: 3
links:
  pr: "#1127"
stages:
  - {stage: proposed, at: 2026-12-21T03:54Z}
  - {stage: ready, at: 2026-12-26T17:31Z}
  - {stage: build, at: 2026-12-26T18:04Z}
  - {stage: review, at: 2026-12-26T18:25Z}
approved_by: "agranado"
approved_at: 2026-12-26T17:31Z
---

# T-220 · The setup demo builds its kit copy with the shared kit-tree builder

## Behaviour

T-205 moved the suites that copy the kit onto the shared harness's kit-tree builder, which copies what git would hand over and leaves out ignored build output (cargo's target directory, the trace). The setup demo was missed: it still copies the whole checkout with a plain recursive copy and strips nested worktrees by hand, so its scratch origin drags ignored build output along. The fixture-builders suite's guard against the whole-checkout copy reads only a named list of suites, so it never saw the setup demo; today the setup demo is the only suite left with that copy.

- The setup demo builds its scratch origin with the kit-tree builder, and its hand-written worktree strip goes.
- The guard checks every suite for a whole-checkout copy, not a named list, so a suite added later is caught too.

## Acceptance

- The widened guard goes red against the setup demo as it stands, then green once it uses the builder.
- The setup demo and the fixture-builders suite pass.

Tier: implementer
Confidence: low
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
