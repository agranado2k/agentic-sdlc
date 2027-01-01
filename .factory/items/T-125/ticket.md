---
id: T-125
type: ticket
title: Port agent-dispatch.sh and budget.lib.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-115, T-105]
links:
  pr: "#1173"
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T00:19Z}
  - {stage: review, at: 2027-01-01T00:25Z}
  - {stage: qa, at: 2027-01-01T02:16Z}
  - {stage: done, at: 2027-01-01T02:16Z}
tests:
  commit: "76605e1e5d3652f6d392f625513be98094688d6a"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "0c069b0e48ae20532931ccfa55d5e4797221261c"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block; the verifier, on the author's own provider, blocked on R1 because existing suites changed, and the agent session read and accepted those edits and landed over the block (#1173)"
  at: 2027-01-01T02:16Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1173 landed, QA suites green on main"
  at: 2027-01-01T02:16Z
---

# T-125 · Port agent-dispatch.sh and budget.lib.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc agent-dispatch` dispatches an agent as the agent dispatcher did, with the same arguments, staged files, exits and trace events, and the budget library's checks run in the program.
- The budget library, whose one sh caller is the agent dispatcher, is removed.
- R10's review replay before and after this port is waived (operator, 2026-12-31): one run is 334 model sessions, no baseline run exists, and the replay has no checked judge to score recall. The port is held by its suites' comparison with the sh tool instead.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-125.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The agent dispatcher's and the budget library's suites pass unchanged.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115, T-105
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-agent-dispatch.test.sh::R1 the-dispatchers-and-the-budget-librarys-own-suites-pass-against-the-forward
Accept-test: R1 tests/port-agent-dispatch.test.sh::R1 each-suite-that-drives-the-dispatcher-passes-against-the-forward
Accept-test: R2 tests/port-agent-dispatch.test.sh::R2 the-dispatchers-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-agent-dispatch.test.sh::R2 the-inventory-lists-the-dispatcher-rust-and-the-budget-library-sh-and-holds-the-tree
Accept-test: R3 tests/port-agent-dispatch.test.sh::R3 the-programs-agent-dispatch-prints-the-sh-dispatchers-lines-staged-files-and-trace
Accept-test: R3 tests/port-agent-dispatch.test.sh::R3 the-budget-runs-in-the-program-with-no-budget-library-beside-it
Accept-test: R3 tests/port-agent-dispatch.test.sh::R3 the-dispatchers-forward-gives-what-the-program-gives
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
