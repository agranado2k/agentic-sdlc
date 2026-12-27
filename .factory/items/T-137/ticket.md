---
id: T-137
type: ticket
title: An enforced gate lets the third consecutive attempt on a branch through with a gate escape
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2026-12-27
deps: [T-133]
priority: 3
links:
  pr: "#1139"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-26T18:40Z}
  - {stage: review, at: 2026-12-26T21:18Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
tests:
  commit: "e50ac7bf161037dbada3b745c79caf393787a0d5"
  by: "agranado"
  at: 2026-12-26T17:31Z
review:
  outcome: approved
  commit: "562ee772ba87ae831c44011983e86f3bc5a0629a"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-137 · An enforced gate lets the third consecutive attempt on a branch through with a gate escape

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- In `enforce`, the mode switch counts the gate's `gate.block` events on the branch since that gate last passed or escaped on it, read from the trace.
- When the gate has blocked twice in a row on the branch, the third attempt passes and records one `gate.escape` naming the gate, the branch and both blocks.
- A pass between two blocks restarts the count at zero, so a fixed change passes on its merits and no escape is recorded.
- The count is per clone's trace: a worker in another clone does not share it, which is accepted.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-137.md`, names each listed path it moves; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, at the escape seam, with the fixture gate in `enforce`: two blocks then a third attempt that exits 0 with exactly one `gate.escape` naming both blocks; block, pass, block, block: the fourth attempt is refused, not escaped; blocks on another branch or of another gate do not count; after an escape the count starts again.

Blocked by: T-133
Covers: R7, R8
Test-tier: R7 suite
Test-tier: R8 suite
Accept-test: R7 tests/gate-escape.test.sh::R7 two-blocks-then-a-third-attempt-exits-0-with-exactly-one-gate-escape-naming-both-blocks
Accept-test: R7 tests/gate-escape.test.sh::R7 blocks-on-another-branch-or-of-another-gate-do-not-count
Accept-test: R7 tests/gate-escape.test.sh::R7 after-an-escape-the-count-starts-again
Accept-test: R8 tests/gate-escape.test.sh::R8 block-pass-block-block-the-fourth-attempt-is-refused-not-escaped
Accept-test: R8 tests/gate-escape.test.sh::R8 a-pass-that-ends-no-run-of-blocks-records-nothing
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: high shared-layer
Risk-confidence: medium
