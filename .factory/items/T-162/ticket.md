---
id: T-162
type: ticket
title: agentic-sdlc evidence install installs the tools for the project's languages on a person's yes
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-156, T-157]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-162 · agentic-sdlc evidence install installs the tools for the project's languages on a person's yes

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- First, a decision record: the kit installs crapper and mutator only on a person's `yes`, narrowing the trust boundary's "never fetch and run remote code" as the program's own installer does, with the commands and pinned versions shown first; the manual's trust boundary section points at it.
- `agentic-sdlc evidence install` finds the project's languages and lists, for each, the tools covering it at the evidence policy's pinned versions and the exact commands it would run, as the spike settled them.
- A language neither tool covers is listed `not covered`, and nothing is offered for it.
- It runs nothing before the person answers `yes`; any other answer, or no answer, exits non-zero with nothing run. An agent that meets the question stops for its human.
- After each command it checks that the tool reports its pinned version, and fails naming the tool when it does not.

## Acceptance

- Suite, on a fixture project with Python, TypeScript and POSIX sh code, with stub install commands: the listing names both covered languages, the pinned versions and the commands, and POSIX sh as `not covered`; nothing runs on `no`, on an empty answer or with stdin closed; on `yes` each stub runs and its version is checked; a stub reporting a version other than the pin fails naming the tool. No case reaches the network.
- The decision record is indexed, and the docs gate passes.

Blocked by: T-156, T-157
Covers: R12, R13, R14, R15
Test-tier: R12 suite
Test-tier: R13 suite
Test-tier: R14 suite
Test-tier: R15 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
