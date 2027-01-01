---
id: T-246
type: ticket
title: The review steps say a second review of one commit needs a new run
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-01
deps: []
priority: 3
links:
  pr: "#1194"
stages:
  - {stage: proposed, at: 2027-01-01T00:22Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-01T20:12Z}
  - {stage: review, at: 2027-01-01T20:13Z}
  - {stage: qa, at: 2027-01-01T20:52Z}
  - {stage: done, at: 2027-01-01T20:52Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
review:
  outcome: approved
  commit: "8b2bf5a1c7811bdde363c43b406f7b345c8a27eb"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1194)"
  at: 2027-01-01T20:52Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1194 landed, QA suites green on main"
  at: 2027-01-01T20:52Z
---

# T-246 · The review steps say a second review of one commit needs a new run

## Behaviour

Found by T-142's review (PR 1169). Within one run, the broker posts one report per pull request and commit. A second, different report is skipped with exit 0, so a session that re-reviews an unchanged commit may believe its report was posted.

- The steps that dispatch a review and call the broker say that a second review of the same commit needs a new run.
- They say how to tell a skipped report from a posted one.

## Acceptance

- `tests/implement-deliver.test.sh` holds those steps to both statements.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
