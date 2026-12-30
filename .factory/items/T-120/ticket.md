---
id: T-120
type: ticket
title: Port risk.sh and ruling.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-30
deps: [T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-30T15:45Z}
  - {stage: review, at: 2026-12-30T15:45Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
tests:
  commit: "0c5ef64c66c2dcd7998b3e51a52d3770104354d3"
  by: "agranado"
  at: 2026-12-27T14:47Z
links:
  pr: "#1154"
review:
  outcome: approved
  commit: "37e0cdafe80e763d5fa9221535a23575354d00ad"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-120 · Port risk.sh and ruling.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 3 opens. `agentic-sdlc risk` prints the same closed tokens (`effective:`, `planner:`, `rule:`, `area:`, `switch:`), records the same one `risk.judge` per PR, head and verdict, reads its thresholds and the kill switch at the base, and fails closed to `high` on every unknown, as the risk rule did.
- `agentic-sdlc ruling` records rulings as the ruling recorder did, with `--unruled` and `--defaults`, the same `by` attribution from the agent-harness marker, and the same exits 2 and 4.
- The kit wrappers that point these two at the kit's policy keep working unchanged.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-120.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The kill-switch cases, the trip marker among them, pass against the forward.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-risk-ruling.test.sh::R1 each-tools-existing-suite-passes-against-the-forward
Accept-test: R1 tests/port-risk-ruling.test.sh::R1 the-landing-scripts-suite-passes-against-the-forward
Accept-test: R2 tests/port-risk-ruling.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-risk-ruling.test.sh::R2 the-inventory-lists-each-tool-rust-and-holds-the-tree
Accept-test: R3 tests/port-risk-ruling.test.sh::R3 the-programs-risk-prints-and-records-what-the-sh-rule-did
Accept-test: R3 tests/port-risk-ruling.test.sh::R3 the-programs-ruling-prints-and-records-what-the-sh-recorder-did
Accept-test: R3 tests/port-risk-ruling.test.sh::R3 each-tools-forward-gives-what-the-program-gives
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
