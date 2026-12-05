---
id: T-153
type: ticket
title: trace key export and import share the project key between developers
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-152]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-153 · trace key export and import share the project key between developers

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc trace key export` prints the project key held in the trace directory.
- `agentic-sdlc trace key import` reads a key and stores it in the trace directory.
- Replacing a key already held: the import says the old key's ids will not match the new key's, and replaces it only on the answer `yes`; any other answer keeps the old key and exits non-zero.
- The key is never written to a tracked file; the kit adds no key service.

## Acceptance

- Suite, with two fixture installations of one project: export from the first, import into the second, and both give the same id for `pr:#57`; two installations with different keys give different ids; an import over a held key changes nothing on `no` and replaces it on `yes`, with the warning each time; after export and import no tracked file in either installation holds the key.

Blocked by: T-152
Covers: R9, R10, R11
Test-tier: R9 suite
Test-tier: R10 suite
Test-tier: R11 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
