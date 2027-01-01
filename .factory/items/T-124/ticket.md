---
id: T-124
type: ticket
title: Port skill-dispatch.kit.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-115, T-105]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T01:57Z}
  - {stage: review, at: 2027-01-01T15:16Z}
  - {stage: qa, at: 2027-01-01T19:21Z}
  - {stage: done, at: 2027-01-01T19:21Z}
tests:
  commit: "7e7547cf4e6373e6aaef4721f59e580d5cf411ed"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1186"
review:
  outcome: approved
  commit: "6e423671210c828756c84dc892ba6f3cf5debc66"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1186)"
  at: 2027-01-01T19:21Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1186 landed, QA suites green on main"
  at: 2027-01-01T19:21Z
---

# T-124 · Port skill-dispatch.kit.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc skill-dispatch` dispatches a skill as the skill dispatcher did: the same tier and stamp precedence, `--dry-run`, the staged review and verifier contracts, the hand-back with exit 3, the cheap-first cascade with `--rung-done`, `--deliver` and `--restart`, and the verifier's exit 6.
- It asks the tier resolver, still in sh, through its command line rather than sourcing it.
- R10's review replay before and after this port is waived (operator, 2026-12-31): one run is 334 model sessions, no baseline run exists, and the replay has no checked judge to score recall. The port is held by its suites' comparison with the sh tool instead.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-124.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The cascade, phase, verifier and dispatched-review suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115, T-105
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-skill-dispatch.test.sh::R1 each-suite-that-drives-the-dispatcher-passes-against-the-forward
Accept-test: R2 tests/port-skill-dispatch.test.sh::R2 the-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-skill-dispatch.test.sh::R2 the-program-asks-the-tier-resolver-through-its-command-line-never-sources-it
Accept-test: R2 tests/port-skill-dispatch.test.sh::R2 the-inventory-lists-the-tool-rust-and-holds-the-tree
Accept-test: R3 tests/port-skill-dispatch.test.sh::R3 the-programs-skill-dispatch-kit-prints-the-sh-tools-lines-statuses-and-staged-files
Accept-test: R3 tests/port-skill-dispatch.test.sh::R3 the-forward-gives-what-the-program-gives
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
