---
id: T-138
type: ticket
title: The low-risk lane holds a pull request whose branch carries a gate escape
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2027-01-02
deps: [T-137, T-121]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-02T01:11Z}
  - {stage: review, at: 2027-01-02T01:30Z}
  - {stage: qa, at: 2027-01-02T01:59Z}
  - {stage: done, at: 2027-01-02T01:59Z}
tests:
  commit: "ce3491f156700582c98c98484d6ecaa586feccb8"
  by: "agranado"
  at: 2026-12-31T20:30Z
links:
  pr: "#1199"
review:
  outcome: approved
  commit: "85463768c0bf873281d271f88ab781d6077f6db3"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1199)"
  at: 2027-01-02T01:59Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1199 landed, QA suites green on main"
  at: 2027-01-02T01:59Z
---

# T-138 · The low-risk lane holds a pull request whose branch carries a gate escape

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- The landing script in lane mode reads the trace's `gate.escape` events and holds a pull request whose head branch one of them names, printing `lane: held gate-escape`, exit 4, and recording the hold as it records every hold.
- `gate-escape` joins the lane's hold tokens, read like `escape` and after it in the existing order; the glossary's **Hold** entry and the lane's documentation list it.

## Acceptance

- Suite, in the landing script's lane sections: a pull request whose branch a fixture `gate.escape` names is held with `gate-escape`, exit 4, and lands nothing; one whose branch none names is judged as before; a pull request both an `escape` and a `gate-escape` hold apply to is held with `escape`.
- The demo from UC2: an enforced gate escapes on a branch, and the lane holds that branch's pull request with `gate-escape`.

Blocked by: T-137, T-121
Covers: R9
Test-tier: R9 suite
Accept-test: R9 tests/lane-gate-escape.test.sh::R9 a-pr-whose-branch-a-gate-escape-names-is-held-gate-escape-and-one-whose-branch-none-names-is-judged-as-before
Accept-test: R9 tests/lane-gate-escape.test.sh::R9 gate-escape-is-read-after-escape-and-before-path
Accept-test: R9 tests/lane-gate-escape.test.sh::R9 the-uc2-demo-an-enforced-gate-escapes-on-a-branch-and-the-lane-holds-its-pr-gate-escape
Tier: implementer
Confidence: high
Label: none
Risk: high invisible
Risk-confidence: medium
