---
id: T-126
type: ticket
title: Port agents.lib.sh and agents.kit.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-02
deps: [T-124, T-125]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T22:17Z}
  - {stage: review, at: 2027-01-01T23:45Z}
  - {stage: qa, at: 2027-01-02T02:28Z}
  - {stage: done, at: 2027-01-02T02:28Z}
tests:
  commit: "9da3514e2be9fce3973fd74aa5d4c8f98909e18a"
  by: "agranado"
  at: 2027-01-01T20:51Z
links:
  pr: "#1197"
review:
  outcome: approved
  commit: "411e5c49cffd6cf88d2e45cfe233a08d72cbc1ff"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1197)"
  at: 2027-01-02T02:28Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1197 landed, QA suites green on main"
  at: 2027-01-02T02:28Z
---

# T-126 · Port agents.lib.sh and agents.kit.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc agents-lib`, the name ruling 5 gives `scripts/agents.lib.sh`, resolves a tier and an optional domain to a model as the tier resolver did, with `--model`, `--harness`, `--ids` and `--session-cap`, the same fallback walk, the same warnings and exits, and the agents policy read through the policy-file parser: a line that is no assignment is refused with exit 78 and never run.
- The kit's resolver wrapper, which sources the resolver, moves with it as `agentic-sdlc agents-kit`: the session-model and unreachable-model walk behave as before. A policy it refuses ends a verifier dispatch with that 78, never recorded as an unavailable verifier.
- No sh tool, and no step of the program, sources the resolver any more. Its file stays sourceable all the same (ruling 2), because the existing suites source it: `resolve_tier`, `agents_tier_names` and `agents_split_harness` stay, each one line calling the program, and answer a caller that sources them as before, one that exports nothing included. Its other functions go.
- The budget library, which stays sh (ruling 11), read the agents policy by sourcing the resolver. It reads that policy itself, by the same order, with a program on PATH or none; left as it is, every budget number a project set would become the default in silence.
- The resolver's file is both sourced and run, so the inventory's checker gains the one shape that fits it and still names an sh body. This closes wave 4, the budget library apart; the kit's wrapper stays listed in wave 6.
- R10's review replay before and after this port is waived (operator, 2026-12-31): one run is 334 model sessions, no baseline run exists, and the replay has no checked judge to score recall. The port is held by its suites' comparison with the sh tool instead.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-126.md`, names each listed path it moves, the budget library among them; wave C's release ticket, T-188, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff but for the one check the next line names, which the PR's check table states.
- The tier, roster and verifier suites pass unchanged, but for one check of the tier suite, which no forward can pass: "the bridge asks the resolver's agents_split_harness: the value it says crosses is left unbridged" appends its own function to a copy of the resolver and expects the kit's wrapper to source it. The porting diff drops or rewrites that check, its one change under the suite directory.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-124, T-125
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-agents.test.sh::R1 the-tier-roster-and-verifier-suites-pass-against-the-forward
Accept-test: R1 tests/port-agents.test.sh::R1 each-other-suite-that-sources-the-resolver-or-its-callers-passes-against-the-forward
Accept-test: R1 tests/port-agents.test.sh::R1 each-other-suite-that-runs-the-resolver-passes-against-the-forward
Accept-test: R2 tests/port-agents.test.sh::R2 each-file-is-the-forward-its-sh-body-gone-and-with-no-program-names-the-install
Accept-test: R2 tests/port-agents.test.sh::R2 no-caller-is-left-on-a-variable-the-sourced-resolver-set
Accept-test: R2 tests/port-agents.test.sh::R2 every-tool-that-asks-the-resolver-runs-it-and-never-sources-it
Accept-test: R2 tests/port-agents.test.sh::R2 the-inventory-lists-each-tool-rust-and-still-names-an-sh-body
Accept-test: R2 tests/port-agents.test.sh::R2 the-fragment-names-each-moved-file-and-self-host-is-green
Accept-test: R3 tests/port-agents.test.sh::R3 the-programs-resolver-prints-the-sh-resolvers-lines-and-statuses
Accept-test: R3 tests/port-agents.test.sh::R3 the-programs-kit-wrapper-prints-the-sh-wrappers-lines-and-statuses
Accept-test: R3 tests/port-agents.test.sh::R3 each-forward-gives-what-the-program-gives
Accept-test: R3 tests/port-agents.test.sh::R3 a-policy-line-that-is-no-assignment-is-refused-and-never-run
Accept-test: R3 tests/port-agents.test.sh::R3 the-sourced-form-answers-as-the-sh-library-did
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
