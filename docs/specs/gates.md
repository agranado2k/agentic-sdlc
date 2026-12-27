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
T-140, R21 and R22 with T-135. Outside this file a requirement is cited as
`gates/R<n>`, and the docs gate fails one that no suite under `tests/` names.
The kit's own: bootstrap strips it, so no consumer inherits a spec whose
tests it does not have.

R1. The kit SHALL keep one gates policy naming each gate's mode, one of `off`, `observe` or `enforce`. [UC1 1]
R2. A gate SHALL read its mode from the gates policy at the base branch, through the policy reader. [UC1 1]
R3. IF the gates policy cannot be read at the base, or names a mode outside the three, THEN the gate SHALL run in `enforce` and say so on stderr. [UC1 1b]
R4. WHILE a gate is `off`, it SHALL let every change through and record nothing. [UC1 1a]
R5. WHILE a gate is `observe`, it SHALL let every change through, and SHALL record one `gate.observe` event naming the gate, the subject and the reason for each change it would have blocked. [UC1 3; UC3 3]
R6. WHILE a gate is `enforce`, it SHALL refuse each change it judges blocked and record one `gate.block` event naming the gate, the branch and the reason. [UC2 2, 3; UC3 1a]
R7. WHEN an `enforce` gate has blocked twice in a row on the same branch, the gate SHALL let the third attempt through and record one `gate.escape` event naming the gate, the branch and both blocks. [UC2 4]
R8. IF a change passes a gate between two blocks, THEN the count of blocks toward the escape SHALL restart at zero. [UC2 3a]
R21. WHEN `agentic-sdlc suite` runs, it SHALL run every script in `tests/` and record one `suite.run` event naming the tree it ran on and the outcome `pass` or `fail`. [UC2 2a]
R22. IF the working tree differs from the index when `agentic-sdlc suite` runs, THEN the `suite.run` event SHALL name the working tree's content, so that a claim is backed only for the tree the suite saw. [UC2 2a]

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
run: a block stays a block. Only a `TRACE_CONFIG` outside the checkout, which
the caller's environment names and no branch commits, is read as it stands.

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
