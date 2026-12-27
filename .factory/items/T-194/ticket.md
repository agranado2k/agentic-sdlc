---
id: T-194
type: ticket
title: The TDD pairing guard does not count a bootstrap strip-list entry for a new kit-own file as an untested source change
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T15:10Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-26T18:42Z}
  - {stage: review, at: 2026-12-26T19:12Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1130"
review:
  outcome: approved
  commit: "6d51b4e664e46212cd12b0aec41c49f89439c450"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-194 · The TDD pairing guard does not count a bootstrap strip-list entry for a new kit-own file as an untested source change

## Behaviour

Each kit record added since ADR-0043 needs one more `KIT_OWN` entry in `bootstrap.sh`, and that one-line edit trips the TDD pairing guard as a source change with no test change. The test that covers it already exists: `tests/self-host.test.sh` E4 fails when a kit record is missing from the list. Four pushes needed a workaround. The ADR-0052 work (#1072) and the ADR-0053 work (#1075) each did: #1072 carried an unrelated test change in its range, and #1075 needed the operator's one-off `PUSH_WITHOUT_TESTS=1`. Earlier, the one-line strip commits 21c20ed7 (ADR-0048) and a4ee6178 (ADR-0043) passed only because their PRs carried unrelated test changes.

- WHEN the only lines of `bootstrap.sh` a range changes are `KIT_OWN=` entries naming files under `docs/adr/` or `docs/specs/` that the same range adds, the pairing guard does not count `bootstrap.sh` as an untested source change. It says so in one line naming the entries.
- Any other change to `bootstrap.sh` in the range is judged as today, so a strip-list edit beside a code edit still needs a test.
- An entry naming a file the range does not add, such as a strip of an existing file, is judged as today.
- The rule is in the guard itself, so it holds the same in the pre-push hook and in CI's copy. The guard and its CI wrapper are VERSION-listed, so this is a shared-layer change. Under ADR-0053, it lands with its fragment once T-185 has landed, or as a standalone release before that.

## Acceptance

- `tests/tdd-pairing-guard.test.sh` drives each case red, then green: a range adding an ADR and its `KIT_OWN` entry only passes; the same range with any other `bootstrap.sh` line changed is refused; an entry for a file the range does not add is refused.
- The guard's existing suites pass unchanged.

Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
