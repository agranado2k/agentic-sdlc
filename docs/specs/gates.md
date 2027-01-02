# Gates

The kit's living spec for the **gates** area: each kit gate's **gate mode**,
`off`, `observe` or `enforce`, read from the **gates policy** at the base;
the **gate escape** in `enforce`; and the **verification stamp** every commit
carries, held by the **commit gate** against the **suite runner**'s record.
ADR-0058 is the schema the area stands on; the file's format is the starter a
consumer gets, `templates/docs/specs/README.md`.

Seeded by T-133 from PRD-19's Requirements (factory item, D-05), keeping its
numbers R1 to R24; each requirement joins this file with the ticket that
delivers it — R7 and R8 with T-137, R9 with T-138, R10 to R12, R14, R15 and
R24 with T-134, R13 with T-136, R16, R17 and R23 with T-139, R18 to R20 with
T-140 (who ruled, with T-247), R21 and R22 with T-135. Outside this file a
requirement is cited as `gates/R<n>`, and the docs gate fails one that no
suite under `tests/` names. The kit's own: bootstrap strips it, so no consumer
inherits a spec whose tests it does not have.

R1. The kit SHALL keep one gates policy naming each gate's mode, one of `off`, `observe` or `enforce`. [UC1 1]
R2. A gate SHALL read its mode from the gates policy at the base branch, through the policy reader. [UC1 1]
R3. IF the gates policy cannot be read at the base, or names a mode outside the three, THEN the gate SHALL run in `enforce` and say so on stderr. [UC1 1b]
R4. WHILE a gate is `off`, it SHALL let every change through and record nothing. [UC1 1a]
R5. WHILE a gate is `observe`, it SHALL let every change through, and SHALL record one `gate.observe` event naming the gate, the subject and the reason for each change it would have blocked. [UC1 3; UC3 3]
R6. WHILE a gate is `enforce`, it SHALL refuse each change it judges blocked and record one `gate.block` event naming the gate, the branch and the reason. [UC2 2, 3; UC3 1a]
R7. WHEN an `enforce` gate has blocked twice in a row on the same branch, the gate SHALL let the third attempt through and record one `gate.escape` event naming the gate, the branch and both blocks. [UC2 4]
R8. IF a change passes a gate between two blocks, THEN the count of blocks toward the escape SHALL restart at zero. [UC2 3a]
R9. IF a `gate.escape` names a pull request's branch, THEN the landing script in lane mode SHALL hold that pull request with the token `gate-escape`. [UC2 5]
R10. Each commit message SHALL be able to carry one `Verified-by:` trailer whose words come from the closed list `suite`, `acceptance`, `review`, `verifier`, `manual`, `none`. [UC1 2]
R11. WHEN a commit is made, the commit gate SHALL record one `commit.stamp` event naming the commit's tree and the stamp's words, or `missing`. [UC1 4]
R12. WHILE the commit gate is `enforce`, it SHALL refuse a commit whose stamp is missing or holds a word outside the list. [UC2 2]
R13. WHILE the commit gate is `enforce`, it SHALL refuse a commit whose stamp claims `suite` when the trace holds no `suite.run outcome=pass` for that commit's tree. [UC2 2, 2a]
R14. The commit gate SHALL accept the stamp `none` in every mode. [UC2 2b]
R15. The commit gate SHALL start in `observe` in the shipped gates policy. [UC1 1]
R16. The root guard's fail-open cases (a call it cannot parse, a root it cannot resolve, a library it cannot load) SHALL be one gate, `root-guard-open`, run in its mode. [UC3 2, 3; UC3 1a]
R17. A refusal the root guard makes by its own rules today SHALL be made in every mode of `root-guard-open`. [UC3 2a]
R18. `gate report <gate>` SHALL list each `gate.observe` of that gate since its mode last changed, with its subject, reason, date, ruling and who ruled. [UC4 1]
R19. `gate rule <event> right|wrong` SHALL record one ruling per event and outcome, naming who ruled, `operator` or `session`, and record nothing on a repeat. The operator's ruling after a session's is no repeat. [UC4 2]
R20. `gate report` SHALL end with `ready: enforce` only when the operator ruled every listed case `right`, and with `not-ready: <n> wrong` or `not-ready: <n> unruled` otherwise. [UC4 3, 3a, 3b]
R21. WHEN `agentic-sdlc suite` runs, it SHALL run every script in `tests/` and record one `suite.run` event naming the tree it ran on and the outcome `pass` or `fail`. [UC2 2a]
R22. IF the working tree differs from the index when `agentic-sdlc suite` runs, THEN the `suite.run` event SHALL name the working tree's content, so that a claim is backed only for the tree the suite saw. [UC2 2a]
R23. WHEN this PRD changes the root guard or a git hook, that tool SHALL first be ported to the Rust program with its existing suites passing unchanged. [UC3 1]
R24. The commit gate SHALL judge every commit, whether or not an agent-harness marker is set. [UC1 2]

## The commit gate

`.githooks/commit-msg` forwards each commit's message to
`agentic-sdlc commit-msg <message-file>`, the gate `commit-stamp`
(`GATE_COMMIT_STAMP`). Its steps, in order:

1. The gate reads its mode at the base. In `off` it stops there, recording
   nothing.
2. It reads the message's trailers as git reads them. The words of
   `Verified-by:` are split at commas and blanks; a repeated trailer adds its
   words.
3. Each word is held to the vocabulary checker's field `verified-by`, in the
   vocabulary policy as the base has it. A policy the base cannot give, or
   one that declares no such field, holds the words to the shipped list.
   `none` passes whatever the list holds.
4. It records one `commit.stamp` on `tree:<id>`, the tree being committed:
   `stamped` or `unknown` with the words, or `missing`. A commit `enforce`
   refuses is judged too, so its `commit.stamp` stands beside its
   `gate.block`.
5. A stamp that claims `suite`, alone or beside other listed words, is held to
   the trace: the latest `suite.run` on that `tree:<id>` must be a `pass`. A fail,
   a run on another tree, or no run leaves the claim unbacked; its
   `commit.stamp` is still `stamped`. No other word is checked.
6. A missing stamp, an unknown word or an unbacked claim goes to the mode
   switch as `missing`, `unknown` or `unbacked`; any other commit is a pass,
   which ends a run of blocks.

**The trace a claim is held to** is found as the gate escape's is: an
environment `TRACE_DIR` first, else the one the base's trace policy names, so a
branch cannot point its own policy at a forged run.
A trace that is unconfigured or cannot be read holds no run: in `enforce` a
`suite` claim is refused there, and `none` still passes. The suite runner
records under the trace policy its caller names, so a run made under another
policy than the commit's backs nothing.

**The commits it does not judge**, each unrecorded:

- One on an unborn HEAD, a repository's first or an orphan branch's: HEAD
  names no commit yet, and bootstrapping a project ends in exactly that one.
- One the program could not run the gate for. The hook refuses on the
  program's exit 1 alone, so with no program on PATH, or one older than the
  hook, the commit lands in every mode, with one stderr line saying so.
- One with an empty message, which git aborts after asking the hook, and the
  gate calls empty what git does: a `git commit` message of `Signed-off-by:`
  lines alone (`-s` with no text) is empty; a `git merge` one is not, unless
  `git merge --continue` makes the commit; and under the cleanup mode
  `verbatim` only a message with nothing in it is. Git hands the hook no
  cleanup mode, so where the mode decides, the gate reads `--cleanup` from
  the command line of the git that runs it, then `commit.cleanup`. Where
  `ps` cannot list that command line, the configuration alone names the mode
  and a `git merge` is read as a `git commit`; on a system with no `/proc`
  the line is read at its blanks, so a word of a message may pass for an
  option. With `--allow-empty-message` git makes the commit, unjudged.
- One git runs no `commit-msg` hook for: a cherry-pick, a rebase's picks, a
  revert that opens no editor, and any commit made with `--no-verify`. A
  merge commit and an amend do run it.

On a detached HEAD the branch is recorded as `HEAD`, and a character of a
branch name outside printable ASCII as `_`, the trace's shape for a branch.

## The root guard's open cases

The adapter's root guard, `agentic-sdlc root-guard`, hands a call it cannot
judge to the gate `root-guard-open` (`GATE_ROOT_GUARD_OPEN`, `observe` as
shipped), and exits 2, the agent harness's refusal, where the switch blocks:

- `unloaded` — `hook.lib.sh`, beside the hook, is missing, does not parse or
  defines no `hook_root`. It is asked first, before the payload is read.
- `unresolved` — the library names no root checkout, the hook lying in no
  repository.
- `unparsed` — the payload is no JSON value, and what the guard judges by
  cannot be read from it: the tool's name, an editing tool's path or a Bash
  call's command. A truncated payload whose tool and path are whole is judged
  by the guard's rules, as before the gate; JSON that names no tool, and a
  tool the guard does not judge, are calls it read.

**A call it read is a pass**, a refusal by its own rules included: it ends a
run of blocks, and is no case of the gate.

**The checkout judged from** is the one that holds the hook, whose policy
reader and trace script it runs (ADR-0058 clause 2). The hook runs on every
guarded call, so it never runs the scripts of the linked worktree or the
repository the caller stands in. The branch is the caller's, so a linked
worktree's calls count on its own, and the hook's checkout's for a caller
outside the repository. A session started inside a worktree runs that
worktree's copy of the hook, and so its scripts. Two callers stand apart
(ADR-0066):

- One in another repository, where the hook's checkout has no gates policy at
  its base, has nothing to be judged by: its call goes through unrecorded. Any
  other caller meets R3's `enforce` there.
- One whose hook lies in no repository is judged from the checkout the caller
  stands in, whichever repository that is. Where the caller stands in none
  either there is no base to read: the gate is R3's `enforce`, and with no
  trace to count blocks in, every guarded call is refused and none escapes.

**The subject** is `branch:<name>`, the branch spelled as the commit gate
spells it: a call the guard could not read names nothing else.

## The gate escape

`agentic-sdlc gate pass <gate> --subject <type:ref> --branch <name> [--base <ref>]`
is the call a gate makes on a change it lets through (ADR-0058 clause 8). In
`enforce`, `gate check` reads the gate's **run of blocks** on the branch from
the clone's trace — its `gate.block` events there since its last `gate.pass`
or `gate.escape` — and with two in the run lets the attempt through, exit 0,
recording one `gate.escape` whose `data.blocks` names both, in place of a
third `gate.block` — only once that record is written: an escape whose
`gate.escape` the trace cannot take is blocked, exit 1, so an unrecorded
escape never leaves the run standing for every later attempt. `gate pass`
records one `gate.pass` only while a run stands, and nothing in `off`; a pass
that ends no run writes nothing, and its exit is 0 but for a caller error, 2.
The run is per clone's trace, so a worker in another clone does not share it,
and an unconfigured trace holds no run: nothing escapes there.

The run is read from the trace directory **the base's** trace policy names
(T-228), never the branch's: an environment `TRACE_DIR` first, as the trace
script takes it; else the policy file `TRACE_CONFIG` names, or
`scripts/trace.config.sh` — read at the base through the policy reader when it
lies in the checkout, by its spelling or once resolved. A branch that points
its trace policy at a trace holding forged blocks therefore counts none of
them, and a trace policy the reader cannot give at the base fails closed to no
run: a block stays a block. So does a trace holding an event file that cannot be
read. Only a `TRACE_CONFIG` outside the checkout, which
the caller's environment names and no branch commits, is read as it stands.

**A pass does not read the whole trace** (T-259, ADR-0069). The trace
directory holds a **reading mark**, `gate-mark`: how far into the event files
the last reader got and which gates' runs stood there, on which branch.
`gate pass`, and each call the root guard reads, reads only what was appended
since, whichever program appended it, and moves the mark. The mark is derived:
one that is missing, damaged, of another format or not made from the trace's
beginning is set aside and the trace read whole once, and it can be deleted at
any time. It moves no count. Where it says a run stands, the whole trace is
read before `gate.pass` is recorded, and `gate check` counts the blocks of an
escape in the whole trace, never in the mark. An unconfigured trace is given
none.

**The lane holds what escaped** (R9, ADR-0067). In lane mode the landing
script reads the trace's `gate.escape` events right after its own `escape`
check and before `path`, and holds a pull request whose head branch one of
them names: `lane: held gate-escape`, exit 4, recorded as every hold is
(runtime/R82, runtime/R91). The branch is compared whole, spelled as the gate
spells it. A trace with an event file that cannot be read, a gate event there
that is no JSON, or a head branch the forge did not name holds with the same
token. The operator lands such a pull request by the ordinary path. A
`gate.escape` does not expire, so a later pull request from a branch of that
name is held too; and only an escape in the clone's own trace is seen, since
each clone keeps its own.

## The gate report

`agentic-sdlc gate report <gate>` prints one line per case, oldest first —
`<event> <subject> <reason> <date>`, then `right` or `wrong` with who ruled,
`operator`, `session` or `unknown`, or `unruled` — then the verdict line, and
exits 0. It changes no policy: promotion is a reviewed change to the gates
policy.

- **When the mode changed** is the committer date of the newest commit, on
  the base's first parents, that changed the gate's own mode: a change made
  on a branch dates from its merge. A gate whose mode never changed counts
  from the commit that brought the policy to the base. Another gate's line is
  no change, and nor is a commit whose policy the reader cannot read.
- **A shallow clone that does not reach that commit** lists every case the
  trace holds, and one stderr line says so.
- **No case is `not-ready: 0 unruled`**: an empty list is no evidence.
- **Only the operator's `right` counts toward `ready: enforce`.** A case whose
  latest ruling is `right` by anyone else counts as unruled; a latest `wrong`
  counts as wrong, whoever made it.
- **A `gate.ruling` that names no one** was written before the event said who
  ruled. It reads `unknown`, and its `right` counts as unruled: nothing shows
  that the operator made it. The operator rules on the case again.
- **No reading is no verdict**: exit 1 with one stderr line when the base,
  the gates policy there or the trace cannot be read, the trace is
  unconfigured, or it holds a gate event that is not JSON. Exit 2 is a caller
  error.
- The trace is the one the base's trace policy names, as the gate escape's is.

`agentic-sdlc gate rule <event> right|wrong` records one `gate.ruling` on
`gate:<gate>`, its `data.by` the ruler: `session` when an agent-harness marker
is set in the environment, `operator` otherwise, decided as the ruling
recorder decides it (ADR-0048) and never by an argument. A process that clears
the markers reads as the operator, so `by` is a record, not a lock.

**A ruling whose outcome is the event's latest records nothing** when the same
ruler or the operator made that latest one; any other is recorded and becomes
the latest. So right, wrong, right records three; the operator's `right` after
a session's is recorded; and a session's `right` after the operator's is not,
and leaves the operator's standing.

Exit 0 is ruled, 1 a ruling the report could not read back, 2 a caller error
or an event the trace does not hold as a `gate.observe`. A gate ruling is the
operator's act: an agent never runs `gate rule` unless the operator tells it
to.

## The suite runner's rulings

The operator ruled on T-135's decision brief (operator, 2026-12-15):

1. **Every `tests/*.sh` is a script of the suite**, `tests/lib.sh` included:
   the set the kit's documented loop, `for t in tests/*.sh`, runs. Nothing
   below `tests/` and nothing not ending `.sh` runs.
2. **The tree is taken once, before the first script runs**, so a script
   that writes into the tree, or an edit made during the run, does not move
   the tree the run names.
3. **`agentic-sdlc suite` takes no argument**: any argument is exit 2 with
   nothing run and nothing recorded, so a pass never stands for part of the
   suite.
4. **No suite is exit 2 with nothing recorded**: outside a git repository,
   with no `tests/` directory, or with no `*.sh` in it.
5. **A tree's latest `suite.run` must be `pass` to back a `suite` claim** —
   the commit gate's rule (gates/R13, T-136): a later fail on the same tree
   withdraws the claim. The runner records every run, either outcome.
6. **Its output**: each script's own output passes through; after each
   script one line, `pass tests/<name>.sh` or `fail tests/<name>.sh (exit
   <n>)`; the last line `suite: pass|fail tree:<id>`. Every script runs, in
   name order, from the repository's top, never stopping at a failure; exit
   0 when every script passed, 1 when any failed, 2 a caller error.

The tree is named through a throwaway copy of the index: every change and
every untracked file git does not ignore is added to the copy, and the copy's
tree is the one named — the index's own tree when the working tree matches
it. The checkout's index is never written.
