# ADR-0066: The root guard's gate lets a session in another repository through when the hook's checkout has no gates policy at its base

- **Status**: Accepted
- **Date**: 2027-01-01
- **Deciders**: the implementer session for factory ticket T-139, which chose the exception as built; **confirmed by the operator on 2027-01-01**
- **Supersedes / amends**: amends ADR-0058 clause 3 for the gate `root-guard-open` alone, in the one case of clause 1 below, as a new record
- **Superseded by**: — (amended 2027-01-01: the operator's confirmation, on the Deciders line)

## Context and problem statement

T-139 hands each call the root guard cannot judge to the gate
`root-guard-open`. Two rules then meet in one case:

- **ADR-0058 clause 3** (gates/R3): a gates policy the reader cannot give at
  the base, one missing there included, runs the gate as `enforce`, and one
  stderr line says so. The guard maps that to exit 2.
- **gates/R23**: a tool PRD-19 changes keeps its existing suites "passing
  unchanged". The guard's suite is `tests/root-guard.test.sh`.

The case is a session that stands in another repository than the hook, where
the hook's checkout has no gates policy at its base. That suite is in it: it
runs the hook of a fixture repository while standing in the kit's checkout, and
its fixtures hold no gates policy. It expects a payload that is no JSON, an
empty one and a missing or broken `hook.lib.sh` to go through with exit 0.
Clause 3 refuses each. Other cases of it expect one line on stderr, and clause
3 adds its `runs enforce` line to every call the guard reads. With the
exception removed, nine of the suite's assertions fail: four for the refusals,
five for the added line. So in this case clause 3 and R23 cannot both hold.

A second question came up with it: whose scripts the hook runs to read the
mode. Reading a mode runs a checkout's `scripts/policy.sh`, and recording an
event runs its `scripts/trace.sh`, on every guarded call.

## Decision drivers

1. R23 and its approved acceptance test hold as the operator approved them.
2. A hook runs no script of a repository it does not guard.
3. Clause 3 gives way in as few cases as the first driver needs.

## Considered options

1. **An exception for a session in another repository** *(chosen)*: no suite
   changes, and clause 3 holds for every other session.
2. **Change the setup of `tests/root-guard.test.sh`** so its fixtures hold a
   gates policy, and drop the exception: clause 3 then holds everywhere.
   Tenable, and the cleaner rule. Rejected by this session because R23 says
   the suite passes unchanged, and setting that aside is the operator's act.
3. **Judge such a session from the repository it stands in**: rejected. The
   hook would run that repository's scripts on every guarded call, an
   untrusted clone's included, which is against driver 2.

## Decision outcome

Chosen: **an exception for a session in another repository**.

1. **The exception.** A call the guard cannot judge goes through, exit 0, with
   no event and no stderr line, when all of these hold: the hook lies in a
   checkout; the session stands in a checkout of another repository, one whose
   common git directory is not the hook's; the hook's checkout has a base
   (ADR-0058 clause 4) that resolves to a commit; and that commit holds no
   `scripts/gates.config.sh`. A call the guard reads then prints no
   `runs enforce` line either: the gate does not run there.
2. **Everything else keeps clause 3.** A session in the hook's own repository,
   in one of its linked worktrees or in no repository meets `enforce` with no
   policy at the base. So does one in another repository where the hook's
   checkout has no base, or has a policy there that the reader cannot give.
   The guard's own rules refuse in every case, this one included (gates/R17).
3. **Whose scripts run.** The hook runs the policy and trace scripts of the
   checkout it lies in, never those of the linked worktree or the repository
   the session stands in. **One way is left for another checkout's scripts to
   run from the hook:** a hook that lies in no repository has none of its own,
   and runs the `scripts/policy.sh` and `scripts/trace.sh` of the checkout the
   session stands in, whichever that is. The approved R16 test on a root the
   guard cannot resolve relies on it: it runs such a hook and expects the mode
   of that checkout's base.
4. **Explicit non-goal**: no other gate gains an exception. The commit gate
   and `agentic-sdlc gate check` keep clause 3 whole.

## Consequences

- **Good**: `tests/root-guard.test.sh` passes unchanged, and a session in an
  untrusted clone does not have that clone's scripts run by a hook that lies
  in a repository.
- **Bad / trade-off**: in the excepted case a call the guard could not judge is
  let through **unrecorded**. No event counts it and no line on stderr says so,
  so `agentic-sdlc gate report root-guard-open` never shows it. Landing
  `scripts/gates.config.sh` on the hook's base branch ends the exception there.
- **Honest limitation**: clause 3's remaining way means a hook kept outside
  every repository runs the scripts of whatever clone a session is opened in.
  The adapter's README says to keep the hook inside the repository it guards;
  nothing checks it.
- Held by `tests/root-guard-open-edges.test.sh`, for the exception, its limits
  and whose scripts run, and by `tests/root-guard-open.test.sh`, for a hook in
  no repository.

## More information

- Implemented in: factory ticket T-139, pull request #1188
  (`src/root_guard/open.rs`).
- Related: ADR-0058 clauses 2 to 4, `docs/specs/gates.md` ("The root guard's
  open cases"), ADR-0039.
