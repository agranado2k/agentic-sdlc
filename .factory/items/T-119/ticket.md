---
id: T-119
type: ticket
title: "Port trace.sh to the program: every reader and the run registry"
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-30
deps: [T-112, T-115]
priority: 3
links:
  pr: "#1156"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-27T16:34Z}
  - {stage: review, at: 2026-12-27T17:29Z}
  - {stage: qa, at: 2026-12-30T20:31Z}
  - {stage: done, at: 2026-12-30T20:31Z}
tests:
  commit: "3be80b7b7943c58a4054d24db456c7e021d32e51"
  by: "agranado"
  at: 2026-12-30T19:13Z
review:
  outcome: approved
  commit: "9e90e84a833eedfb80b172b941194e0918545f4a"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr and verifier on #1156"
  at: 2026-12-30T20:31Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1156 landed, QA suites green on main"
  at: 2026-12-30T20:31Z
---

# T-119 · Port trace.sh to the program: every reader and the run registry

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 2: every trace subcommand the writer's port left in sh moves to the program: `begin`, `end`, `blob`, `show`, `summary`, `export`, `verify`, `dir`, `stack`, `runs`, `current`, `id`, `record` and `outcomes`, with the same output, the same exits (1 for `verify`'s verdict, 2 a caller error, 3 a schema the reader cannot judge) and the same files written.
- The open-run registry and the trace store keep their on-disk format, so a trace written before the release reads the same after it.
- The trace policy, and the kit's twin with its price table, are read through the policy-file parser.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-119.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The trace's suites, the hooks' trace cases and the outcome recorder's suite pass unchanged.
- A trace written by the previous release is read by the new one with the same `verify` verdict.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-112, T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-trace.test.sh::R1 the-trace-suites-pass-against-the-forward
Accept-test: R2 tests/port-trace.test.sh::R2 trace-sh-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-trace.test.sh::R2 the-inventory-lists-trace-sh-rust-and-holds-the-tree
Accept-test: R3 tests/port-trace.test.sh::R3 the-programs-trace-readers-print-the-sh-readers-lines-and-statuses
Accept-test: R3 tests/port-trace.test.sh::R3 the-program-reads-the-trace-policy-through-the-policy-parser
Accept-test: R3 tests/port-trace.test.sh::R3 the-programs-run-verbs-keep-the-sh-registry-and-stacks
Accept-test: R3 tests/port-trace.test.sh::R3 a-trace-written-by-the-previous-release-reads-the-same
Accept-test: R3 tests/port-trace.test.sh::R3 the-forward-gives-what-the-program-gives
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
