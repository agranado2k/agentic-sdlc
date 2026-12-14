---
id: T-166
type: ticket
title: An enrolled installation's emits go to an outbox, and a detached sender delivers them once
parent: PRD-23
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-165, T-154, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-166 · An enrolled installation's emits go to an outbox, and a detached sender delivers them once

Part of PRD-23 (Central trace service and client): Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc trace enroll` takes a token and stores it under the trace directory, never in a committed file; it refuses a token for a project other than the one the trace policy names.
- The trace policy gains the service's address, and the client finds the service through it.
- When an event is emitted, by the trace writer or by any other trace subcommand that writes one, the client anonymises it (PRD-22's sent form), writes it to the outbox under the trace directory with the installation's next sequence number, and returns without waiting on the service. With the local store kept, as today, the event is also written to the local event log.
- A detached sender delivers the outbox to the service in batches, in sequence order, with the installation's token.
- The client removes an event from the outbox only after the service has confirmed it; a crash between send and confirmation resends, never drops.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-166.md`, names each listed path it moves and tells the entry to name the new policy line and the enrol step; wave F's release ticket, T-191, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, against a local server on a fixture port: `trace enroll` stores a token and refuses one for another project; each emitted event is stored once in the project's file, in sequence order per installation, in its anonymised form; the outbox empties once the server confirms; an emit returns without waiting on the sender.
- The trace's existing suites still pass, and the local event log still holds every event.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-165, T-154, T-119
Covers: R7, R8, R9, R11, R18
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R9 suite
Test-tier: R11 suite
Test-tier: R18 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
