# ADR-0051: A held file is changed only when the pull request moves it

- **Status**: Accepted
- **Date**: 2026-12-06
- **Deciders**: the operator (the fix chosen 2026-12-06, after PR #1060's acceptance job failed); written by the implementer session for the fix; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: amends ADR-0046 clause 1 (what `check` counts as changed) and, in consequence, the reach of its clause 2 ("a change landed on `main` after the approval is caught too")
- **Superseded by**: —

## Context and problem statement

ADR-0046 clause 1 has the acceptance guard's `check` print `changed:` for
every held file whose content at the head differs from its content at the
approval commit, and states the intent that "an unrelated pull request
passes while the approved tests still live off `main`". The record handled
that intent only for an approved test that ADDS a file: absent at both the
base and the head, it is not changed (acceptance/R10).

An approved test may also EDIT a file `main` already holds. Until the
ticket's build lands it, `main` keeps the older copy, and every head cut from
`main` carries that older copy, so every pull request differs from the
approval commit and fails. PR #1060, which changes one factory ticket file,
failed with `changed: T-109 R24 tests/land.test.sh` and
`changed: T-183 R4/R5 tests/replay.test.sh`. Worse, the builds of T-109 and
T-183 each carry the other's older file, so neither can land first: a
deadlock the rule itself made.

## Decision drivers

- An unrelated pull request passes while the approved tests live off `main`
  (ADR-0046's own stated intent).
- A pull request still cannot change an approved test to anything but its
  approved content, nor delete it.
- One rule for added and edited files; `sh` and `git` objects only.

## Considered options

1. **Changed only when the head differs from the approval AND from the
   base** *(chosen)* — the pull request moved the file, and not to the
   approved content.
2. **Compare with the base alone** — rejected, as ADR-0046 rejected it: a
   build could then bring in any content for a held file once, and the
   approval would decide nothing.
3. **Exempt a held file whose ticket's build is not open** — rejected: needs
   a pull-request-to-ticket mapping ADR-0046 clause 3 avoids, and leaves the
   two builds' deadlock in place.

## Decision outcome

Chosen: **option 1**.

1. **`check` prints `changed: <ticket> <id> <path>` for a held file whose
   content at the head differs from its content at the approval commit and
   from its content at the base** (acceptance/R8, modified). A file absent
   reads as no content, so acceptance/R10 is the same rule: absent at the
   head while the base holds it is changed (the pull request deleted it);
   absent at both is not.
2. **A pull request that leaves the base's copy alone passes**, whether that
   copy is absent or an older one; one that brings the approved content
   passes; one that moves the file to anything else, or deletes it, fails.
3. **ADR-0046 clause 2 narrows**: a held file `main` holds at content other
   than the approved one is no longer reported by every later pull request,
   only by one that moves it. The pull request that put that content on
   `main` was itself judged by this rule at its own base.
4. Every other ADR-0046 clause stands: the held set, the reads at the base,
   the fail-closed shapes, and CI running the base's copy of the guard.
5. **Explicit non-goal**: this record does not change `tests` or `held`, nor
   the tripwires (`root-guard.sh`, the commit hook), which refuse any edit of
   a held path as before.

## Consequences

- **Good**: the deadlock between two builds whose approved tests edit
  existing files is gone, and a pull request that touches no held file
  passes, as ADR-0046 meant.
- **Good**: the change is one comparison more per held file, read from git's
  objects; no new input, no mapping.
- **Bad / trade-off**: content on `main` that differs from the approval —
  landed by a bypass, or before the guard was required — is no longer
  reported on every pull request; it surfaces when a pull request next moves
  the file, or when the ticket's build brings the approved content.
- **Neutral**: CI runs the base's copy of the guard (ADR-0046 clause 8), so
  the pull request carrying this change is judged by the old rule and stays
  red on its acceptance job; the operator lands it by hand.
- **Honest limitation**: the guard trusts the base as far as the base's own
  copy goes. It holds what a pull request does to a held file, not what
  `main` already holds; a ruleset that requires the acceptance job on every
  landing is what keeps `main`'s copy honest.

## More information

- Implemented in: the pull request `fix(acceptance-guard): …` that carries
  this record; `scripts/acceptance-guard.sh`, `docs/specs/acceptance.md` R8.
- Related: ADR-0046 (amended), ADR-0039 (the base is the judge).
- Confirmation: `tests/acceptance-guard.test.sh`, section "R8, R10. A held
  file that edits one on main", builds a base holding the file's older copy
  and proves the unrelated pass, the non-approved edit's fail, the approved
  content's pass and the deletion's fail.
