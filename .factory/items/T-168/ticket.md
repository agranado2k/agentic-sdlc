---
id: T-168
type: ticket
title: A trace policy switch keeps or drops the local store, shipped keep
parent: PRD-23
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-166, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-168 · A trace policy switch keeps or drops the local store, shipped keep

Part of PRD-23 (Central trace service and client): Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- The trace policy holds a local store switch, `keep` or `off`, and the shipped policy says `keep` (operator, 2026-12-05): a consumer's risk rule, landing script, ruling recorder and lane keep reading the local trace until PRD 9.
- With `keep`, every event is in the local event log and is delivered, as today.
- With `off`, the client writes no event to the local event log, whichever trace subcommand wrote it, and the outbox holds an event only until the service confirms it.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-168.md`, names each listed path it moves and tells the entry to name the new policy line; wave F's release ticket, T-191, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, against a local server on a fixture port: with `off`, after delivery no event stays in the local event log and the outbox is empty; with `keep`, every event is both in the local event log and in the server's store.
- The bootstrap acceptance suite asserts a new project's trace policy says `keep`.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-166, T-119
Covers: R16, R17
Test-tier: R16 suite
Test-tier: R17 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
