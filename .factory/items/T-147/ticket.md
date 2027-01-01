---
id: T-147
type: ticket
title: The trace's cost summary counts missing usage and prints unknown above 5%
parent: PRD-21
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T02:18Z}
  - {stage: review, at: 2027-01-01T02:43Z}
  - {stage: qa, at: 2027-01-01T04:30Z}
  - {stage: done, at: 2027-01-01T04:30Z}
tests:
  commit: "60ea1f4384fefeda3d0b212115dbf4901cf8ec20"
  by: "agranado"
  at: 2026-12-31T20:30Z
links:
  pr: "#1176"
review:
  outcome: approved
  commit: "3f5a1b5687963c8ade72f2018e1caf649073e3fc"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1176)"
  at: 2027-01-01T04:30Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1176 landed, QA suites green on main"
  at: 2027-01-01T04:30Z
---

# T-147 · The trace's cost summary counts missing usage and prints unknown above 5%

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- The trace's cost summary counts the spawns and sessions in its window that carry no usage.
- More than 5% of them missing: the summary prints `cost: unknown (<n> missing)` and no total.
- 5% or fewer missing: it prints the total and the count missing.
- The 5% threshold is a value of the trace policy, read at the base like every judging value.
- The summary is shipped. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-147.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Fixture traces of 200 spawns and sessions: 6 missing prints the total and `6 missing`; 14 missing prints `unknown (14 missing)` and no total; exactly 10 missing (5%) prints the total.
- The trace's existing suites pass, run after the trace's ports have landed; the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-119
Covers: R12, R13, R14, R21
Test-tier: R12 suite
Test-tier: R13 suite
Test-tier: R14 suite
Test-tier: R21 suite
Accept-test: R12 tests/trace-cost-missing.test.sh::R12 the-summary-counts-the-windows-spawns-and-sessions-with-no-usage
Accept-test: R13 tests/trace-cost-missing.test.sh::R13 above-5-percent-missing-prints-cost-unknown-and-no-total
Accept-test: R13 tests/trace-cost-missing.test.sh::R13 the-threshold-is-a-trace-policy-value-read-at-the-base
Accept-test: R14 tests/trace-cost-missing.test.sh::R14 five-percent-or-fewer-missing-prints-the-total-and-the-count-missing
Accept-test: R21 tests/trace-cost-missing.test.sh::R21 the-summary-runs-in-the-program-behind-the-trace-forward
Accept-test: R21 tests/trace-cost-missing.test.sh::R21 the-trace-suites-pass-against-the-forward
Accept-test: R21 tests/trace-cost-missing.test.sh::R21 the-fragment-lands-unreleased-and-self-host-reports-each-moved-file
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
