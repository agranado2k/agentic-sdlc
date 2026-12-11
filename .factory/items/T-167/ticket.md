---
id: T-167
type: ticket
title: Nothing is lost through an outage or a refusal, and trace delivery reports it
parent: PRD-23
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-166]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-167 · Nothing is lost through an outage or a refusal, and trace delivery reports it

Part of PRD-23 (Central trace service and client): Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- When the service is unreachable or refuses a send, the events stay in the outbox and the next send tries again; no emit waits on it.
- A lost confirmation makes the sender send the events again; the service stores nothing new and confirms them.
- `agentic-sdlc trace delivery` prints the pending count, the delivered count, the lost count and the age of the oldest undelivered event, and `refused` when the last send was refused.
- The lost count is the number of gaps in the sequence numbers the server has confirmed for the installation.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-167.md`, names each listed path it moves; wave F's release ticket, T-191, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, against a local server on a fixture port: with the server down, a run of emits returns as fast as with it up (the suite compares both) and the outbox grows; `trace delivery` reports them pending with the oldest age; once the server is back, every event arrives in order and `trace delivery` reports `pending: 0` and `lost: 0`.
- A dropped confirmation resends without a duplicate in the store.
- A revoked token leaves the events in the outbox and `trace delivery` reports `refused`.
- A fixture with a sequence gap left on purpose is counted lost.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-166
Covers: R12, R13, R14
Test-tier: R12 suite
Test-tier: R13 suite
Test-tier: R14 suite
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
