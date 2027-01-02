---
id: T-128
type: ticket
title: Port hook.lib.sh, session-start.sh, session-end.sh, subagent-stop.sh, spawn-guard.sh, tool-pre.sh, tool-pre-guard.sh and tool-post.sh to the program
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-02
deps: [T-127]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T19:04Z}
  - {stage: review, at: 2027-01-01T19:43Z}
  - {stage: qa, at: 2027-01-02T00:50Z}
  - {stage: done, at: 2027-01-02T00:50Z}
links:
  pr: "#1193"
tests:
  commit: "b3fe1f33d560aa3c98552553008470d5818d13a6"
  by: "agranado"
  at: 2027-01-01T13:41Z
review:
  outcome: approved
  commit: "ec390e66b2f3a0dd8a70d1728e15428498ed295f"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1193)"
  at: 2027-01-02T00:50Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1193 landed, QA suites green on main"
  at: 2027-01-02T00:50Z
---

# T-128 · Port hook.lib.sh, session-start.sh, session-end.sh, subagent-stop.sh, spawn-guard.sh, tool-pre.sh, tool-pre-guard.sh and tool-post.sh to the program

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- Each of the adapter's remaining hooks runs as a program subcommand, reading the same hook input and writing the same trace events, refusals and exits; the harness settings keep calling the same commands.
- The adapter's hook library, `hook.lib.sh`, stays whole: the ported root guard still asks it for the root checkout and turns itself off without it, and the existing suites read it. A later ticket moves those to the program and removes it.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-128.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The agent-harness and trace-hook suites pass unchanged, but for the five trace-hook checks that read a hook's sh source, which no forward can pass: four say the guard has moved, one that there is no model filter.
- With a program too old to know them, the observer hooks never block a tool call, and the spawn guard and the kill guard still refuse.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-127
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-trace-hooks.test.sh::R1 each-other-suite-that-drives-or-reads-the-hooks-passes-against-the-forward
Accept-test: R1 tests/port-trace-hooks.test.sh::R1 the-trace-hook-and-agent-harness-suites-pass-against-the-forward
Accept-test: R2 tests/port-trace-hooks.test.sh::R2 each-hooks-file-is-the-forward-and-with-no-program-names-the-install
Accept-test: R2 tests/port-trace-hooks.test.sh::R2 the-inventory-lists-each-hook-rust-and-holds-the-tree
Accept-test: R2 tests/port-trace-hooks.test.sh::R2 the-settings-call-each-hook-with-the-same-command-and-the-fragment-names-each
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 a-program-too-old-to-know-an-observer-never-blocks-the-session
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 each-hooks-forward-gives-what-the-program-gives
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-hooks-together-trace-one-session-as-the-sh-hooks-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-session-end-does-what-the-sh-hook-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-session-start-does-what-the-sh-hook-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-spawn-guard-refuses-what-the-sh-hook-refused
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-subagent-stop-does-what-the-sh-hook-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-tool-post-does-what-the-sh-hook-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-tool-pre-does-what-the-sh-hook-did
Accept-test: R3 tests/port-trace-hooks.test.sh::R3 the-programs-tool-pre-guard-refuses-what-the-sh-hook-refused
Tier: implementer
Confidence: low
Label: none
Risk: high shared-layer
Risk-confidence: high
