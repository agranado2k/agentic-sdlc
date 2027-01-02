---
id: T-252
type: ticket
title: The commit gate tells an older program's user how to replace it
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T04:30Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T08:56Z}
  - {stage: review, at: 2027-01-02T09:03Z}
  - {stage: qa, at: 2027-01-02T10:01Z}
  - {stage: done, at: 2027-01-02T10:01Z}
links:
  pr: "#1219"
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
review:
  outcome: approved
  commit: "4bfb2d9d2be8505f2678bb6321a48cd7cba02591"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head; the installer's limits in an existing project are filed as a follow-up (#1219)"
  at: 2027-01-02T10:01Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1219 landed, QA suites green on main"
  at: 2027-01-02T10:01Z
---

# T-252 · The commit gate tells an older program's user how to replace it

## Behaviour

Found by T-239's review (PR 1178). When the program on PATH is older than the commit hook, the hook's message says to run `agentic-sdlc update`. When no release is newer than the project's shared layer, that command leaves the same program in place. The trace's forward names `install.sh` instead.

- The hook's message names a command that replaces the program, as the trace's forward does.

## Acceptance

- The commit gate's edge suite holds the older-program message to naming the installer.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: high shared-layer
Risk-confidence: medium
