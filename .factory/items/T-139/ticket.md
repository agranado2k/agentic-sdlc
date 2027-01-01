---
id: T-139
type: ticket
title: The root guard's fail-open cases become the root-guard-open gate, recorded in observe
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-133, T-127]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T15:54Z}
  - {stage: review, at: 2027-01-01T16:24Z}
  - {stage: qa, at: 2027-01-01T19:21Z}
  - {stage: done, at: 2027-01-01T19:21Z}
tests:
  commit: "e79358ee776f193af22bd1316d1e03ddfe5eb75b"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1188"
review:
  outcome: approved
  commit: "96182cfdeed82b557072933668b20a3c4c98d77a"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1188)"
  at: 2027-01-01T19:21Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1188 landed, QA suites green on main"
  at: 2027-01-01T19:21Z
---

# T-139 · The root guard's fail-open cases become the root-guard-open gate, recorded in observe

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- The root guard's three fail-open cases, a tool call it cannot parse, a root it cannot resolve and a library it cannot load, become one gate, `root-guard-open`, with the reasons `unparsed`, `unresolved` and `unloaded`, handed to the mode switch: let through and recorded in `observe`, refused with exit 2 and recorded in `enforce`, let through silently in `off`.
- Every refusal the root guard makes by its own rules today is made in every mode.
- The shipped gates policy sets `root-guard-open` to `observe`, which keeps today's let-through and starts the count that settles D-02's question.
- The root guard is changed only after its port to the program, whose existing suite passed unchanged.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-139.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- The root guard's existing suite passes unchanged with `root-guard-open=observe`.
- Suite, at the root-guard seam: an unparseable call is let through with one `gate.observe` reason `unparsed` in `observe`, refused with exit 2 and one `gate.block` in `enforce`, and let through with no event in `off`; a call the guard refuses by its rules is refused in all three modes.

Blocked by: T-133, T-127
Covers: R16, R17, R23
Test-tier: R16 suite
Test-tier: R17 suite
Test-tier: R23 suite
Accept-test: R16 tests/root-guard-open.test.sh::R16 a-call-it-cannot-parse-is-let-through-and-recorded-unparsed-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off
Accept-test: R16 tests/root-guard-open.test.sh::R16 a-library-it-cannot-load-is-let-through-and-recorded-unloaded-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off
Accept-test: R16 tests/root-guard-open.test.sh::R16 a-root-it-cannot-resolve-is-let-through-and-recorded-unresolved-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off
Accept-test: R16 tests/root-guard-open.test.sh::R16 a-call-it-reads-and-lets-through-is-no-case-of-the-gate-in-observe-or-enforce
Accept-test: R16 tests/root-guard-open.test.sh::R16 the-mode-is-the-base-s-and-a-branch-cannot-loosen-it
Accept-test: R16 tests/root-guard-open.test.sh::R16 in-enforce-two-blocks-in-a-row-then-an-escape-and-a-call-it-reads-between-them-restarts-the-count
Accept-test: R16 tests/root-guard-open.test.sh::R16 the-shipped-gates-policy-sets-root-guard-open-to-observe
Accept-test: R17 tests/root-guard-open.test.sh::R17 a-call-the-guard-refuses-by-its-rules-is-refused-in-every-mode-and-is-no-case-of-the-gate
Accept-test: R23 tests/root-guard-open.test.sh::R23 the-root-guard-s-own-suite-passes-with-root-guard-open-in-observe
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: medium
