---
id: T-113
type: ticket
title: The port inventory lists every sh tool the kit ships, its wave and its state
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-20
deps: [T-112]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-15T20:19Z}
  - {stage: review, at: 2026-12-20T16:12Z}
  - {stage: qa, at: 2026-12-20T16:12Z}
  - {stage: done, at: 2026-12-20T16:12Z}
tests:
  commit: "d078b5e05bdce31dc3cc6d4e216217f4c300c0fc"
  by: "agranado"
  at: 2026-12-15T19:45Z
links:
  pr: "#1094"
review:
  outcome: approved
  commit: "4f78f1a4048ee7d99f5881ca8d1ca0d809596be9"
  by: "agranado"
  at: 2026-12-20T16:12Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-20T16:12Z
---

# T-113 · The port inventory lists every sh tool the kit ships, its wave and its state

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- First, the decisions the PRD leaves open that shape every port ticket, recorded in the inventory's header and the area's living spec:
  - A sourced library cannot become a forward while an sh tool still sources it, so each library is ported in the ticket that ports its last sh sourcer: the guards library with the lens slicer (wave 4, not wave 1 as the PRD lists it), the budget library with the agent dispatcher, the tier resolver with its kit wrapper after both dispatchers, the adapter's hook library with the adapter's hooks, the requirement grammar library with the docs gate, and the manifest library with bootstrap. The operator confirms or reorders.
  - Whether the kit-only tools no wave names (the thin kit wrappers, the price refresher, the ruleset drift check, the kit's mutation measurement) are listed, and whether the node-ts adapter's mutation scripts, which ship, join wave 5.
  - The forward's exact form: one line that runs the program's subcommand for the tool, which the inventory suite recognises as "no sh body".
- The living spec for the area `port` is created, keeping the PRD's ids R1 to R10, and the glossary gains **forward**, **port inventory** and **policy-file parser**.
- One data file, the port inventory, lists every sh tool the kit ships (scripts, sourced libraries, git hooks, the adapter's hooks, bootstrap) with its wave and its state, `sh` or `rust`. Every tool reads `sh` today; the trace writer's tool stays `sh` until its readers are ported.
- An inventory suite fails naming the tool when a tool listed `rust` carries anything but the forward, or when a shipped sh tool is missing from the inventory.
- The inventory is kit-only: bootstrap strips it, and the self-host suite holds that.

## Acceptance

- The inventory suite passes on the kit as it stands, fails naming the tool on a fixture tree with a `rust` tool that still has an sh body, and fails naming the tool on a fixture tree with an unlisted shipped sh tool.
- The self-host suite passes, with the inventory absent from a bootstrapped project.
- The living spec and the glossary terms exist, and the docs gate passes.

Blocked by: T-112
Covers: R7, R8
Test-tier: R7 suite
Test-tier: R8 suite
Accept-test: R7 tests/port-inventory.test.sh::R7 the-kit-inventory-lists-every-shipped-sh-tool-and-the-checker-passes
Accept-test: R7 tests/port-inventory.test.sh::R7 every-row-names-a-wave-1-to-6-or-keep-and-a-state-sh-or-rust
Accept-test: R7 tests/port-inventory.test.sh::R7 the-rulings-place-each-named-tool-in-its-wave
Accept-test: R7 tests/port-inventory.test.sh::R7 a-listed-tool-no-longer-in-the-tree-is-named-stale
Accept-test: R7 tests/port-inventory.test.sh::R7 the-inventory-its-checker-and-its-suite-are-kit-only
Accept-test: R8 tests/port-inventory.test.sh::R8 a-rust-tool-that-still-carries-an-sh-body-is-named
Accept-test: R8 tests/port-inventory.test.sh::R8 a-rust-tool-whose-file-is-the-forward-passes
Accept-test: R8 tests/port-inventory.test.sh::R8 a-rust-library-of-function-forwards-and-assignments-passes
Accept-test: R8 tests/port-inventory.test.sh::R8 an-unlisted-shipped-sh-tool-is-named
Accept-test: R8 tests/port-inventory.test.sh::R8 policy-files-templates-suites-and-ignored-files-need-no-row
Tier: planner
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
