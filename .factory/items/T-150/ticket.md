---
id: T-150
type: ticket
title: Trace readers judge schema 1 and schema 2, under a recorded schema-2 decision
parent: PRD-22
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-112, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T03:23Z}
  - {stage: review, at: 2027-01-01T03:34Z}
  - {stage: qa, at: 2027-01-01T04:30Z}
  - {stage: done, at: 2027-01-01T04:30Z}
tests:
  commit: "f8203f8c4541b9d97bb32ebc3680f4047920c162"
  by: "agranado"
  at: 2026-12-31T20:30Z
links:
  pr: "#1177"
review:
  outcome: approved
  commit: "ab5add8881b755e5d5842b167e64581dd36aacca"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1177)"
  at: 2027-01-01T04:30Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1177 landed, QA suites green on main"
  at: 2027-01-01T04:30Z
---

# T-150 · Trace readers judge schema 1 and schema 2, under a recorded schema-2 decision

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- First, a decision record for trace schema 2, amending the trace's record as a new one (the trace's record is at its cap): the five new fields `kit`, `program`, `stream`, `instance` and `project` and their shapes; how an event says its schema when the trace directory already names schema 1, given that events written before schema 2 are never rewritten; how an emit is known to be the factory's rather than the kit's, since the factory's own tools sit outside this repository; the shapes of the project id, the instance id and a private value's id; the keyed hash and the project key's length; and where the instance id, the project key and the id map live in the trace directory. Every later ticket of this PRD builds to it.
- The area's living spec, `trace-identity`, is created keeping the PRD's numbers `R1` to `R18`, and the glossary gains stream, instance id, project id, project key, id map and sent form.
- Every trace reader (show, summary, export, verify, the record readers and the outcome recorder, and through them the risk rule and `/retro`) reads a trace holding schema-1 and schema-2 events side by side, and judges both.
- A schema this reader cannot judge still exits 3, as today: export refuses, summary marks its first line, verify names no line.

## Acceptance

- A suite builds a fixture trace with schema-1 events and schema-2 events (the five fields present) in one directory: show, summary, export, verify and record read every event, and the trace's existing suites pass unchanged.
- A fixture naming a schema past 2 still exits 3 from each reader that does today.
- The decision record is indexed, the living spec exists with `R1` to `R18`, and the docs gate passes.

Blocked by: T-112, T-119
Covers: R2
Test-tier: R2 suite
Accept-test: R2 tests/trace-schema.test.sh::R2 verify-judges-a-trace-holding-schema-1-and-schema-2-events
Accept-test: R2 tests/trace-schema.test.sh::R2 show-summary-and-export-read-every-event-of-both-schemas
Accept-test: R2 tests/trace-schema.test.sh::R2 the-record-readers-and-the-outcome-recorder-count-schema-2-events-as-schema-1-events
Accept-test: R2 tests/trace-schema.test.sh::R2 a-schema-past-2-still-exits-3-where-it-does-today-and-schema-2-does-not
Accept-test: R2 tests/trace-schema.test.sh::R2 the-schema-2-decision-is-indexed-and-the-trace-identity-spec-holds-r1-to-r18
Tier: planner
Confidence: high
Label: none
Risk: high unclear
Risk-confidence: medium
