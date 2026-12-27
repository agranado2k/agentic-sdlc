---
id: T-235
type: ticket
title: The diary Current state block is current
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

# T-235 · The diary Current state block is current

## Behaviour

The diary's Current state block is a month stale: it names v0.126.1 as the newest release where v1.0.0 has shipped, an old last commit and ticket count, an Active worktrees row naming worktrees no longer on disk, and a Phase cell of about 9,000 characters. Found by housekeeping on 2026-12-27.

- The block states the current release, the current counts and the worktrees on disk, and its Phase cell is a short summary, with the history it held left to the dated entries below.

## Acceptance

- The docs gate passes, and the block's claims match the tags, the factory counts and `git worktree list` at the commit.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
