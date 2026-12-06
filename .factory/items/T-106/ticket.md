---
id: T-106
type: ticket
title: The agentic-sdlc program carries the kit and bootstraps a project
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-06
deps: []
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-06T00:15Z}
  - {stage: review, at: 2026-12-06T00:39Z}
  - {stage: qa, at: 2026-12-06T02:36Z}
  - {stage: done, at: 2026-12-06T02:37Z}
links:
  pr: "#1056"
tests:
  commit: "384711e29351f5c785504f5b68c7fc93669c73e6"
  by: "agranado"
  at: 2026-12-06T00:03Z
review:
  outcome: approved
  commit: "6ee9cac"
  by: "agranado"
  at: 2026-12-06T02:36Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-06T02:37Z
---

# T-106 · The agentic-sdlc program carries the kit and bootstraps a project

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- First, a decision record that states the sh-and-git rule (the kit's core needs only sh and git), why it held, and that the kit now ships one Rust program; the kit's manual ("What this repo is") and the README change with it. The rule has no record of its own today; D-05 names ADR-0001 by mistake, and the D-05 brief and decisions are corrected in the same change.
- A Rust program, `agentic-sdlc`, built from this repository, whose version is the shared layer's version.
- `agentic-sdlc version` prints that version.
- The program carries the kit's files for its version, embedded at build time.
- `agentic-sdlc bootstrap` unpacks those files to a temporary directory and runs their own `bootstrap.sh`; bootstrap itself is not ported.
- A CI job runs `cargo test` beside the sh suites; every behaviour is still asserted by an sh suite driving the built program.

## Acceptance

- A suite builds one project with `agentic-sdlc bootstrap` and one with `sh bootstrap.sh` from the same tree, as the kit demo's fixture does, and they are identical file for file.
- The same suite asserts `agentic-sdlc version` prints the version in `VERSION`.
- The decision record is indexed, and the docs gate passes.

Covers: R3, R5
Test-tier: R3 suite
Test-tier: R5 suite
Accept-test: R3 tests/program.test.sh::R3 version-prints-the-shared-layer-version
Accept-test: R5 tests/program.test.sh::R5 bootstrap-matches-sh-bootstrap-file-for-file
Tier: planner
Confidence: medium
Label: none
Risk: high unclear
Risk-confidence: medium
