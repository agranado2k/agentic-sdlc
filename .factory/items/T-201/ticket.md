---
id: T-201
type: ticket
title: The platform and checksum test helpers move into the shared test harness
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-26T18:42Z}
  - {stage: review, at: 2026-12-26T19:23Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1131"
review:
  outcome: approved
  commit: "b5bccaec5c59877367ee48ea3b1092f02baf49a5"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-201 · The platform and checksum test helpers move into the shared test harness

## Behaviour

The update, install and install-edges suites each carry their own copy of the same platform and checksum helpers: host_platform in two of them, sha256_of in all three. This ticket moves both helpers into the shared test harness and has each suite use them from there.

- The shared test harness defines host_platform and sha256_of, behaving as the copies do today.
- The update, install and install-edges suites define neither and use the harness's.
- The update and install suites are held approved acceptance tests (T-110 and T-108), so this change trips the acceptance guard. The operator must re-approve their tests before it can land.

## Acceptance

- Oracle: `sh tests/update.test.sh && sh tests/install.test.sh && sh tests/install-edges.test.sh` exits 0, each with no definition of either helper of its own.
- The operator records the re-approval of T-110's and T-108's tests at the change's commit, and the acceptance guard passes on the PR.

Tier: mechanical
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
