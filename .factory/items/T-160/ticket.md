---
id: T-160
type: ticket
title: The PR's check table carries crap and mutation rows that the check-table reader accepts
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-157, T-159, T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-160 · The PR's check table carries crap and mutation rows that the check-table reader accepts

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- The check-table reader accepts a row whose requirement cell is `crap` or `mutation`, at most one of each; such a row is never reported as an extra row, and a ticket's coverage is judged on its requirement rows exactly as before.
- An evidence row's result is a token of the result vocabulary, and `unavailable` and `capped` are never written as `pass`; its evidence cell names the evidence event it reports. A malformed evidence row is refused by row number, like any other.
- `/implement`, when it opens a PR, runs both evidence gates on the head against the base and writes their latest results for that head into the `crap` and `mutation` rows.
- The reader is a shared-layer file. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-160.md`, names each listed path it moves; wave E's release ticket, T-190, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The check-table reader's suite: a table with both rows passes for a ticket whose requirement rows pass; a duplicated or malformed evidence row is refused; a `capped` result written as `pass` is refused; no cell text reaches the output.
- `/implement`'s check-table step names both rows and where their results come from, and the docs gate passes.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-157, T-159, T-115
Covers: R10, R11
Test-tier: R10 suite
Test-tier: R11 manual
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
