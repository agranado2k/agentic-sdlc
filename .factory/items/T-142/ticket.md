---
id: T-142
type: ticket
title: The broker checks a review post's idempotency key before it retries
parent: PRD-21
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-105, T-123]
priority: 3
links:
  pr: "#1169"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T00:22Z}
  - {stage: review, at: 2027-01-01T00:22Z}
  - {stage: qa, at: 2027-01-01T00:22Z}
  - {stage: done, at: 2027-01-01T00:22Z}
tests:
  commit: "4f6bdcd84931beea1d62cfcbd48c5a5562da4643"
  by: "agranado"
  at: 2026-12-31T20:30Z
review:
  outcome: approved
  commit: "bb0f76fdb15589dd931097959021f6f353e17e64"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr passed and the verifier, on the same provider as the author, did not block at the final head (#1169)"
  at: 2027-01-01T00:22Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1169 landed, QA suites green on main"
  at: 2027-01-01T00:22Z
---

# T-142 · The broker checks a review post's idempotency key before it retries

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- Each review and behaviour comment the broker posts carries an **idempotency key**, the run id and the step (`<run>:review-post`, `<run>:comment-post`), inside its hidden marker, the way the marker already names its kind.
- On a retry, before posting, the broker looks the key up in the trace and at the forge. A body already at the forge with the key wins over what the trace says: the broker records that body's URL as the result, once, and posts nothing.
- The key not found: the broker posts once, as on a first attempt.
- The forge cannot be reached for the lookup: the broker posts nothing and fails with the outcome `unknown-outcome`, which the caller counts as a retry of the run.
- The broker never retries a post on its own; only its caller does.
- This ticket creates the living spec for the area `reliability`, keeping the PRD's numbers R1 to R21, and adds **idempotency key** to the glossary.

## Acceptance

- With a fake forge that stores a review and then reports a failure, a retried post leaves exactly one review on the pull request, and the trace records its URL once.
- A key the fake forge does not hold is posted once; a fake forge that refuses the lookup gets nothing posted and the `unknown-outcome` failure.
- The broker's existing suite still passes, run after its port has landed.

Blocked by: T-105, T-123
Covers: R1, R2, R3, R4, R21
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R21 suite
Accept-test: R1 tests/broker-idempotency.test.sh::R1 each-posted-body-carries-its-idempotency-key-in-its-hidden-marker
Accept-test: R2 tests/broker-idempotency.test.sh::R2 a-retry-after-a-stored-but-failed-review-leaves-one-review-and-traces-its-url-once
Accept-test: R2 tests/broker-idempotency.test.sh::R2 a-retry-whose-report-was-rewritten-finds-the-runs-key-and-posts-no-second-review
Accept-test: R2 tests/broker-idempotency.test.sh::R2 a-body-at-the-forge-wins-over-an-empty-trace-and-nothing-is-posted
Accept-test: R3 tests/broker-idempotency.test.sh::R3 a-key-the-forge-does-not-hold-is-posted-once
Accept-test: R4 tests/broker-idempotency.test.sh::R4 a-lookup-the-forge-refuses-posts-nothing-and-fails-unknown-outcome
Accept-test: R21 tests/broker-idempotency.test.sh::R21 the-brokers-file-is-the-forward-listed-rust-in-the-inventory
Accept-test: R21 tests/broker-idempotency.test.sh::R21 the-brokers-own-suite-passes-against-the-forward
Tier: implementer
Confidence: high
Label: none
Risk: high irreversible
Risk-confidence: medium
