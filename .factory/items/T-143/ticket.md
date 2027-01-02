---
id: T-143
type: ticket
title: The landing script checks a merge's idempotency key before it retries
parent: PRD-21
stage: done
created: 2026-12-05
updated: 2027-01-02
deps: [T-141, T-142, T-121]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-02T01:46Z}
  - {stage: review, at: 2027-01-02T02:17Z}
  - {stage: qa, at: 2027-01-02T04:25Z}
  - {stage: done, at: 2027-01-02T04:25Z}
links:
  pr: "#1201"
tests:
  commit: "fcea72b0903bdf3d137735ee72b98c2ee8802b4c"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "f5508983917e8c91ed150ae2e5d8ec6173fc49f0"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head; its finding on an unrecorded notice or tag is filed as a follow-up (#1201)"
  at: 2027-01-02T04:25Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1201 landed, QA suites green on main"
  at: 2027-01-02T04:25Z
---

# T-143 · The landing script checks a merge's idempotency key before it retries

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- Each outward action the landing script takes (the merge, and each pull request or issue it opens: a lane escape's revert, a notice to the operator) carries an idempotency key, the run id and the step.
- On a retry, before acting, the landing script looks the action up where it would have landed, by its key at the forge or by its commit at the remote. A merge already done, or a pull request or issue already open with the key, is reused: its result is recorded once and nothing is acted again.
- The key not found: the script acts once, as on a first attempt.
- The forge cannot be reached for the lookup: the script acts on nothing and fails with `unknown-outcome`.
- The script's own re-runs of a release's failed workflows and of a stuck job follow draft 1's answer: kept as they are, or handed to the outermost caller.

## Acceptance

- With a fake forge that merges and then reports a failure, a retried landing merges once, records one `merge.land`, and makes no second merge call; the same for a notice issue that was filed and then reported failed.
- A key not found acts once; an unreachable lookup acts on nothing and fails `unknown-outcome`.
- The landing script's existing suite still passes, run after its port has landed.

Blocked by: T-141, T-142, T-121
Covers: R1, R2, R3, R4, R5, R21
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R21 suite
Accept-test: R2 tests/land-idempotency.test.sh::R2 a-retried-landing-after-a-merge-the-forge-took-merges-once-and-records-one-landing
Accept-test: R2 tests/land-idempotency.test.sh::R2 a-retried-lane-run-after-a-notice-the-forge-filed-files-no-second-notice
Accept-test: R1 tests/land-idempotency.test.sh::R1 each-outward-action-carries-its-idempotency-key-the-run-id-and-the-step
Accept-test: R3 tests/land-idempotency.test.sh::R3 a-key-the-forge-does-not-hold-is-acted-on-once
Accept-test: R4 tests/land-idempotency.test.sh::R4 an-unreachable-lookup-acts-on-nothing-and-fails-unknown-outcome
Accept-test: R5 tests/land-idempotency.test.sh::R5 a-release-run-failed-before-its-tag-is-re-run-once-by-the-script-under-a-keyed-merge-made-once
Accept-test: R21 tests/land-idempotency.test.sh::R21 the-landing-script-is-the-forward-listed-rust-and-its-own-suite-passes-against-it
Tier: implementer
Confidence: medium
Label: none
Risk: high irreversible
Risk-confidence: medium
