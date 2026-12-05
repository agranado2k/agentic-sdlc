---
id: T-154
type: ticket
title: trace anonymise produces the full sent form, and no private value of a fixture list leaks
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-151, T-152]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-154 · trace anonymise produces the full sent form, and no private value of a fixture list leaks

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `trace anonymise` also replaces session and run ids, branch, worktree and path fields, the repository's owner and name, and the git user's name and email with their ids; the owner, repository and git user values are entered in the id map from the project's git configuration before the events are read.
- Free-text fields (a reason, a tool call's recorded text) are kept, with each value the id map holds replaced by its id, longest first, so a path is replaced before a directory inside it; a private value the map does not hold is sent as written.
- A payload file is never in the sent form; the event keeps only its size.
- The kit's closed tokens (kinds, outcomes, tiers, models, review areas) and the five identity fields are kept as they are.
- Neither the project key nor any entry of the id map's value side appears in the sent form.

## Acceptance

- Suite, the leak check: on fixture events of both schemas written in a fixture repository, a fixture list of private values the map holds (the owner, the repository, paths, a branch, the git name and email, PR numbers) is searched for in the anonymised output and none is found, nor the key.
- The same suite: the same value gets the same id across events; a reason naming the git user's email keeps its other words with the email replaced; a payload-bearing event has no payload and keeps its size; `kind`, `outcome`, `tier` and `model` values are unchanged; `reveal` turns each id back.

Blocked by: T-151, T-152
Covers: R11, R13, R14, R15, R16
Test-tier: R11 suite
Test-tier: R13 suite
Test-tier: R14 suite
Test-tier: R15 suite
Test-tier: R16 suite
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
