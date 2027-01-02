# ADR-0067: The lane holds a pull request whose branch carries a gate escape

- **Status**: Proposed
- **Date**: 2027-01-02
- **Deciders**: the operator for the hold, its token and its place in the order (PRD-19 R9 and §8, factory ticket T-138 and its approved acceptance tests); the implementer session for T-138 for clauses 2 to 4, which the operator has not yet confirmed
- **Supersedes / amends**: amends ADR-0047 clause 4, whose fixed order gains `gate-escape` after `escape`, and ADR-0019 clause 1, whose landing script gains the read of `gate.escape`; recorded as a new record because ADR-0019 is at its cap of five (ADR-0021 clause 5), as ADR-0049 did
- **Superseded by**: — (amended 2027-01-02: pull request #1199 was landed by the session, so its merge was no yes of the operator's to clauses 2 to 4)

## Context and problem statement

A gate in `enforce` that blocks twice in a row on a branch lets the third
attempt through and records a `gate.escape` (ADR-0058 clause 8), so a wrong
gate never traps the work. The change that got through is one a gate refused,
and no person has looked at it. The low-risk lane (ADR-0047) lands a pull
request with no act of the operator's, so without a hold it could land
exactly that change. PRD-19 R9 rules that it does not. What stayed open is
what the lane does when it cannot read the trace for an escape.

## Decision drivers

1. What a gate refused and then let through waits for the operator.
2. An unknown fails closed: no escape found in a trace that was not read
   whole proves none.
3. One reader of the gate's events, never a second copy of it.

## Considered options

1. **Read the events through the gate's own strict reader** *(chosen)*: the
   one the gate report uses, which errors on any event file it cannot read.
2. **Read them with `show --kind gate.escape`**, as the lane reads
   `lane.escape`. Rejected: `show` goes on past an event file it cannot open
   and reports only the last file's status, so an unreadable trace would read
   as one with no escape.

## Decision outcome

1. **The hold.** In lane mode, a pull request whose head branch a
   `gate.escape` names in `data.branch` is held with `gate-escape`, exit 4,
   recorded as every hold is. It is checked right after `escape` and before
   `path`.
2. **An unread trace holds too**, with the same token and one line on
   standard error: an event file that cannot be read, a gate event that is no
   JSON, or a head branch the forge did not name. An unconfigured trace has
   nothing to read, as for `escape`; the risk rule holds that run.
3. **The branch is compared whole**, in the spelling the gate writes: each
   character outside printable ASCII is `_`.
4. **The hold does not expire.** Any `gate.escape` on the branch's name
   holds, whenever it was written and whichever gate wrote it. The operator
   lands the pull request by the ordinary path.

### Consequences

- Good: a change a gate refused never lands without the operator.
- Good: an event file the lane cannot read now stops a lane landing, which
  `escape`'s own reads did not notice.
- Bad: a reused branch name inherits the hold, and one torn gate event holds
  every lane run until the trace is repaired. `trace.sh verify` names it.
- Neutral: each clone keeps its own trace, so an escape recorded in another
  clone is not seen.

## Confirmation

`tests/lane-gate-escape.test.sh` holds the hold, its order and PRD-19 UC2's
demo. `tests/land.test.sh` section 25 holds the unread trace, the unnamed
branch and the spelling; its section 15 holds the landing script's reads to
this record.

## More information

PRD-19, `docs/specs/gates.md` R9, `docs/specs/runtime.md` R82, ADR-0019,
ADR-0047, ADR-0049, ADR-0058.
