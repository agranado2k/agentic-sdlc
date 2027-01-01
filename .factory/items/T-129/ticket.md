---
id: T-129
type: ticket
title: Port worktree-cleanup.sh, task.sh, catalogue.sh, mutation-delta.sh and mutation-delta-ci.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-115]
links:
  pr: "#1191"
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T18:04Z}
  - {stage: review, at: 2027-01-01T18:37Z}
  - {stage: qa, at: 2027-01-01T20:52Z}
  - {stage: done, at: 2027-01-01T20:52Z}
tests:
  commit: "79807e725e58d78068bff1e318e31dd546778255"
  by: "agranado"
  at: 2027-01-01T13:41Z
review:
  outcome: approved
  commit: "746d13d4bf4dda605ce2afeaa4dafc49ed2296f7"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1191)"
  at: 2027-01-01T20:52Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1191 landed, QA suites green on main"
  at: 2027-01-01T20:52Z
---

# T-129 · Port worktree-cleanup.sh, task.sh, catalogue.sh, mutation-delta.sh and mutation-delta-ci.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- The worktree cleanup prunes the same worktrees and keeps the same dirty, unmerged and live-session ones; the task contract's `start` and `status` and the catalogue check behave as before.
- The node-ts adapter's mutation-delta scripts, which ship to consumers with that adapter, run in the program, if the inventory ticket placed them in this wave.
- The kit's cleanup wrapper keeps working unchanged.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-129.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The cleanup, task, catalogue and adapter demo suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-cleanup-task.test.sh::R1 each-tools-own-suite-passes-against-the-forward
Accept-test: R1 tests/port-cleanup-task.test.sh::R1 the-adapters-demo-passes-against-the-forward
Accept-test: R1 tests/port-cleanup-task.test.sh::R1 the-kits-cleanup-wrapper-is-unchanged-and-works-through-the-forward
Accept-test: R1 tests/port-cleanup-task.test.sh::R1 each-remaining-callers-suite-passes-against-the-forward
Accept-test: R2 tests/port-cleanup-task.test.sh::R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-cleanup-task.test.sh::R2 the-inventory-lists-each-tool-rust-and-holds-the-tree
Accept-test: R2 tests/port-cleanup-task.test.sh::R2 the-fragment-names-each-moved-tool-and-self-host-is-green
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 the-programs-worktree-cleanup-does-what-the-sh-tool-did
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 the-programs-catalogue-does-what-the-sh-tool-did
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 the-programs-task-does-what-the-sh-tool-did
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 the-programs-mutation-delta-does-what-the-sh-tool-did
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 the-programs-mutation-delta-ci-does-what-the-sh-tool-did
Accept-test: R3 tests/port-cleanup-task.test.sh::R3 each-tools-forward-gives-what-the-program-gives
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
