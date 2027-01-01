---
id: T-127
type: ticket
title: Port root-guard.sh and the pre-commit and pre-push git hooks to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T00:35Z}
  - {stage: review, at: 2027-01-01T00:39Z}
  - {stage: qa, at: 2027-01-01T02:16Z}
  - {stage: done, at: 2027-01-01T02:16Z}
links:
  pr: "#1174"
tests:
  commit: "54856347694e80501eb85b1582b042faa27e7041"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "72824c1959e5247797edd8bf97a44bc4a45eadff"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr passed and the verifier, on the author's own provider, passed at the final head (#1174)"
  at: 2027-01-01T02:16Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1174 landed, QA suites green on main"
  at: 2027-01-01T02:16Z
---

# T-127 · Port root-guard.sh and the pre-commit and pre-push git hooks to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Wave 5 opens with the guards that keep work out of the root checkout, which a sibling PRD changes next.
- `agentic-sdlc root-guard` reads the agent harness's hook input and refuses the same edits, commands and held files with the same messages and exits; the harness settings keep calling the same command.
- The pre-commit and pre-push hooks become forwards in place: the same refusals, the same held-file tripwire, the same bypass variables, and the docs gate still run before a push.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-127.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The root guard's and the acceptance tripwires' suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-hooks.test.sh::R1 the-root-guards-and-the-acceptance-tripwires-suites-pass-against-the-forward
Accept-test: R1 tests/port-hooks.test.sh::R1 each-other-suite-that-drives-or-reads-the-hooks-passes-against-the-forward
Accept-test: R2 tests/port-hooks.test.sh::R2 each-hooks-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-hooks.test.sh::R2 the-inventory-lists-each-hook-rust-and-holds-the-tree
Accept-test: R2 tests/port-hooks.test.sh::R2 the-harness-settings-call-the-root-guard-with-the-same-command
Accept-test: R2 tests/port-hooks.test.sh::R2 the-fragment-names-each-moved-hook-and-self-host-stays-green
Accept-test: R3 tests/port-hooks.test.sh::R3 the-programs-root-guard-prints-the-sh-hooks-lines-and-statuses
Accept-test: R3 tests/port-hooks.test.sh::R3 the-programs-pre-commit-prints-the-sh-hooks-lines-and-statuses
Accept-test: R3 tests/port-hooks.test.sh::R3 the-programs-pre-push-prints-the-sh-hooks-lines-and-statuses
Accept-test: R3 tests/port-hooks.test.sh::R3 each-hooks-forward-gives-what-the-program-gives
Accept-test: R3 tests/port-hooks.test.sh::R3 git-runs-each-forward-as-its-hook
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
