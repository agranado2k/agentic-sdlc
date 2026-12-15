---
id: T-110
type: ticket
title: agentic-sdlc update replaces the program on a yes, checking its checksum
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-15
deps: [T-106, T-109]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-14T17:11Z}
  - {stage: review, at: 2026-12-14T18:20Z}
  - {stage: qa, at: 2026-12-15T19:44Z}
  - {stage: done, at: 2026-12-15T19:44Z}
tests:
  commit: "36152f00"
  by: "agranado"
  at: 2026-12-14T17:09Z
links:
  pr: "#1080"
review:
  outcome: approved
  commit: "beb1d11074ced1cf97544de1221e0094d82a226b"
  by: "agranado"
  at: 2026-12-15T19:44Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T19:44Z
---

# T-110 · agentic-sdlc update replaces the program on a yes, checking its checksum

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- `agentic-sdlc update` prints the releases between the project's version and the newest, their notes and the migrations each carries, and changes nothing before the developer answers `yes`.
- On `yes` it downloads the new program, checks it against `SHA256SUMS`, and replaces itself only when it matches; a mismatch replaces nothing and changes nothing else.
- A project older than the first release that ships the program: it names the last release whose `UPDATING.md` recipe applies by hand, and stops.

## Acceptance

- Against a fake local feed of releases N to N+2: the listing; nothing changed on any answer but `yes`; a bad checksum leaves the program unchanged; a good one replaces it; a project before the first program release gets the named recipe and a stop.

Blocked by: T-106, T-109
Covers: R16, R17, R20
Test-tier: R16 suite
Test-tier: R17 suite
Test-tier: R20 suite
Accept-test: R16 tests/update.test.sh::R16 update-lists-releases-notes-and-migrations-before-asking
Accept-test: R16 tests/update.test.sh::R16 update-any-answer-but-yes-changes-nothing
Accept-test: R17 tests/update.test.sh::R17 update-on-a-yes-replaces-the-program-with-the-checked-file
Accept-test: R17 tests/update.test.sh::R17 update-refuses-a-checksum-mismatch-keeping-the-program
Accept-test: R17 tests/update.test.sh::R17 update-refuses-a-failed-download-keeping-the-program
Accept-test: R17 tests/update.test.sh::R17 update-refuses-a-download-url-outside-the-forge-releases
Accept-test: R20 tests/update.test.sh::R20 update-names-the-by-hand-recipe-for-a-pre-program-project-and-stops
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
