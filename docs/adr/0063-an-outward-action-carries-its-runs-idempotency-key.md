# ADR-0063: An outward action carries its run's idempotency key

- **Status**: Accepted
- **Date**: 2026-12-31
- **Deciders**: the operator (PRD-21, approved 2026-12-05; factory ticket T-142); written by the implementer session for T-142; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none — builds on ADR-0009 clause 8, whose content-hash marker stands, and on ADR-0024 clause 7, under which a tool the operator runs reads the trace as the operator
- **Superseded by**: —

## Context and problem statement

A post can fail after the forge stored it, and the caller cannot tell. The
broker's marker (ADR-0009 clause 8) carries the report's content hash, so a
retry finds the first post only when its report is the same bytes: a report
written again lands a second review. PRD-21 asks every outward action to be
checked before it is retried.

## Decision drivers

- One action is done once, however its content is rewritten in between.
- The forge records what happened; the trace, what a tool believed.
- What the trace says of a review must be true of the one a human can read.
- With no run open, nothing changes.

## Considered options

1. **A key naming the action, the run id and the step, looked up at the forge
   before acting** *(chosen)*.
2. **The content hash alone** (as before) — rejected: it names the content,
   not the action.
3. **A lookup in the trace alone** — rejected: a post that failed after the
   forge took it was never traced.

## Decision outcome

Chosen: **option 1.**

1. **The key is `<run>:<step>`**, spelled in one place, `src/idempotency.rs`.
   The run is `TRACE_RUN`, else the one open on the caller's stack; with
   neither there is no key, and the broker's marker and lookup are ADR-0009
   clause 8's, unchanged.
   *Amended 2027-01-01 (factory T-144): a skill's own two actions take the
   steps `push` and `pr-open`, looked up by `agentic-sdlc lookup <step>`, which
   reads and never acts. A pull request's body opens with the key in a marker
   of its own; a push has no body, so the commit at the remote answers for it.
   With no run the lookup goes by the commit alone for a push and by the
   branch alone for an opening, and its line says so. It reads no trace
   (clause 3), and no stranger's pull request, run or none (clause 6). Held by
   `tests/lookup-idempotency.test.sh` and `tests/lookup-edges.test.sh`.*
2. **The broker's steps are `review-post` and `comment-post`**, written in the
   marker beside the hash with the commit reviewed. A body with this run's key
   at the same commit, or this report's hash, is reused and nothing is posted.
   The commit is read with the key because a run may review a pull request
   again once its head moves: a new review, not a retry.
3. **The forge decides.** A body it does not hold is posted, whatever the trace
   says.
4. **A forge that does not answer before the posts is `unknown-outcome`**: exit
   69 as before, nothing posted, and under a run one `note` of that outcome
   naming the key.
5. **Each axis is recorded only for a body of this report.** When the key
   finds another report's review, this report's raises and Axis-1 verdict are
   not recorded; when it finds another's comment, its Axis-2 verdict is not.
   One `note` says so. A verifier's one verdict judges both bodies, so either
   leaves it out.
6. **Under a run, only a body by an owner, a member or a collaborator is
   read, and only its first line**: a posted key makes the run id public, so a
   stranger could write the next key first and silence the post, and so could
   a worker's report, whose text the broker posts under the operator's name.
7. **The broker reads the trace, `show` on its own pull request only**, to
   learn whether a body found at the forge is already recorded, so its URL is
   recorded once. It runs on the host as the operator's tool, so ADR-0024
   clause 7 stands; that record is at its amendment ceiling (ADR-0021), so the
   reader is named here. No skill reads the trace.

## Consequences

- **Good**: a rewritten report cannot land a second review of one commit.
- **Good**: an attempt that died before its trace is recorded by its retry.
- **Bad / trade-off**: a second review of the same commit needs a new run, and
  the first report's verdict is not recorded by a rewritten retry; the landing
  then finds no verdict and refuses, which is the safe way to fail.
- **Honest limitation**: a broker posting as an identity the forge reports as
  none of the three in clause 6 does not find its own posts.

## More information

- `docs/specs/reliability.md` (R1 to R4), PRD-21, ADR-0009, ADR-0024.
- Confirmation: `tests/broker-idempotency.test.sh`, and section K1 of
  `tests/forge-broker.test.sh`.
