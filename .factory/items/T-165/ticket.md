---
id: T-165
type: ticket
title: An owner enrolls and revokes installations, and only an owner token reads a project
parent: PRD-23
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-164]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-165 · An owner enrolls and revokes installations, and only an owner token reads a project

Part of PRD-23 (Central trace service and client): Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc-server enroll <project>` prints a new developer token tied to that one project; `revoke <token>` withdraws it.
- A send with an unknown or revoked token is refused, and nothing of it is stored.
- A send holding an event that names a project other than its token's is refused, and nothing of that event is stored: the server enforces the project on every event and never trusts the client to name it.
- `agentic-sdlc-server read <project> --day <date>` returns that project's events for the day to an owner token, and refuses a developer token, its own project's included, returning nothing.
- Tokens travel over HTTPS, as the contract written by the server's first ticket says.

## Acceptance

- Suite, against a local server on a fixture port: an enrolled token's send is stored; an unknown token and a revoked token are each refused with nothing stored; a token sending an event for another project is refused with nothing of it stored; an owner token reads a fixture day's events; a developer token reads none, its own project's included.

Blocked by: T-164
Covers: R4, R5, R6, R15
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Test-tier: R15 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
