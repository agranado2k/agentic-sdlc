# ADR-0062: A stale stack run whose checkout was removed is closed by its id, stopped

- **Status**: Accepted
- **Date**: 2026-12-27
- **Deciders**: the operator (factory ticket T-222, approved 2026-12-26); written by the implementer session for T-222; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: —; sits beside ADR-0028 (which closes a run with no registry entry) and narrows ADR-0026's stack-run state
- **Superseded by**: —

## Context and problem statement

A run begun with `begin` is registered (ADR-0026) with the checkout it was
begun in, and its id sits on that checkout's run stack. When the checkout is
a linked worktree that is later removed, nobody can close the run. `end <run>`
reads the stack of the checkout it stands in, so it refuses from anywhere
else. `end --unregistered` (ADR-0028) closes only a run with no registry
entry, so it refuses this one. The id stays on the removed checkout's stack
file, so `runs` reads the run `live` for ever.

## Decision drivers

- **Never close a run an owner can still close** (ADR-0028's first driver).
  A checkout that still exists still has an owner who can stand in it.
- **Explicit, and only for this case.** This is not a general force-close.
- **Nothing written on refusal.**
- **A reader tells it from an owner's end.**

## Considered options

1. **A named form, `end --stale <run>`, for a registered stack run whose
   checkout is gone** *(chosen)*.
2. **Widen `end --unregistered` to take registered runs too.** Rejected:
   ADR-0028 defines that form by the absence of an entry, and its marker,
   `data.via=unregistered`, would then lie about a registered run.
3. **Let `end <run>` close any registered run that is not on the caller's
   stack.** Rejected for ADR-0028's reason: it would close a run an owner
   can still reach.

## Decision outcome

Chosen: **option 1.**

1. **`runs` reads a stack run `stale` once the checkout its entry names no
   longer exists.** This holds even when its id is still on that checkout's
   stack. A stack whose checkout is gone has nobody left to read it.
2. **`sh scripts/trace.sh end --stale <run> reason=<text> [<field>=<value> …]`**
   appends one `run.end` for `<run>`. It carries `outcome=stopped`, the
   reason given, the `parent` the run's entry names and `data.via=stale`.
   The run's id then leaves every stack file keyed on the removed checkout,
   and its registry entry goes.
3. **It closes a run only when all four hold**: the run has a registry
   entry; the entry says `opened=stack`; the checkout the entry names no
   longer exists; and the log has no `run.end` for the run. Any other run
   is refused, exit 2, with nothing written. A run whose checkout exists
   goes to its owner's `end <run>`. A detached run goes to `end <run>` from
   anywhere. A run with no entry goes to `end --unregistered`.
4. **The outcome is the form's own and a reason is required**, as for
   `--unregistered`. Unconfigured, it is the silent no-op every call is.

## Consequences

- **Good**: a run left on a removed worktree's stack closes with one command
  from the root checkout, and `runs` stops listing it as live.
- **Good**: a reader can tell such an end apart by `data.via=stale` and
  `outcome=stopped`.
- **Bad / trade-off**: `scripts/trace.sh` is shared layer, so the form ships
  in the next release.
- **Honest limitation**: "no longer exists" means the path is gone. A
  checkout removed and then re-created at the same path reads as live again.

## More information

- Built for factory ticket T-222.
- Held by `tests/trace.test.sh` section 48.
