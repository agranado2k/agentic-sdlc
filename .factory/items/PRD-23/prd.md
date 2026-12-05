---
id: PRD-23
type: prd
title: Central trace service and client
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:41Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-23 · Central trace service and client

## 1. Objective

Send every project's anonymised trace events to one central service that only the factory's and the kit's owners can read: a kit-only server with authenticated, append-only storage per project, and a shipped client that buffers events locally and delivers them in order with no duplicates and no lost events, never blocking work, with a switch that turns the local store off, so that no project's trace is lost and the owners can learn across every project (D-05, operator, 2026-12-02 to 2026-12-05).

## 2. Problem Statement

Each project's trace lives only on the machine that wrote it, under `.trace/`, by ADR-0024. A wiped machine, a fresh clone or a second developer on the same project each loses or splits the history. Two factory instances working on one project keep two traces nobody joins. And the owners of the factory and the kit, who want `/retro` to learn from every project built with them, can read none of it (operator, 2026-12-02).

The operator decided on a central trace: every installation sends its events to one service; only the owners read it; a project reads nothing back except through narrow questions (PRD 9); events are anonymised before they leave (PRD-22); each installation sends under its own identity; and while the service is unreachable, events wait in a local buffer and nothing blocks (D-05 decisions.md, 2026-12-02 to 2026-12-04, Q6, Q7).

## 3. Solution

- **A server in Rust, kit-only.** A second program, `agentic-sdlc-server`, built in this repository and stripped at bootstrap like the kit's other kit-only files; it moves to its own repository later, behind the same client-to-server contract (Q6). It runs as one executable or one container image, anywhere; choosing its host is a later operator task. It stores each project's events append-only, one file per day.
- **Installations enrolled by an owner.** `agentic-sdlc-server enroll <project>` issues a token tied to one project; `revoke <token>` withdraws it. The client keeps its token under `.trace/`, never committed. A developer's token can only send, and only to its project; an owner's token can read.
- **An outbox and a sender.** An emit writes the anonymised event (PRD-22) to an outbox under `.trace/` and returns at once. A detached sender delivers the outbox in batches; each event carries its id and a sequence number per installation. The server stores an event id once, whatever the number of sends, and the client removes an event from the outbox only once the server has confirmed it.
- **A delivery report.** `agentic-sdlc trace delivery` prints the pending count, the delivered count, the lost count (gaps in the confirmed sequence numbers) and the age of the oldest undelivered event.
- **A switch for the local store.** A policy value, `keep` or `off`, says whether events are also kept under `.trace/events`. It ships `keep`: a consumer's risk rule, landing script, ruling recorder and lane read the local trace until PRD 9 gives them narrow questions, and PRD 9's release switches it to `off` (operator, 2026-12-05). With `off`, only the outbox stays local, and only until delivery.
- **A new decision record supersedes ADR-0024**, the local trace.

## 4. User Stories

1. As an owner of the factory and the kit, I want every project's events in one store, so that no trace is lost and `/retro` can later learn across projects.
2. As a project's developer, I want my events sent without my work ever waiting on the service, so that an outage never stops me.
3. As an owner, I want to enroll and revoke each installation, so that only installations I trust can write, each to its own project.
4. As an owner, I want to know that no event was lost and how far behind delivery is, so that I can trust the store.
5. As a project's developer, I want my project's events readable only by the owners, so that another project's developer never sees them.

## 5. Scenarios

**UC1 — An event is delivered.**
Actor: a developer's session in an enrolled project. Goal: the event in the central store, once.
1. The session runs `sh scripts/trace.sh emit kind=pr.open subject=pr:#57 …`.
2. The client anonymises the event, writes it to the outbox with sequence number 412 and returns at once.
3. The sender posts the outbox's batch to the service with the installation's token.
4. The service stores the event in the project's file for the day and confirms it.
5. The client removes it from the outbox.

Extensions:
3a. The service is unreachable: the event stays in the outbox; the next send tries again, and the emit has already returned.
4a. The confirmation is lost: the sender sends the event again; the service finds the id already stored, stores nothing and confirms it.

*Accept:* against a local server, each emitted event is stored exactly once, in sequence order per installation, the outbox empties after confirmation, and no emit waits on the service.

**UC2 — The service is down for an hour.**
Actor: a developer working through an outage. Goal: no work stops, no event lost.
1. The service goes down at 10:00. The developer's session emits 300 events by 11:00; each emit returns at once.
2. The outbox holds 300 events; `trace delivery` reports `pending: 300` and the oldest age, one hour.
3. The service comes back at 11:00. The sender delivers the 300 in order.
4. `trace delivery` reports `pending: 0`, `lost: 0`.

*Accept:* after an outage, every event emitted during it is delivered in order, `trace delivery` reports `lost: 0`, and no emit during it took longer than it does with the service up.

**UC3 — An owner enrolls and revokes an installation.**
Actor: an owner. Goal: one installation able to send to one project, then not.
1. The owner runs `agentic-sdlc-server enroll p-7f3a9c21e4b0` and gives the printed token to the developer.
2. The developer runs `agentic-sdlc trace enroll` and pastes it; the client stores it under `.trace/`.
3. Later the owner runs `agentic-sdlc-server revoke <token>`.
4. The developer's next send is refused; the events stay in the outbox, and `trace delivery` reports `refused`.

Extensions:
2a. The token is for another project than the one in the trace policy: the client refuses to store it.
4a. An installation sends events naming another project: the service refuses them.

*Accept:* an unknown or revoked token is refused; a token never stores events in a project other than its own; refused events stay in the outbox.

**UC4 — An owner reads a project's events.**
Actor: an owner. Goal: a project's events for a day.
1. The owner runs `agentic-sdlc-server read p-7f3a9c21e4b0 --day 2026-12-05` with an owner token.
2. The service returns that day's events.

Extensions:
1a. A developer's token is used: the service refuses, and returns nothing.

*Accept:* an owner token reads a project's events; a developer token reads none, its own project's included.

**UC5 — The local store is switched off.**
Actor: the release that ships PRD 9. Goal: no trace kept locally.
1. The trace policy's local store switch reads `off`.
2. An emit writes only to the outbox; after delivery nothing of it stays under `.trace/`.

Extensions:
1a. The switch reads `keep` (as this PRD ships it): the emit also writes to `.trace/events`, as today.

*Accept:* with `off`, after delivery no event stays under `.trace/events`; with `keep`, every event is in both.

## 6. Requirements

Area: central-trace

R1. The kit SHALL build a server program, `agentic-sdlc-server`, that runs as one executable or one container image. [UC1 4]
R2. Bootstrap SHALL strip the server's code from a consumer project, as it strips the kit's other kit-only files. [UC1 4]
R3. The server SHALL store each project's events append-only, one file per project per day. [UC1 4]
R4. `agentic-sdlc-server enroll <project>` SHALL issue a token tied to that one project, and `revoke <token>` SHALL withdraw it. [UC3 1, 3]
R5. IF a send carries an unknown or revoked token, THEN the server SHALL refuse it and store nothing. [UC3 4]
R6. IF a send holds an event naming a project other than its token's, THEN the server SHALL refuse it and store nothing of it. [UC3 4a]
R7. `agentic-sdlc trace enroll` SHALL store a token under `.trace/`, and SHALL refuse a token for a project other than the trace policy's. [UC3 2, 2a]
R8. WHEN an event is emitted, the client SHALL anonymise it, write it to the outbox under `.trace/` with the installation's next sequence number, and return without waiting on the service. [UC1 2; UC2 1]
R9. A detached sender SHALL deliver the outbox to the service in sequence order. [UC1 3; UC2 3]
R10. The server SHALL store an event id at most once, and SHALL confirm a send of an id it already holds. [UC1 4a]
R11. The client SHALL remove an event from the outbox only after the server has confirmed it. [UC1 5; UC3 4]
R12. IF the service is unreachable or refuses a send, THEN the events SHALL stay in the outbox, and the next send SHALL try again. [UC1 3a; UC3 4]
R13. `agentic-sdlc trace delivery` SHALL print the pending, delivered and lost counts and the age of the oldest undelivered event, and `refused` when the last send was refused. [UC2 2, 4; UC3 4]
R14. The lost count SHALL be the number of gaps in the sequence numbers the server has confirmed for the installation. [UC2 4]
R15. The server SHALL return a project's events only to an owner's token, and SHALL refuse every read with a developer's token. [UC4 2, 1a]
R16. The trace policy SHALL hold a local store switch, `keep` or `off`, shipped `keep`. [UC5 1a]
R17. WHILE the switch is `off`, the client SHALL keep no event under `.trace/events`, and the outbox SHALL hold an event only until it is confirmed. [UC5 2]
R18. The client SHALL find the service through an address in the trace policy. [UC1 3]

## 7. Implementation Decisions

- **A new record supersedes ADR-0024.** It states the central trace: events leave every installation anonymised; the service is append-only and owners-only; a project reads nothing back but narrow answers (PRD 9); the local store survives only as the outbox once switched off. ADR-0024's amendments that still hold (open runs, join keys, outcomes, canonical ids) are carried into it.
- **The server is the kit's, for now, behind a fixed contract** (Q6). The client-to-server contract (send a batch, confirm ids, read a day, enroll, revoke) is written down in the first ticket, and the server moves to its own repository later without a client change.
- **The host is the operator's later choice** (operator, 2026-12-05). This PRD makes the server runnable anywhere and tests it against a local instance; deploying it is an operator task after this PRD.
- **Tokens, not certificates.** A token per installation, sent over HTTPS, issued and revoked by an owner. A token says which project it may write; the service enforces the project on every event, so the client is never trusted to name it.
- **The id and the sequence number are the delivery contract.** The id gives exactly-once storage; the per-installation sequence number gives order and the lost count. The outbox is append-only until confirmation, so a crash between send and confirmation resends, never drops.
- **Ships `keep`** (operator, 2026-12-05). Switching the local store off waits for PRD 9, so that no consumer's risk rule or lane loses its data. The kit's own `/retro` keeps the owners' local copy until PRD 10.
- **The sender never blocks an emit.** It runs detached; an emit's cost is the anonymisation and one write.

## 8. Testing Decisions

- **External behaviour only:** what the server stores, what the client keeps, printed reports and exit statuses, against a local server on a fixture port.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *Delivery:* an emit is delivered, stored once, the outbox empties.
  2. *Unreachable:* with the server down, emits return at once and the outbox grows; once it is back, events arrive in order; a lost confirmation resends without a duplicate.
  3. *Auth:* unknown and revoked tokens refused; a token cannot write another project's events.
  4. *Owner read:* an owner token reads a project's events; a developer token reads none.
  5. *The switch:* with `off`, nothing stays under `.trace/events` after delivery; with `keep`, both.
  6. *The delivery report:* `lost: 0` and the oldest age; a gap left on purpose in a fixture is counted lost.
  7. *Kit-only:* bootstrap strips the server; the self-host suite holds it.
- **Numbers:** an emit with the service down returns within the same time as with it up (the suite compares both on the fixture); exactly once; `lost: 0`.

## 9. Alternatives Considered

- **Switch the local store off in this PRD** (option b, 2026-12-05). Lost: consumers' risk rule and lane would read nothing until PRD 9.
- **Deploy to a named host in this PRD** (option b, 2026-12-05). Lost: the host is the operator's later choice.
- **A local read-only copy for projects, instead of narrow questions** (2026-12-03, option c). Lost: the operator chose narrow questions.
- **An unanswered send blocks the work, or the lane** (the session's first recommendation on Q7). Lost: nothing blocks (operator, 2026-12-04).

## 10. Out of Scope

- The narrow questions and switching the local store `off`: PRD 9. *Later*, next.
- `/retro` over the central store: PRD 10. *Later*.
- Deploying the service to a host: an operator task after this PRD. *Later*.
- Moving the server to its own repository: *later*, soon after it runs (Q6).
- Deleting or expiring events in the central store. *Later*, reopened by a storage cost or a project's request.

## 11. Further Notes

- Depends on PRD-22 (D-05 PRD 7): the anonymised form, the project and instance ids. PRD 9 and PRD 10 depend on this PRD.
- D-05 decisions.md: 2026-12-02 (storage, access and streams), 2026-12-03 (who reads the central trace; narrow questions; the service authenticates every installation), Q6 (kit-only server, its own project later), Q7 (the send buffer; nothing blocks), Q8 (zero events lost and the delivery delay), 2026-12-05 (host later; ships `keep`).
- Ids: the area `central-trace` has no living spec, and no PRD not yet `done` uses `Area: central-trace`, so the ids are plain `R1` to `R18`. The first ticket that covers one creates `docs/specs/central-trace.md`, keeping these numbers.
