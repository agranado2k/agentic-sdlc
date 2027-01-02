# ADR-0068: The landing script keys what it does at the forge, and finishes a merge its own run already made

- **Status**: Proposed
- **Date**: 2027-01-02
- **Deciders**: the operator for what PRD-21 (approved 2026-12-05) and T-143's acceptance tests (approved at `fcea72b0`) ask, marked **[operator]**; the implementer session for T-143 for what is marked **[session]**, open until the operator confirms it
- **Supersedes / amends**: amends ADR-0063 clauses 1 and 2, which gain the landing script's steps and where their keys sit. Builds on ADR-0019, ADR-0047 and ADR-0049, whose refusals and holds are unchanged for a pull request that is still open
- **Superseded by**: —

## Context and problem statement

A merge the forge took can still be reported as failed. The landing script then
recorded no landing, and when run again it refused the pull request as "not
open": the base held a merge with no record and no tag. A notice issue the
forge filed and reported failed was filed twice. ADR-0063 gives each outward
action a key. What it does not say is where a merge keeps its key, how two
escapes in one run are told apart, and what a retry does with a merge it finds.

## Decision drivers

- Only this run's own merge may be finished without being judged again.
- What is found must not depend on an index that lags what was just done.
- With no run open, nothing changes.

## Considered options

1. **The marker on the first line of the merge commit's body, the title under
   it** *(chosen)*.
2. **The marker after the title, on the same line.** Rejected: a title may end
   with the same text, so a stranger could write one.
3. **A `git` trailer.** Rejected: a second spelling of the key, and a trailer
   read from the last paragraph is one a title can be.

## Decision outcome

1. **Each merge, pull request and issue the landing script makes carries its
   run's key**, asked of the forge before it is made; the forge decides, and
   one that does not answer is `unknown-outcome` **[operator]**.
2. **The merge's key opens the merge commit's body**, then a blank line, then
   the title the forge would have written there **[session]**. A title is one
   line, so no merge worded by the forge reads as this run's. A merge the lane
   made ends with the line `via: lane`, and a retry whose `--lane` does not
   match it is refused **[session]**: the lane's landings are the ones its
   escapes may revert.
3. **The steps** are `merge`, and `escape-revert-<N>`, `escape-fix-<N>`,
   `escape-notice-<N>` and `base-red-notice-<N>`, `<N>` the pull request the
   action is about **[session]**: one run may answer several escapes.
4. **A pull request this run already merged is finished, not judged again**
   **[session]**: no refusal and no lane hold applies to a merge already made,
   since each would leave it unrecorded. Its release is tagged, its workflows
   are waited for, and its landing is recorded with what the trace says at its
   head. Any other merged pull request is refused as before.
5. **A landing the trace already holds is not recorded or asked about again,
   and its failed runs are not re-run** **[session]**; its workflows are read
   again, so the exit status is the one of now. A first attempt that died at
   the verdict's prompt leaves no verdict, and the retry says it asked none:
   the landing script reads no `feedback` (ADR-0019).
6. **An issue is found in the forge's listing of what this login filed**, its
   latest 200, not by the forge's search alone **[session]**: the search index
   lags an issue just filed. The fix ticket is first looked up by its title
   through the search, as before, then by its key in the listing.
7. **A revert pull request is found by its branch**, as ADR-0049 has it: the
   branch names the escape, so it finds any run's attempt **[session]**.
8. **Under a run, a pull request the forge cannot read is exit 69**, no longer
   exit 2 **[session]**, as the broker and the lookup answer. In an escape the
   lane still holds with `escape`, exit 4, and names `unknown-outcome` on
   standard error.

### Consequences

- Good: a lost answer no longer leaves a merge unrecorded or a release untagged.
- Good: a notice is filed once per run.
- Bad: `git log` shows a marker line above the title of a landing made in a run,
  and a reader of a landing's title must pass over it, as the outcome recorder
  and the review replay do.
- Bad: a landing run by hand with no run open has no key, so its retry is
  refused as before.
- Neutral: a retry under another run is not a retry. It refuses a merged pull
  request, and files its own notice.

## Confirmation

`tests/land-idempotency.test.sh`, and `tests/land-idempotency-edges.test.sh`
for clauses 2 to 6 and 8.

## More information

`docs/specs/reliability.md`, PRD-21, ADR-0063. The question of which layer may
retry a release's failed run is T-141's, answered there: the landing script
keeps its one re-run.
