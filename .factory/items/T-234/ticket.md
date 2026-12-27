---
id: T-234
type: ticket
title: The worktree cleanup prunes an acceptance-test worktree once its approval has landed
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-27
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-27T15:11Z}
---

# T-234 · The worktree cleanup prunes an acceptance-test worktree once its approval has landed

## Behaviour

The worktree cleanup keeps every test acceptance worktree forever, because its branch is never merged: the approval commits the tests on the operator's records branch instead. Eight such worktrees have piled up. Found by housekeeping on 2026-12-27.

- The cleanup removes a clean acceptance worktree once the base holds an approval of its ticket at that branch's commit, and keeps it otherwise.

## Acceptance

- The worktree-cleanup suite holds an approved acceptance worktree to removed and an unapproved one to kept, naming why.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high irreversible
Risk-confidence: medium
