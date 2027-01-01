---
id: T-140
type: ticket
title: gate report lists a gate's would-have-blocked cases and says when it is ready for enforce
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-133, T-105]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-31T23:44Z}
  - {stage: review, at: 2026-12-31T23:52Z}
  - {stage: qa, at: 2027-01-01T00:22Z}
  - {stage: done, at: 2027-01-01T00:22Z}
links:
  pr: "#1171"
tests:
  commit: "21a0332da591ead6e9120aab13e39cec4a9e21df"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "642a52f3a3f5f9629d2d4a50d3a942538513583c"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr passed and the verifier, on the same provider as the author, did not block at the final head (#1171)"
  at: 2027-01-01T00:22Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1171 landed, QA suites green on main"
  at: 2027-01-01T00:22Z
---

# T-140 · gate report lists a gate's would-have-blocked cases and says when it is ready for enforce

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- `agentic-sdlc gate report <gate>` lists each `gate.observe` of that gate since its mode last changed in the gates policy at the base: the event, its subject, reason, date and latest ruling.
- `agentic-sdlc gate rule <event> right|wrong` records one `gate.ruling` for that event and outcome, and records nothing on a repeat of the same event and outcome; the latest ruling of an event is the one the report shows.
- The report's last line is `ready: enforce` only when every listed case is ruled `right`, `not-ready: <n> wrong` when any is ruled `wrong`, and `not-ready: <n> unruled` otherwise.
- Promotion stays the operator's: the report changes no policy.

## Acceptance

- Suite, at the observe-report seam, on a fixture trace and a fixture gates policy history: only the cases since the mode last changed are listed; a repeat ruling records nothing; all `right` ends `ready: enforce`; one `wrong` ends `not-ready: 1 wrong`; two unruled end `not-ready: 2 unruled`; a ruling of an event that is not a `gate.observe` is refused, exit 2.

Blocked by: T-133, T-105
Covers: R18, R19, R20
Test-tier: R18 suite
Test-tier: R19 suite
Test-tier: R20 suite
Accept-test: R18 tests/gate-report.test.sh::R18 only-the-cases-since-the-gates-mode-last-changed-at-the-base-are-listed-with-subject-reason-date-and-ruling
Accept-test: R19 tests/gate-report.test.sh::R19 a-repeat-ruling-records-nothing-and-the-latest-ruling-is-the-one-the-report-shows
Accept-test: R19 tests/gate-report.test.sh::R19 a-ruling-of-an-event-that-is-not-a-gate-observe-is-refused-exit-2-recording-nothing
Accept-test: R20 tests/gate-report.test.sh::R20 every-listed-case-ruled-right-ends-ready-enforce-and-changes-no-policy
Accept-test: R20 tests/gate-report.test.sh::R20 one-case-ruled-wrong-ends-not-ready-1-wrong
Accept-test: R20 tests/gate-report.test.sh::R20 two-unruled-cases-end-not-ready-2-unruled
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: low
Risk-confidence: medium
