# ADR-0060: The root guard lets an agent discard a factory record origin/main supersedes

- **Status**: Accepted
- **Date**: 2026-12-26
- **Deciders**: the operator (factory ticket T-196, asked for on 2026-12-14 and approved 2026-12-15); written by the implementer session for T-196; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none. Narrows one refusal of the Claude Code adapter's root guard (`root-guard.sh`, ticket #392): the refusal of every `git checkout` or `git restore` of a tracked file at the root
- **Superseded by**: —

## Context and problem statement

The root guard refuses an agent's discard of a working change in the root
checkout, the incident it was written for (#392). One kind of stale edit
keeps landing there: a session runs `factory move` or edits an item's
record from the root by mistake, then makes the same move on its branch,
and the PR that carries it merges. The root now holds an edit to
`.factory/items/<id>/<record>.md` that origin/main has already moved past,
and the root's `main` cannot fast-forward over it. The edit carries nothing
the default branch lacks, yet only the operator can clear it, because the
guard refuses `git checkout -- <record>` from every agent.

## Decision drivers

1. Every discard that could lose work the default branch lacks stays refused.
2. The exception must be narrow enough to state in one sentence and test from
   both sides.
3. The guard stays offline: it makes no network call on a tool call.
4. Where the guard cannot read what it needs, the answer is the refusal of
   today, never a pass.

## Considered options

1. **Let through the discard of one factory record that the local
   origin/main supersedes** *(chosen)*.
2. **Let through any discard under `.factory/`**: rejected. A root edit
   origin/main has not seen would be lost, which fails driver 1.
3. **Fetch origin before judging**: rejected. A network call on each tool
   call fails driver 3, and the operator's own `git fetch` already keeps
   the local ref current enough for a stale-edit case.

## Decision outcome

Chosen: **option 1.**

1. **The case.** An agent's Bash call runs `git checkout` or `git restore`
   (not `--staged` alone) where git acts at the root, and its one operand is
   a factory item record: `.factory/items/<id>/<name>.md`, directly in the
   item's directory, whose front matter's `id:` is `<id>`.
2. **Superseded** means that `refs/remotes/origin/main`, as the local
   repository has it, holds that path with the same `id:` and `type:`, and
   either its `updated:` date is later than the working tree's, or its
   latest stage (the last entry of `stages:`) ranks after the working
   tree's, or ranks the same while the working tree's `updated:` is the
   same as origin/main's or older. Stages are ranked by the item type's list
   in `.factory/project.yaml` as origin/main holds it. Both dates must read
   `YYYY-MM-DD` and both stages must rank in that list, or the discard is
   refused.
3. **The guard allows that discard** and prints one stderr line naming the
   item, the record and the short origin/main commit that supersedes it.
4. **Every other discard is refused as before**: a record origin/main does
   not supersede or does not hold, any path outside the factory's items, a
   directory, and a call that names the record together with any other
   operand (another path, a second record, or a tree-ish such as
   `origin/main`). `git stash`, `git reset --hard` and `git clean -f` are
   unchanged.
5. **It fails closed.** A record that is missing from the working tree, a
   record or manifest with no readable front matter or stage list, or a
   missing `origin/main` ref is a refusal. This is the one part of the root
   guard that fails closed, because it only narrows a refusal. The rest of
   the guard still fails open.
6. **Nothing is fetched.** The guard reads the local ref only.

## Consequences

- **Good**: a session can clear its own stale factory edit at the root, and
  the root's `main` can fast-forward without the operator.
- **Bad / trade-off**: a root edit to a record's body is discarded with the
  stale stage move when origin/main has moved the item to a later stage or
  a later `updated:`. At the same stage, a root copy dated later than
  origin/main's may be the operator's edit in progress, so it is refused
  (the session's ruling on PR #1135). An item's text that matters is edited
  on a branch, never at the root.
- **Honest limitation**: a stale local `origin/main` can only refuse more,
  never allow more, because an older ref holds an older `updated:` and an
  earlier stage.

## More information

- Implemented in: factory ticket T-196; held by `tests/root-guard.test.sh`
  section 12.
