---
id: T-130
type: ticket
title: Port check.sh and requirement.lib.sh to the program
parent: PRD-18
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-115, T-116, T-117, T-118, T-121, T-124]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-130 · Port check.sh and requirement.lib.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc check` is the docs gate's wrapper: it runs the Node docs harness when node is present, and when it is absent runs the reduced POSIX-form checks in the program and says so, with the same findings and exits.
- The requirement grammar library, whose last sh caller is the docs gate, is removed; the program's grammar serves every ported caller.
- The Node docs harness itself stays in Node.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-130.md`, names each listed path it moves; wave D's release ticket, T-189, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The docs gate's own suites and the docs demo pass unchanged, with node present and with node absent.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115, T-116, T-117, T-118, T-121, T-124
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-docs-gate.test.sh::R1 each-other-suite-that-drives-the-gate-or-reads-the-library-passes
Accept-test: R1 tests/port-docs-gate.test.sh::R1 the-docs-gates-own-suites-and-the-docs-demo-pass-with-node
Accept-test: R1 tests/port-docs-gate.test.sh::R1 the-docs-gates-own-suites-pass-with-no-node-on-path
Accept-test: R2 tests/port-docs-gate.test.sh::R2 the-fragment-names-both-moved-files-and-self-host-is-green
Accept-test: R2 tests/port-docs-gate.test.sh::R2 the-gates-file-is-the-forward-and-with-no-program-names-the-install
Accept-test: R2 tests/port-docs-gate.test.sh::R2 the-inventory-lists-both-rust-and-holds-the-tree
Accept-test: R2 tests/port-docs-gate.test.sh::R2 the-requirement-library-is-a-function-forward-that-keeps-its-patterns
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-gates-forward-gives-what-the-program-gives
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-programs-full-gate-runs-the-node-harness-and-relays-it
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-programs-reduced-gate-finds-what-the-sh-gate-found-without-node
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-programs-reduced-gate-reads-its-config-at-the-base-and-fails-closed
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-requirement-librarys-covers-reader-takes-and-refuses-what-it-did
Accept-test: R3 tests/port-docs-gate.test.sh::R3 the-requirement-librarys-readers-read-what-the-sh-library-read
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
