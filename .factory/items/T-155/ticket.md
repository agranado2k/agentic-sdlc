---
id: T-155
type: ticket
title: Write trace identity's consumer notes and update fixture for its wave's release
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-150, T-151, T-152, T-153, T-154]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-155 · Write trace identity's consumer notes and update fixture for its wave's release

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- The schema-2 writer, the readers, the anonymiser, `key` and `reveal` reach consumers in wave D's release (T-189) under ADR-0053; this ticket no longer bumps. Each of T-150 to T-154 that moves a listed path carries its own fragment (ADR-0053 clause 1); this ticket writes PRD-22's consumer notes as one more, `.unreleased/T-155.md`: `Non-manifest:` lines for the trace policy template's change, and the prose T-189 folds into `UPDATING.md`.
- That prose tells a consumer that the first emit after updating mints the project id and that it must be committed, and how a project's developers share the project key with `trace key export` and `import`.
- The consumer's trace policy template documents the project id it will hold.
- R18 is met when T-189, the release that folds this fragment, lands and is tagged.

## Acceptance

- The self-host suite is green, reporting each shared-layer file PRD-22 moved `unreleased:` under its ticket's fragment; the docs gate passes.
- A consumer fixture updated from the latest tag to this ticket's head mints its project id on the first emit and reads its schema-1 history beside the new events.

Blocked by: T-150, T-151, T-152, T-153, T-154
Covers: R18
Test-tier: R18 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
