---
id: T-222
type: ticket
title: A stale stack run whose checkout was removed can be closed by its id
parent: agentic-sdlc
class: toil
stage: build
created: 2026-12-21
updated: 2026-12-27
deps: [T-221]
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T03:55Z}
  - {stage: ready, at: 2026-12-26T17:31Z}
  - {stage: build, at: 2026-12-27T15:06Z}
approved_by: "agranado"
approved_at: 2026-12-26T17:31Z
forced: true
---

# T-222 · A stale stack run whose checkout was removed can be closed by its id

## Behaviour

A run begun on a run stack belongs to that stack's checkout. When the checkout is a worktree that is later removed, the run cannot be closed: `trace end <run>` from any other checkout refuses ("no run is open for this session in this working tree"), and `end --unregistered` closes only a run opened before the open-run registry, so it refuses a registered one. Its id stays on the removed checkout's stack file, so the registry reads it `live` and keeps it forever. Concrete case: run 20261221T020801Z-1819147-51d9d4f2, begun in the T-205 worktree, which no longer exists; `runs` reads it live.

- `runs` reads a stack run `stale` once the checkout its stack belongs to no longer exists, not only once it is on no stack.
- A stale registered stack run can be closed by its id from anywhere, with one `run.end` whose outcome is `stopped`, a required reason and a marker that says it was closed by somebody other than its owner; its id leaves its stack file and its registry entry goes.
- A live stack run, or one whose checkout still exists, is refused as today, exit 2, nothing written.

## Acceptance

- A suite begins a run in a linked worktree, removes the worktree, and shows `runs` reading it stale and the close-by-id writing one `run.end` and clearing the registry.
- The same close against a live run, or a run whose checkout exists, exits 2 and writes nothing.
- The trace's other suites pass unchanged.

Blocked by: T-221
Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: high
