---
id: T-111
type: ticket
title: update runs each release's migration on a review branch and stops on an edited shared-layer file
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-20
deps: [T-110]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-15T20:19Z}
  - {stage: review, at: 2026-12-15T21:37Z}
  - {stage: qa, at: 2026-12-20T16:13Z}
  - {stage: done, at: 2026-12-20T16:13Z}
tests:
  commit: "be219f002073c21e46327878244717cd4b8c8e6a"
  by: "agranado"
  at: 2026-12-15T19:45Z
links:
  pr: "#1096"
review:
  outcome: approved
  commit: "39e11a9f266194aa4a9e7d88763c988498ef82d2"
  by: "agranado"
  at: 2026-12-20T16:13Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-20T16:13Z
---

# T-111 · update runs each release's migration on a review branch and stops on an edited shared-layer file

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- Once the program has replaced itself, `update` creates a branch named for the new version and runs each release's migration in version order on it, committing each separately, and prints the branch for review.
- A migration copies its release's shared-layer files and makes its own changes; migrations are code carried in the program.
- If a shared-layer file a migration would overwrite differs from the copy its old release shipped, the migration stops, names the file, shows the difference and commits nothing for that migration; the branch keeps the migrations done before it.

## Acceptance

- Against a fake feed with one migration per release: two migrations committed in order on the new branch; with one shared-layer file edited by hand, a stop at that file, named, with its difference shown and no commit for that migration.

Blocked by: T-110
Covers: R18, R19
Test-tier: R18 suite
Test-tier: R19 suite
Accept-test: R18 tests/update-migrate.test.sh::R18 update-commits-each-release-migration-in-order-on-a-new-branch
Accept-test: R19 tests/update-migrate.test.sh::R19 update-stops-at-an-edited-shared-layer-file-naming-it-and-its-difference
Tier: implementer
Confidence: medium
Label: none
Risk: high unclear
Risk-confidence: medium
