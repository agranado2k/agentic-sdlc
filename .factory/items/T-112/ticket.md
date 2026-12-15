---
id: T-112
type: ticket
title: "Port the trace writer: trace.sh emit forwards to agentic-sdlc trace emit"
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-15
deps: [T-107, T-108]
priority: 3
links:
  pr: "#1083"
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-14T17:09Z}
  - {stage: review, at: 2026-12-15T13:16Z}
  - {stage: qa, at: 2026-12-15T19:44Z}
  - {stage: done, at: 2026-12-15T19:44Z}
tests:
  commit: "902307e828ecb844c0ac0bbf214a2cead4ce1fcf"
  by: "agranado"
  at: 2026-12-15T13:04Z
review:
  outcome: approved
  commit: "87f49b1dfae7c3babf95d0a860e4ae9b92bc4331"
  by: "agranado"
  at: 2026-12-15T19:44Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T19:44Z
---

# T-112 · Port the trace writer: trace.sh emit forwards to agentic-sdlc trace emit

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- `agentic-sdlc trace emit` writes the event line the sh writer writes, with the same exit status, for every argument form the trace's suite drives.
- `sh scripts/trace.sh emit …` forwards its arguments to the program; every other trace subcommand stays in sh.
- With the program absent, `trace.sh emit` prints one line naming the install command and exits non-zero, writing no event.
- The sh writer's body is removed in the same release. This is the major shared-layer release from which consumers must install the program (operator, 2026-12-05): `VERSION` bumped, `UPDATING.md` entry, pinned transcripts re-captured, the release tagged.

## Acceptance

- The trace's existing suites pass with no file under the suite directory changed in the porting diff.
- A new case runs `trace.sh emit` with the program absent: the one-line message, a non-zero exit, no event written.
- The self-host suite is green with the release's tag.

Blocked by: T-107, T-108
Covers: R21, R22, R23
Test-tier: R21 suite
Test-tier: R22 suite
Test-tier: R23 suite
Accept-test: R21 tests/trace-program.test.sh::R21 trace-sh-emit-forwards-every-argument-form-to-the-program-and-only-emit
Accept-test: R21 tests/trace-program.test.sh::R21 the-program-trace-emit-writes-the-sh-writers-event-and-status
Accept-test: R22 tests/trace-program.test.sh::R22 trace-sh-emit-with-the-program-absent-names-the-install-command
Accept-test: R23 tests/trace-program.test.sh::R23 the-existing-trace-suites-pass-against-the-forwarding-trace-sh
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
