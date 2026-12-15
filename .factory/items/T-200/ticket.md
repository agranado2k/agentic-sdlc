---
id: T-200
type: ticket
title: The trace-hooks suite's no-node cases keep sh reachable
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-14
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
---

# T-200 · The trace-hooks suite's no-node cases keep sh reachable

## Behaviour

The trace-hooks suite's no-node cases strip PATH so that node cannot be found. On a host where sh is not in /bin, the stripped PATH loses sh too, and the cases fail with `env: 'sh': No such file or directory`. They are green in CI and red locally.

- WHEN the no-node cases strip PATH, sh stays reachable while node does not.
- What each case proves, the hooks' behaviour with no node, is unchanged.

## Acceptance

- Oracle: `sh tests/trace-hooks.test.sh` exits 0 on a host whose sh is outside /bin.
- The suite passes as today in CI.

Tier: mechanical
Confidence: high
Label: none
Risk: low
Risk-confidence: high
