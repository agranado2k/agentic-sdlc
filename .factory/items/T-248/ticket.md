---
id: T-248
type: ticket
title: The verifier is given a requirement's text when its id names no area
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: [T-124]
links:
  pr: "#1221"
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T00:22Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T09:32Z}
  - {stage: review, at: 2027-01-02T09:41Z}
  - {stage: qa, at: 2027-01-02T10:48Z}
  - {stage: done, at: 2027-01-02T10:48Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
review:
  outcome: approved
  commit: "4f51bc860c81d9115349fdd47715aee848ecf10f"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1221)"
  at: 2027-01-02T10:48Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1221 landed, QA suites green on main"
  at: 2027-01-02T10:48Z
---

# T-248 · The verifier is given a requirement's text when its id names no area

## Behaviour

Found on T-123's verifier run (PR 1166). The verifier is handed one file per check-table row with the text of the requirement. The dispatcher finds that text only for an id that names its area, as `port/R1` does. The port tickets cover plain ids such as `R1`, so every one of those files was empty and the verifier had to find the text elsewhere.

- A plain id is given the requirement's text from the spec or PRD its ticket covers.
- When no text is found, the verifier's prompt says so for that row, rather than handing it an empty file in silence.

It follows T-124, which moves the dispatcher to the program.

## Acceptance

- `tests/skill-phase.test.sh` holds a ticket covering a plain id to a non-empty requirement file, and an id with no text to the line that says so.

Blocked by: T-124
Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
