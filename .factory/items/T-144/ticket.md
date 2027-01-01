---
id: T-144
type: ticket
title: A push and a pull request opening are checked before they are retried
parent: PRD-21
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-142]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T14:09Z}
  - {stage: review, at: 2027-01-01T14:17Z}
  - {stage: qa, at: 2027-01-01T17:12Z}
  - {stage: done, at: 2027-01-01T17:12Z}
tests:
  commit: "a38a553f27cfb4abe5fa74e050b13913bbc574df"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1185"
review:
  outcome: approved
  commit: "009cac45e3fea285f98e44f031495b493f05c11c"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1185)"
  at: 2027-01-01T17:12Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1185 landed, QA suites green on main"
  at: 2027-01-01T17:12Z
---

# T-144 · A push and a pull request opening are checked before they are retried

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- `/implement`'s delivery and `/pr-iterate`'s fix push carry an idempotency key, the run id and the step, on each push and each pull request opening.
- On a retry, before acting, the skill looks the key up through one program command: a push whose commit the remote branch already holds, or a pull request already open on the branch with the key, is reused and not acted again.
- The key not found: the skill acts once. The forge cannot be reached for the lookup: nothing is pushed or opened, and the step fails `unknown-outcome`.
- The lookup is a command of the kit's program, new code, so no sh tool changes.

## Acceptance

- With a fake forge that opens a pull request and then reports a failure, the retried opening finds it and opens no second one; a fake remote that took a push and reported a failure gets no second push.
- An unreachable lookup acts on nothing and fails `unknown-outcome`.
- The skills' suites pass, holding the two skills to the lookup before a retried push or opening.

Blocked by: T-142
Covers: R1, R2, R3, R4
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Accept-test: R2 tests/lookup-idempotency.test.sh::R2 a-retried-opening-after-one-the-forge-took-finds-it-and-opens-no-second
Accept-test: R2 tests/lookup-idempotency.test.sh::R2 a-retried-push-after-one-the-remote-took-finds-it-and-pushes-no-second
Accept-test: R1 tests/lookup-idempotency.test.sh::R1 each-push-and-each-opening-carries-its-idempotency-key-the-run-id-and-the-step
Accept-test: R3 tests/lookup-idempotency.test.sh::R3 a-key-that-is-not-found-is-acted-on-once
Accept-test: R4 tests/lookup-idempotency.test.sh::R4 an-unreachable-lookup-acts-on-nothing-and-fails-unknown-outcome
Accept-test: R2 tests/lookup-idempotency.test.sh::R2 the-two-skills-run-the-lookup-before-a-retried-push-or-opening
Tier: implementer
Confidence: medium
Label: none
Risk: low
Risk-confidence: medium
