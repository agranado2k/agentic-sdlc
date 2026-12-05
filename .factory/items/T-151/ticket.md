---
id: T-151
type: ticket
title: Every emitted event carries kit, program, stream, instance and project under schema 2
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-150, T-116]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-151 · Every emitted event carries kit, program, stream, instance and project under schema 2

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc trace emit`, and `trace.sh emit` forwarding to it, adds `kit` (the shared-layer version), `program` (the program's version), `stream`, `instance` and `project` to every event and writes it under schema 2, as the schema-2 decision record fixes.
- `stream` is `kit` for an event the kit's tools write and `factory` for one the factory writes, told apart as the decision record says.
- An installation with no instance id: the first emit mints a random one and keeps it in the trace directory; later emits reuse it.
- A project with no project id: the first emit mints a random one, writes it to the project's trace policy, or to the factory's project manifest in a factory project, read there as a value the factory defines through the policy reader, and says on stderr, once, that the change must be committed. Later emits reuse it.
- Events already in the trace are never rewritten.

## Acceptance

- Suite, on a fixture project with a trace configured: an emit writes one schema-2 event carrying the five fields with the expected values; a second emit reuses the same instance and project ids; the project id appears in the trace policy as an uncommitted change with the stderr line, and in the manifest instead in a fixture factory project; the instance id is in the trace directory and in no tracked file; a factory-stream emit writes `stream=factory`.
- Schema-1 events written before the first schema-2 emit are byte-identical afterwards, and every reader reads both.
- The trace's existing suites pass.

Blocked by: T-150, T-116
Covers: R1, R3, R4, R5, R6
Test-tier: R1 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high irreversible
Risk-confidence: medium
