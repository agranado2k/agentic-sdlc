---
id: T-247
type: ticket
title: A gate ruling records who made it
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T00:22Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T09:08Z}
  - {stage: review, at: 2027-01-02T09:20Z}
  - {stage: qa, at: 2027-01-02T10:01Z}
  - {stage: done, at: 2027-01-02T10:01Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
links:
  pr: "#1220"
review:
  outcome: approved
  commit: "d617e34b16d22d947ae666b318bed50f6b6aacf4"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head; the root guard's gap on gate rulings is filed as a follow-up (#1220)"
  at: 2027-01-02T10:01Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1220 landed, QA suites green on main"
  at: 2027-01-02T10:01Z
---

# T-247 · A gate ruling records who made it

## Behaviour

Found by T-140's review (PR 1171). Ruling on a gate's cases is the operator's act, and `gate report` ends `ready: enforce` on those rulings. Nothing but the written rule keeps an agent from running `gate rule`, and the event does not say who ruled.

- `gate rule` records who ruled, `operator` or `session`, decided as the ruling recorder decides it and never from an argument.
- `gate report` shows it for each case and says `ready: enforce` only when every case is ruled `right` by the operator. A case only a session ruled `right` counts as `unruled`.
- The operator's ruling after a session's ruling with the same outcome is recorded, not dropped as a repeat.

## Acceptance

- The gate report's suites hold a ruling under an agent-harness marker to `session`, and a report whose cases are all ruled `right` by a session to a not-ready last line.
- They hold the operator's `right` after a session's `right` on every case to `ready: enforce`.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
