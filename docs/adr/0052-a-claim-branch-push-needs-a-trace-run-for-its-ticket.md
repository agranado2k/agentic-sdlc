# ADR-0052: A claim-branch push needs a trace run for its ticket

- **Status**: Accepted
- **Date**: 2026-12-11
- **Deciders**: the operator (factory ticket T-184, approved 2026-12-11); written by the implementer session for T-184; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none — builds on ADR-0024 clause 7, under which a tool the operator runs reads the trace as the operator; no skill reads it
- **Superseded by**: —

## Context and problem statement

An `/implement` build in a consumer project ran end to end with no trace
run. After a context compaction the session worked from a summary of the
skill, never ran its step 1 `begin`, and recorded no `ticket.start`; no gate
noticed, and the retrospective found a landing with no build behind it. A
rule only remembered is a claim (shared invariant §8): the skip has to be
caught where the build first leaves the machine, the push.

ADR-0024 clause 7 says the chain never reads the trace, and that tools the
operator runs read it as the operator. The pre-push hook runs on the
operator's `git push`; a guard that reads the trace is still a new reader,
so the choice is recorded here.

## Decision drivers

- The skip is caught by a check, not by a session's memory.
- The trace stays optional: an unconfigured trace changes nothing.
- No skill reads the trace (ADR-0024 clause 7 stands for the chain).
- A guard with no escape hatch gets disabled wholesale; one with a logged
  hatch stays on (the hook's own stance).

## Considered options

1. **The pre-push hook refuses a claim-branch push with no run for its
   ticket** *(chosen)* — the claim branch names the ticket, and the hook is
   the last step every build takes on the machine that holds the trace.
2. **A CI check** — rejected: the trace is local to the clone that recorded
   it, and CI holds none.
3. **The landing script refuses a landing with no `ticket.start`** —
   rejected as the catch: it already records `ticket_start=no` (ADR-0019),
   and by then the build is over; a refusal there blocks the operator's
   landing for an agent's skip, and arrives after the run could have been
   begun.
4. **Only the skill's re-read rule** — rejected alone: it is the remembered
   rule that failed. Kept beside option 1, as `/implement` step 1's
   re-read-after-resume sentence.

## Decision outcome

Chosen: **option 1**, with option 4's sentence beside it.

1. **A claim branch** is `<type>/t-<digits>-<slug>`: a lowercase type word,
   the digits as a canonical factory id spells them (two digits, or three to
   six with no leading zero), and a non-empty slug. It names the ticket
   `T-<digits>`. Any other branch is not a claim branch.
2. **While the trace is configured** — `trace.sh dir` prints a directory —
   `.githooks/pre-push` refuses a push carrying a claim branch unless `sh
   scripts/trace.sh show ticket:T-<digits> --kind ticket.start` prints a
   line carrying a `run`: a `ticket.start` for the ticket recorded inside a
   run. A `ticket.start` outside any run, or a run for another ticket, does
   not count.
3. **The refusal is one line**, before the docs gate runs: `x pre-push: no
   trace run for T-<digits> — begin one and record its ticket.start
   (/implement step 1): sh scripts/trace.sh begin implement
   subject=ticket:T-<digits>`. It does not name the bypass.
4. **It behaves as before** on an unconfigured trace, on a branch that is
   not a claim branch, on a deleted remote ref, where the project holds no
   `scripts/trace.sh`, and where the `show` read itself fails: a tripwire
   fails open.
5. **The bypass is `PUSH_WITHOUT_TRACE=1`**, logged on stderr as
   `PUSH_WITHOUT_DOCS` is, and narrow: it reaches no other check, and no
   other bypass reaches it. An agent takes it on the operator's say-so only.
6. **The kit reads its own trace policy**: where the kit-only
   `scripts/trace.kit.config.sh` exists and no `TRACE_CONFIG` is exported,
   the hook reads through it and its refusal names `sh scripts/trace.kit.sh`
   (AGENTS.md hard rule 10), as the pairing guard reads the kit's own guard
   policy. Downstream the file does not exist.
7. **ADR-0024 clause 7 stands, unamended**: the pre-push hook runs on the
   operator's push and reads as the operator, for this one `show` read. No
   skill reads the trace; `/implement` runs `trace.sh current`, its own run's
   identity (ADR-0024 clause 5), after a compaction or a resume. ADR-0024 is
   at its amendment ceiling (ADR-0021), so this record names the reader
   rather than amending it.

## Consequences

- **Good**: a build that skipped its run is stopped at its first push, with
  the command that fixes it, while the run can still be begun.
- **Good**: the trace's off state, and every non-factory branch, see no
  change.
- **Bad / trade-off**: an operator pushing a claim branch by hand, with the
  trace on and no run, is refused and takes the bypass.
- **Neutral**: the hook reads stdin once and hands the same ref lines to the
  pairing guard's loop.
- **Honest limitation**: the check is that a run recorded the ticket's
  `ticket.start`, not that the run is still open or that the pushed commits
  came from it; and a skipped hook skips it, as it skips both other checks.

## More information

- Implemented in: the pull request for factory ticket T-184;
  `.githooks/pre-push`, `.agents/skills/implement/SKILL.md` step 1.
- Related: ADR-0024 (clause 7, built on), ADR-0019 (the landing script's
  `ticket.start` read), ADR-0043 (the claim branch).
- Confirmation: `tests/push-trace-guard.test.sh` drives the hook red — a
  claim-branch push with the trace configured and no matching run refused
  with the one line — and green for a matching run, an unconfigured trace, a
  branch that is not a claim branch and the bypass with its log.
