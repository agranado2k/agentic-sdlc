---
id: T-217
type: ticket
title: The suite runner's linked-worktree case checks the real index
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-21
updated: 2026-12-30
deps: []
links:
  pr: "#1159"
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T00:11Z}
  - {stage: ready, at: 2026-12-21T00:54Z}
  - {stage: build, at: 2026-12-30T16:08Z}
  - {stage: review, at: 2026-12-30T16:14Z}
  - {stage: qa, at: 2026-12-30T16:53Z}
  - {stage: done, at: 2026-12-30T16:53Z}
approved_by: "agranado"
approved_at: 2026-12-21T00:54Z
review:
  outcome: approved
  commit: "504bab95c6416ee024fedfcd0fedf6976ddf6d13"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T16:53Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T16:53Z
---

# T-217 · The suite runner's linked-worktree case checks the real index

## Behaviour

The held test of T-135, `tests/suite-run.test.sh`, has a case that cannot fail: "a dirty linked worktree names its content and leaves its index unchanged". Its oracle copies the worktree with `cp -R` and runs `git add -A` in the copy, but the copy's `.git` file still points at the real linked worktree's git directory, so the oracle itself writes that worktree's index before the checksum is taken. The case stays green even for a runner that returns the plain index tree. The runner is correct; the test is not.

- The oracle computes the expected tree without writing the real worktree's index (for example with its own `GIT_INDEX_FILE`), and the index checksum is taken before anything runs.
- The operator re-approves the held test.

## Acceptance

- The fixed case fails against a runner that returns the index tree instead of the working content, and passes against the real runner.
- The case still proves the real index is unchanged by the run.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: low
Risk-confidence: high
