---
id: T-164
type: ticket
title: A kit-only trace server stores each sent event once, per project and day
parent: PRD-23
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-151, T-154]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-164 · A kit-only trace server stores each sent event once, per project and day

Part of PRD-23 (Central trace service and client): Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- First, a new decision record that supersedes ADR-0024, the local trace: events leave every installation anonymised; the central store is append-only and read by the owners only; a project reads nothing back but narrow answers (PRD 9); the local store survives only as the outbox once switched off. ADR-0024's amendments that still hold (open runs, join keys, outcomes, canonical ids) are carried into it.
- The client-to-server contract, written down in the same change: send a batch, confirm ids, read a day, enroll, revoke, with each event's id and per-installation sequence number as the delivery contract. The server moves to its own repository later behind this contract with no client change.
- The living spec for the area `central-trace` is created, keeping the PRD's numbers R1 to R18, and the glossary gains the words this PRD uses: central trace, outbox, sender, enrolment, owner token and developer token.
- A second Rust program, `agentic-sdlc-server`, built in this repository, that runs as one executable or as one container image.
- It accepts a batch of events, stores each append-only in one file per project per day, and confirms the ids it stored.
- It stores an event id at most once: a batch resending an id it holds stores nothing more and confirms that id.
- Bootstrap strips the server's code from a consumer project, as it strips the kit's other kit-only files, and the self-host suite holds that.

## Acceptance

- Suite, against a local server on a fixture port: a sent batch lands in the project's file for the day, in the order sent, and is confirmed; the same batch sent again leaves the file unchanged and is confirmed again; a batch for a second project lands in that project's file.
- The same suite builds the container image's definition, or asserts on it where no container runtime is present, and runs the one executable.
- The self-host suite asserts that a bootstrapped project holds no server code.
- The decision record is indexed with ADR-0024 marked superseded, the living spec exists with R1 to R18, and the docs gate passes.

Blocked by: T-151, T-154
Covers: R1, R2, R3, R10
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R10 suite
Tier: planner
Confidence: medium
Label: none
Risk: high unclear
Risk-confidence: medium
