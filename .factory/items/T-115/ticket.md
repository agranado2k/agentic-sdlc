---
id: T-115
type: ticket
title: Port failure-signature.sh, coverage.sh and check-table.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-27
deps: [T-114, T-185]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-26T18:32Z}
  - {stage: review, at: 2026-12-27T14:47Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
tests:
  commit: "dd108f579ae10114dc1c796b6e8487bea65ee177"
  by: "agranado"
  at: 2026-12-26T17:31Z
links:
  pr: "#1129"
review:
  outcome: approved
  commit: "97805c85e5890e2aa214385b2557abfcf2e2c59c"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-115 · Port failure-signature.sh, coverage.sh and check-table.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 1, guards and gates, opens with the three smallest tools, so the first port shows the pace for the rest.
- `agentic-sdlc failure-signature`, `agentic-sdlc coverage` and `agentic-sdlc check-table` take the same arguments, read the same inputs and print the same lines with the same exit statuses as the sh tools, including the ids-only output and the refusal exits.
- The coverage check and the check-table check read the requirement grammar from the program; the sh grammar library stays for its remaining sh callers until its own port.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-115.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The PR records the time the port took, so the later waves can be resized (the PRD's pace note).
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-114, T-185
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-first-tools.test.sh::R1 each-tools-existing-suite-passes-against-the-forward
Accept-test: R2 tests/port-first-tools.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-first-tools.test.sh::R2 the-inventory-lists-each-tool-rust-and-holds-the-tree
Accept-test: R3 tests/port-first-tools.test.sh::R3 the-programs-failure-signature-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-first-tools.test.sh::R3 the-programs-coverage-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-first-tools.test.sh::R3 the-programs-check-table-prints-the-sh-tools-lines-and-statuses
Accept-test: R3 tests/port-first-tools.test.sh::R3 each-tools-forward-gives-what-the-program-gives
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
