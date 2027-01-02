---
id: T-258
type: ticket
title: The retry requirement says what the lookup asks, and a PR with no body is tested
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T17:13Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
  - {stage: build, at: 2027-01-02T04:41Z}
  - {stage: review, at: 2027-01-02T04:42Z}
  - {stage: qa, at: 2027-01-02T05:28Z}
  - {stage: done, at: 2027-01-02T05:28Z}
links:
  pr: "#1208"
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
review:
  outcome: approved
  commit: "84920ade2f650c39be3444046ed69d4d1eacd740"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1208)"
  at: 2027-01-02T05:28Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1208 landed, QA suites green on main"
  at: 2027-01-02T05:28Z
---

# T-258 · The retry requirement says what the lookup asks, and a PR with no body is tested

## Behaviour

Found in T-144's review.

- `reliability/R2` says a retried action's key is looked up in the trace and at the forge. ADR-0063 clause 3 lets the forge decide whatever the trace says, and T-142 and T-144 were built to it: the lookup asks the forge, or the remote for a push, and never the trace, since an action that reported a failure was not recorded there. R2's text is reworded to say that, as a change to the spec. Approving this ticket is the operator's yes to the new wording: "WHEN an outward action is retried, the tool SHALL look the action up where it would have landed, by its key at the forge or by its commit at the remote, before acting, and SHALL reuse the found result without acting again. [UC1 2, 3]"
- PRD-21's "Check before retrying" bullet, its R2, its decision that "the lookup reads both", and T-143's behaviour line, not yet built, say the trace too. They take the same wording, under the same approval. T-143's approved tests ask the forge alone, so they do not change.
- The forge returns no body at all for a pull request opened without one. The lookup already reads that as a body with no marker, and no suite holds it to that.

## Acceptance

- The living spec's R2 reads as above, PRD-21 and T-143 no longer say the lookup asks the trace, and the docs gate is green.
- In the lookup's edges suite, a pull request with a null body is not found under a run, and is found by its branch with no run open.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: low
Risk-confidence: high
