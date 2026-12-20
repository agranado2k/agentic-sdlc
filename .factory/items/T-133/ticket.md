---
id: T-133
type: ticket
title: A gate reads its mode from the gates policy at the base and records its verdict by mode
parent: PRD-19
stage: done
created: 2026-12-05
updated: 2026-12-20
deps: [T-112, T-185]
priority: 3
links:
  pr: "#1099"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-15T22:24Z}
  - {stage: review, at: 2026-12-15T23:04Z}
  - {stage: qa, at: 2026-12-20T16:13Z}
  - {stage: done, at: 2026-12-20T16:13Z}
tests:
  commit: "eb042bce73d394429b127f37443ecf863eff9cfd"
  by: "agranado"
  at: 2026-12-15T20:11Z
review:
  outcome: approved
  commit: "e3a1ae97c402af1b39beba41e9fbf61eb9063670"
  by: "agranado"
  at: 2026-12-20T16:13Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-20T16:13Z
---

# T-133 · A gate reads its mode from the gates policy at the base and records its verdict by mode

Part of PRD-19 (Gate modes and the verification stamp): Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- First, the schema the rest of this PRD builds on, in one decision record: the gates policy's shape (one variable assignment per gate naming `off`, `observe` or `enforce`, shipped filled with the kit's defaults and no kit twin, named as a `.config.sh` policy file so the policy reader's judging set already holds it), and the six new trace kinds with their outcomes, closed reason tokens and required fields: `gate.observe`, `gate.block`, `gate.escape`, `gate.ruling`, `commit.stamp`, `suite.run`, plus the subject a commit's tree takes before the commit exists.
- The same record settles one question the PRD leaves open: the escape's count restarts after a pass between two blocks (R8), but the PRD names no event for a pass, so the record says how a later escape count learns of one.
- The glossary gains the terms this PRD needs, kept apart from the ones it already holds: **gate mode**, **gates policy**, **gate escape** (not the low-risk lane's **Escape**), **verification stamp** (not bootstrap's **Stamp**), **commit gate** and **suite runner**; the **Gate** entry is widened to cover a gate with a mode.
- The living spec for the area `gates` is created, keeping the PRD's numbers R1 to R24.
- One program command takes a gate's name, its subject, its branch and a closed reason, reads that gate's mode from the gates policy at the base branch through the policy reader, and acts on it: `off` exits 0 and records nothing; `observe` exits 0 and records one `gate.observe` naming the gate, the subject and the reason; `enforce` exits non-zero and records one `gate.block` naming the gate, the branch and the reason.
- A gates policy the policy reader cannot give at the base, or a mode outside the three, runs the gate as `enforce` and says so in one line on stderr.
- The trace writer and the trace's readers accept the six kinds. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-133.md`, names each listed path it moves and tells the entry to name the new gates policy file; wave A's release ticket, T-186, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, at the mode-switch seam, with a fixture gate script under a fixture gates policy committed at the base of a fixture repository: `off` exits 0 with no event; `observe` exits 0 with exactly one `gate.observe`; `enforce` exits non-zero with exactly one `gate.block`; a policy missing at the base, a policy that fails the reader, and a mode word outside the three each run as `enforce` with the stderr line; a policy changed only on the branch does not change the mode.
- Suite: the trace accepts each new kind with its declared outcomes and refuses another outcome, exit 2, writing nothing.
- The decision record is indexed, the living spec exists with R1 to R24, and the docs gate passes.

Blocked by: T-112, T-185
Covers: R1, R2, R3, R4, R5, R6
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Accept-test: R1 tests/gate-mode.test.sh::R1 the-shipped-gates-policy-is-a-judging-file-whose-every-gate-line-names-one-of-the-three-modes
Accept-test: R2 tests/gate-mode.test.sh::R2 the-mode-is-read-at-the-base-and-a-policy-changed-only-on-the-branch-does-not-change-it
Accept-test: R2 tests/gate-mode.test.sh::R2 with-no-base-named-the-mode-is-read-at-POLICY_BASE-then-origin-HEAD-then-main-then-master
Accept-test: R3 tests/gate-mode.test.sh::R3 a-policy-missing-unreadable-or-naming-a-bad-mode-runs-the-gate-as-enforce-and-says-so-on-stderr
Accept-test: R4 tests/gate-mode.test.sh::R4 off-lets-the-change-through-and-records-nothing
Accept-test: R4 tests/gate-mode.test.sh::R4 a-readable-policy-with-no-line-for-the-gate-runs-it-off
Accept-test: R5 tests/gate-mode.test.sh::R5 observe-lets-the-change-through-and-records-one-gate-observe-naming-the-gate-the-subject-and-the-cause
Accept-test: R5 tests/gate-mode.test.sh::R5 the-trace-accepts-each-new-kind-with-its-declared-outcomes-and-refuses-another-outcome
Accept-test: R6 tests/gate-mode.test.sh::R6 enforce-refuses-the-change-and-records-one-gate-block-naming-the-gate-the-branch-and-the-cause
Accept-test: R6 tests/gate-mode.test.sh::R6 a-cause-outside-the-closed-list-is-refused-exit-2-and-nothing-is-written
Tier: planner
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
