# ADR-0058: A gate reads its mode from the gates policy at the base

- **Status**: Accepted
- **Date**: 2026-12-15
- **Deciders**: the operator (PRD-19, 2026-12-05; the rulings on factory ticket T-133's decision brief, Q1 to Q5, operator, 2026-12-15); written by the planner session for T-133; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: amends ADR-0024 clause 1, which gains the seven kinds of clause 7 below; recorded as a new record because ADR-0024 takes no further in-place amendment (ADR-0021 clause 5), as ADR-0036 did. Builds on ADR-0039 (a judging policy is read at the base, failing closed), ADR-0034 (the required keys) and ADR-0056 (the trace writes through the program)
- **Superseded by**: —

## Context and problem statement

A kit gate has one behaviour: it blocks, or it does not. A new gate goes from
not existing straight to blocking, so a wrong gate is found by the work it
stops, and the only way back is a bypass variable that leaves no record.
PRD-19 gives every gate a mode, `off`, `observe` or `enforce`, set in a
policy read at the base, and stamps each commit with how it was verified.

Seven tickets build on one schema: the policy's shape, the command a gate
hands a would-block case to, and the trace kinds every later ticket writes or
reads (T-134 to T-140). The PRD left five questions open that shape those
tickets; the operator ruled on each (operator, 2026-12-15).

## Decision drivers

1. No branch loosens the gate that judges it (ADR-0039).
2. An unknown fails closed, but a gate not yet adopted traps no one.
3. One list of each vocabulary, never two copies to drift.
4. A gate in `observe` adds one event per would-have-blocked change, never
   more (PRD-19 §8).

## Considered options

- **The gates policy as one variable per gate** *(chosen)* — the kit's
  policy-file shape; the policy reader's judging set already holds every
  `scripts/*.config.sh`. A single list variable was rejected: it is not the
  shape any other kit policy takes, and one malformed entry hides the rest.
- **A pass event only when it ends a run of blocks** *(chosen, Q1 (a))* —
  over no pass event, counting blocks per subject (Q1 (b): any changed retry
  restarts the count, and a root-guard call has a new subject every time),
  and over a pass event on every pass (Q1 (c): one trace line per commit or
  tool call).
- **A gate with no line is `off`** *(chosen, Q2 (b))* — over `enforce`
  (Q2 (a)), under which the branch that adds a gate would face it in
  `enforce` before its own line reached the base, with no escape yet landed.
- **The base from a fixed order when none is named** *(chosen, Q3 (b))* —
  over a required `--base` (Q3 (a): a commit-msg hook does not know a pull
  request's base) and over stopping at `origin/HEAD` (Q3 (c): a repository
  with no remote could not be judged).
- **A tree's subject is `tree:<tree object id>`** *(chosen, Q4 (a))* — over
  `branch:<name>` with the tree in a data key (Q4 (b)): a suite run and a
  commit then join on one exact subject.
- **The causes in the trace's shape table** *(chosen, Q5 (a))* — over each
  gate's causes in the gates policy (Q5 (b): a vocabulary read at each
  branch's base that the trace could not check) and over the free-text
  `reason` (Q5 (c): unchecked).

## Decision outcome

1. **The gates policy** is `scripts/gates.config.sh`: one assignment per gate,
   `GATE_<NAME>=off|observe|enforce`, the gate's name (`[a-z][a-z0-9-]*`)
   upper-cased with `-` written `_` — `commit-stamp` is `GATE_COMMIT_STAMP`.
   It ships FILLED with the kit's defaults and has no kit twin: the same file
   here and in a consumer, as the vocabulary policy is. It is a judging file
   (ADR-0039): every gate reads it as the base has it, through the policy
   reader, so a gate is promoted or relaxed only by a reviewed pull request.
   Each gate that joins the modes adds its line, at `observe` first; T-133
   ships the file with no gate line.
2. **The mode switch** is one program command,
   `agentic-sdlc gate check <gate> --subject <type:ref> --branch <name> --reason <cause> [--base <ref>]`,
   which a gate calls on each change it would block. It reads the gate's
   line at the base through the checkout's `scripts/policy.sh` and acts on
   it: `off` exits 0 and records nothing; `observe` exits 0 and records one
   `gate.observe`; `enforce` exits 1, records one `gate.block` and prints one
   line naming the gate, the cause and the branch. Exit 2 is a caller error
   (a missing argument, a gate name, subject or branch out of shape, a cause
   outside the six), with nothing written. The root guard maps its exit 1 to
   its own refusal, exit 2. The events are written through the checkout's
   `scripts/trace.sh`, which reads the trace policy and forwards to the
   program's writer; an emit is never load-bearing (ADR-0024 clause 4).
3. **A readable policy with no line for the gate is `off`** — the gate is
   not adopted yet (Q2 (b), operator, 2026-12-15). **A policy the reader
   cannot give at the base** (missing there, not a regular file, failing
   `sh -n`, or no such base), **a mode word outside the three** (an empty
   one included), **or no base at all runs the gate as `enforce`**, and one
   stderr line, `gate: <gate> runs enforce: <why>`, says so (PRD-19 R3).
4. **The base**, with no `--base` named, is `POLICY_BASE`, then
   `refs/remotes/origin/HEAD`, then a local `main`, then `master`; none
   resolving is clause 3's "no base" (Q3 (b), operator, 2026-12-15). A named
   `--base` wins over `POLICY_BASE`.
5. **The causes are closed** to `missing`, `unknown`, `unbacked`, `unparsed`,
   `unresolved` and `unloaded` — the six PRD-19 names — held as
   `data.cause` by the trace's shape table, the one list: the program reads
   its own `gate.block=cause:` row (Q5 (a), operator, 2026-12-15). A new
   cause is a change to that row.
6. **A commit's tree**, before the commit exists, is the subject
   `tree:<tree object id>` — the id `git write-tree` prints, 40 hex digits
   or 64 in a SHA-256 repository. `commit.stamp` and `suite.run` name it, so
   a suite claim is matched to a commit by its exact subject (Q4 (a),
   operator, 2026-12-15).
7. **Seven new trace kinds**, each with its outcomes and required keys
   (TRACE_KINDS, TRACE_OUTCOMES, TRACE_SHAPES and TRACE_REQUIRED in
   `scripts/trace.sh`); any other outcome is refused, exit 2, nothing
   written:

   | Kind | Outcomes | Required | Shapes |
   | --- | --- | --- | --- |
   | `gate.observe` | `observed` | outcome, `data.gate`, `data.cause` | gate a lowercase word; cause one of the six |
   | `gate.block` | `blocked` | outcome, `data.gate`, `data.branch`, `data.cause` | the same; branch printable ASCII, no space |
   | `gate.pass` | `passed` | outcome, `data.gate`, `data.branch` | the same |
   | `gate.escape` | `escaped` | outcome, `data.gate`, `data.branch`, `data.blocks` | blocks two event ids, comma-joined |
   | `gate.ruling` | `right`, `wrong` | outcome, `data.event` | event an event id |
   | `commit.stamp` | `stamped`, `missing`, `unknown` | outcome | words a comma-joined list |
   | `suite.run` | `pass`, `fail` | outcome | — |

   `gate.observe` and `gate.block` carry the change's subject and the
   branch; `gate.ruling` takes the subject `gate:<gate>`; `commit.stamp` and
   `suite.run` take clause 6's tree. `gate.ruling` is not `ruling`
   (ADR-0048), which rules on a confirm-list item.
8. **The escape learns of a pass from `gate.pass`** (PRD-19 R8, Q1 (a),
   operator, 2026-12-15). A gate calls the mode switch on a pass as well as
   on a would-block case; the switch records one `gate.pass` only when that
   gate's last event on the branch is a `gate.block`, so a pass that ends no
   run of blocks writes nothing, and the count of blocks toward an escape is
   the gate's `gate.block` events on the branch since its last `gate.pass`
   or `gate.escape`. **T-137** adds the pass call and the count; **T-134**
   (the commit gate) and **T-139** (the root guard's fail-open cases) call
   the switch on each pass as well as on each would-block case, once T-137
   has landed the call.

## Consequences

- Each gate a later ticket moves onto the modes adds its policy line and its
  causes come from the six; a seventh cause is a trace schema change.
- A consumer whose base has no gates policy runs any moded gate as
  `enforce`; the gates policy ships in wave A, before the first moded gate
  (wave C's commit gate), so a consumer's update branch meets a readable
  policy with no line for it, `off`.
- `gate check` is a program command: a machine that runs a moded gate needs
  the program on `PATH`, as a configured trace already does (ADR-0056).
- Held by `tests/gate-mode.test.sh` (gates/R1 to R6) and the trace suite's
  outcome table (`tests/trace.test.sh` section 22).

## More information

PRD-19 (factory item, D-05), `docs/specs/gates.md`, ADR-0039, ADR-0024,
ADR-0034, ADR-0048, ADR-0053, ADR-0056.
