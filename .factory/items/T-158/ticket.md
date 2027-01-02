---
id: T-158
type: ticket
title: agentic-sdlc evidence mutation counts surviving mutants, capped by mutants and time
parent: PRD-20
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-157]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-158 · agentic-sdlc evidence mutation counts surviving mutants, capped by mutants and time

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- `agentic-sdlc evidence mutation --base <ref>` runs mutator with `--changed` against the base and prints the killed and surviving counts and one line per surviving mutant: its function and line.
- Each run records one `evidence.mutation` trace event keyed by the head commit and the base, with the counts, each survivor's line and the outcome.
- With mutator not on `PATH`, the run prints the install command and records `unavailable`, as the CRAP run does.
- The run stops at the evidence policy's mutant limit or time limit, whichever comes first, and records the outcome `capped` with the counts so far; `capped` is never a pass.
- The tool's output is read into closed fields only, as the CRAP run's is.

## Acceptance

- Suite, with a stub `mutator` on `PATH`: 18 mutants with 1 survivor print the counts and the survivor's line and record one event; a stub offering 51 mutants runs 50 and never the 51st, recording `capped`; a stub that runs past the time limit (shortened through the policy for the test) is stopped and records `capped` with the counts so far; with the stub absent, `unavailable` and the install command.

Blocked by: T-157
Covers: R2, R3, R7, R8
Test-tier: R2 suite
Test-tier: R3 suite
Test-tier: R7 suite
Test-tier: R8 suite
Accept-test: R2 tests/evidence-mutation.test.sh::R2 eighteen-mutants-with-one-survivor-print-the-counts-and-the-survivors-function-and-line
Accept-test: R2 tests/evidence-mutation.test.sh::R2 each-surviving-mutant-is-a-line-of-its-own-and-none-surviving-is-a-pass
Accept-test: R2 tests/evidence-mutation.test.sh::R2 a-snapshot-this-run-did-not-write-is-never-read-as-this-runs
Accept-test: R2 tests/evidence-mutation.test.sh::R2 no-free-text-from-mutator-is-printed-or-recorded
Accept-test: R2 tests/evidence-mutation.test.sh::R2 the-callers-working-tree-index-and-head-are-as-they-were-after-a-run
Accept-test: R2 tests/evidence-mutation.test.sh::R2 a-run-ended-by-a-signal-leaves-no-worktree-and-no-tool-and-records-nothing-as-the-crap-run-does
Accept-test: R2 tests/evidence-mutation.test.sh::R2 the-living-spec-holds-the-two-requirements-and-the-status-of-a-run-a-signal-ended
Accept-test: R3 tests/evidence-mutation.test.sh::R3 each-run-records-one-evidence-mutation-naming-the-head-the-base-the-counts-and-each-survivors-line
Accept-test: R3 tests/evidence-mutation.test.sh::R3 a-change-with-no-source-or-with-no-mutant-in-it-is-one-pass
Accept-test: R7 tests/evidence-mutation.test.sh::R7 with-no-mutator-the-run-prints-the-install-command-and-records-unavailable
Accept-test: R7 tests/evidence-mutation.test.sh::R7 a-mutator-that-gives-no-result-is-unavailable-and-never-a-pass
Accept-test: R8 tests/evidence-mutation.test.sh::R8 of-fifty-one-mutants-fifty-are-run-and-never-the-fifty-first-and-the-run-is-capped
Accept-test: R8 tests/evidence-mutation.test.sh::R8 exactly-fifty-mutants-that-all-finish-are-a-whole-run-and-not-capped
Accept-test: R8 tests/evidence-mutation.test.sh::R8 the-mutant-limit-is-the-bases-holds-across-files-and-with-no-survivor-is-still-no-pass
Accept-test: R8 tests/evidence-mutation.test.sh::R8 a-limit-or-pin-out-of-shape-at-the-base-fails-closed-and-runs-nothing
Accept-test: R8 tests/evidence-mutation.test.sh::R8 a-run-past-the-time-limit-is-stopped-and-capped-with-the-counts-so-far
Accept-test: R8 tests/evidence-mutation.test.sh::R8 a-time-limit-reached-in-the-baseline-is-capped-with-no-mutant-counted-and-never-unavailable
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: high invisible
Risk-confidence: medium
