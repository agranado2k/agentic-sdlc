---
id: T-152
type: ticket
title: trace anonymise replaces subjects with keyed ids, and trace reveal turns an id back
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-150]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-152 · trace anonymise replaces subjects with keyed ids, and trace reveal turns an id back

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc trace anonymise <events file>` prints each event's sent form with its subjects and related subjects replaced by their ids, `pr:#57` becoming `pr:` and an id; the rest of the field set is the next anonymiser ticket's.
- A private value's id is a keyed hash of the value under the project key, in the shape the schema-2 decision record fixes.
- An installation with no project key: the first anonymisation mints one in the trace directory and warns on stderr, at most once a calendar day, that its ids will not match the project's other developers until the key is imported.
- Each value given an id is recorded with it in the id map in the trace directory.
- `agentic-sdlc trace reveal <id>` prints the value the id map holds for it, or `unknown` and exits 1.

## Acceptance

- Suite, with an injectable clock, on fixture events: the same subject gives the same id in two runs and in two events; a key minted on the first run, with one warning that day and none on a second run the same day, one again the next day; `reveal` prints the original subject for every id printed, and `unknown` with exit 1 for an id the map lacks; the key and the map are in the trace directory and in no tracked file.

Blocked by: T-150
Covers: R7, R8, R12, R17
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R12 suite
Test-tier: R17 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high security
Risk-confidence: high
