---
id: T-157
type: ticket
title: agentic-sdlc evidence crap scores each changed function and records one evidence event
parent: PRD-20
stage: done
created: 2026-12-05
updated: 2027-01-01
deps: [T-156, T-112, T-119]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2027-01-01T17:27Z}
  - {stage: review, at: 2027-01-01T17:49Z}
  - {stage: qa, at: 2027-01-01T19:21Z}
  - {stage: done, at: 2027-01-01T19:21Z}
links:
  pr: "#1190"
tests:
  commit: "bfe0e8f08f5a6cdd5c3cb7f59e0995af30092375"
  by: "agranado"
  at: 2027-01-01T13:41Z
review:
  outcome: approved
  commit: "add54c386511316c30a64141cdfb9e7302040f30"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1190)"
  at: 2027-01-01T19:21Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1190 landed, QA suites green on main"
  at: 2027-01-01T19:21Z
---

# T-157 · agentic-sdlc evidence crap scores each changed function and records one evidence event

Part of PRD-20 (Evidence on the diff: CRAP and mutation): Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## Behaviour

- First, the evidence area gets its living spec, keeping the PRD's numbers R1 to R17, and the glossary gains the evidence policy, the evidence run and its outcomes (`pass`, `over` or `survived`, `unavailable`, `capped`).
- A new evidence policy, a judging policy read at the base through the policy reader like every other, ships filled with the CRAP threshold 30, the mutant limit 50, the time limit 10 minutes and one pinned version per tool and language, as the spike settled them.
- `agentic-sdlc evidence crap --base <ref>` scores the code changed since the base with crapper, coverage produced as the spike settled, and prints one line per changed function: the function and its CRAP score. crapper's `--changed` takes no base: it selects the files `git status` lists as added or modified, so the wrapper puts the change since the base before it as an uncommitted one, away from the caller's checkout, whose working tree, index and `HEAD` it leaves as they were.
- With no file selected crapper writes no result and leaves an older `.metrics/crap.edn` in place; the wrapper never reads an earlier run's result as this run's.
- The tool's machine-readable result is read into closed fields (function, namespace, score), and crapper's names no line; no free text from the tool is printed or recorded.
- Each run records one `evidence.crap` trace event keyed by the head commit and the base, with each function's score and the run's outcome. The two kinds `evidence.crap` and `evidence.mutation` join the trace's closed kind table in this change, with a decision record amending ADR-0024's clause 1, which the trace's suite holds to that table.
- With crapper not on `PATH`, the run prints the install command, records the outcome `unavailable`, and is never a pass.
- The new kinds change the trace, a shared-layer file. This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-157.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Suite, with a stub `crapper` on `PATH` over a fixture diff: one line per changed function, one `evidence.crap` event naming the head and the base, scores 30 and 31 both printed as given; with the stub absent, the install command printed and one event with the outcome `unavailable`; a stub printing free text beside its result leaks none of it.
- On a clean checkout, functions changed in commits since the base are scored and an untouched file is not; an earlier run's result is never this run's; and the caller's working tree, index and `HEAD` are as they were after a run.
- The policy reader reads the evidence policy at the base and fails closed on an unreadable one.
- The trace's suites pass with the two kinds accepted, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-156, T-112, T-119
Covers: R1, R3, R7
Test-tier: R1 suite
Test-tier: R3 suite
Test-tier: R7 suite
Accept-test: R1 tests/evidence-crap.test.sh::R1 each-changed-function-is-one-line-with-its-crap-score-as-crapper-gave-it
Accept-test: R1 tests/evidence-crap.test.sh::R1 functions-changed-in-commits-since-the-base-are-scored-on-a-clean-checkout-and-an-untouched-file-is-not
Accept-test: R1 tests/evidence-crap.test.sh::R1 a-result-left-by-an-earlier-run-is-never-read-as-this-runs
Accept-test: R1 tests/evidence-crap.test.sh::R1 the-callers-working-tree-index-and-head-are-as-they-were-after-a-run
Accept-test: R1 tests/evidence-crap.test.sh::R1 no-free-text-from-crapper-is-printed-or-recorded
Accept-test: R1 tests/evidence-crap.test.sh::R1 the-evidence-policy-ships-filled-and-the-threshold-is-the-one-at-the-base
Accept-test: R1 tests/evidence-crap.test.sh::R1 an-evidence-policy-the-base-cannot-give-fails-closed
Accept-test: R1 tests/evidence-crap.test.sh::R1 the-evidence-area-has-its-living-spec-and-the-glossary-its-words
Accept-test: R3 tests/evidence-crap.test.sh::R3 each-run-records-one-evidence-crap-naming-the-head-the-base-and-each-score
Accept-test: R3 tests/evidence-crap.test.sh::R3 a-later-head-is-recorded-as-itself-and-an-empty-diff-as-one-pass
Accept-test: R3 tests/evidence-crap.test.sh::R3 both-evidence-kinds-join-the-closed-table-and-the-trace-suites-pass
Accept-test: R3 tests/evidence-crap.test.sh::R3 the-fragment-names-the-moved-trace-script-and-self-host-reports-it-unreleased
Accept-test: R7 tests/evidence-crap.test.sh::R7 with-no-crapper-the-run-prints-the-install-command-and-records-unavailable
Tier: planner
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
