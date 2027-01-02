---
id: T-236
type: ticket
title: Every git call the program makes scrubs the inherited repository environment
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-27
updated: 2027-01-02
deps: []
links:
  pr: "#1218"
priority: 3
stages:
  - {stage: proposed, at: 2026-12-27T15:11Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T07:44Z}
  - {stage: review, at: 2027-01-02T08:22Z}
  - {stage: qa, at: 2027-01-02T10:01Z}
  - {stage: done, at: 2027-01-02T10:01Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
review:
  outcome: approved
  commit: "fa2a9304f669ffbe6f48d46169b70a1a7524fc92"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1218)"
  at: 2027-01-02T10:01Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1218 landed, QA suites green on main"
  at: 2027-01-02T10:01Z
---

# T-236 · Every git call the program makes scrubs the inherited repository environment

## Behaviour

Several of the program's modules start git their own way, and two of them do not clear an inherited GIT_DIR or GIT_WORK_TREE first: the project-root lookup and the update nudge. Run under a git hook, which sets those variables, they can read the wrong repository. Found by housekeeping on 2026-12-27.

- Every git call the program makes goes through one helper that clears the inherited repository environment before it runs.

## Acceptance

- A unit or suite test runs the project-root lookup and the nudge with GIT_DIR and GIT_WORK_TREE pointing at another repository and gets this repository's answer.
- The program's other suites pass unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high unclear
Risk-confidence: medium
