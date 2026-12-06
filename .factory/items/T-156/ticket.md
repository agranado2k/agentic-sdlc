---
id: T-156
type: ticket
title: Settle how crapper and mutator are installed and pinned, and how crapper reads the validators' coverage
parent: PRD-20
stage: done
created: 2026-12-05
updated: 2026-12-06
deps: []
links:
  pr: "#1052"
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-05T21:12Z}
  - {stage: review, at: 2026-12-05T21:15Z}
  - {stage: qa, at: 2026-12-06T02:36Z}
  - {stage: done, at: 2026-12-06T02:36Z}
review:
  outcome: approved
  commit: "6ee9cac"
  by: "agranado"
  at: 2026-12-06T02:36Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-06T02:36Z
---

# T-156 · Settle how crapper and mutator are installed and pinned, and how crapper reads the validators' coverage

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- A throwaway `/prototype` spike, outside the repository tree, installs crapper and mutator for Node and for Rust from each tool's own documented packaging, and answers the PRD's two open issues.
- Install and pin: for each tool and language, the install command, whether a version can be pinned, how an installed tool reports its version, and whether each release publishes a checksum; the options weighed are the tools' own packaging, building from a pinned tag, and a checksum the kit records.
- Coverage for the Node docs harness's validators: whether Node's built-in coverage gives crapper what it needs per function, or a pinned coverage tool is required, and the command that produces it.
- While there, the spike records each tool's machine-readable output for one changed function and one surviving mutant, and whether mutator can be stopped at a mutant count, since the wrapper and the mutation cap are built on both.
- The answers are recorded in the diary, with the commands run and the versions seen; nothing is committed from the spike's code.

## Acceptance

- The diary entry answers both open issues with a chosen option each and the evidence for it, and records the two tools' output shapes and mutator's stopping behaviour.
- The PRD's Open Issues section points at that entry.

Covers: none (open-issue)
Tier: planner
Confidence: high
Label: none
Risk: low
Risk-confidence: medium
