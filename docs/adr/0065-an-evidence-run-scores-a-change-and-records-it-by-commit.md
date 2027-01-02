# ADR-0065: An evidence run scores a change in a throwaway worktree and records it by head and base

- **Status**: Accepted
- **Date**: 2027-01-01
- **Deciders**: the operator for what PRD-20 (approved 2026-12-05) and T-157's acceptance test (approved at `bfe0e8f0`) ask, marked **[operator]**; the implementer session for T-157 for what is marked **[session]**, each the choice easiest to take back, and **all of them confirmed by the operator on 2027-01-01**: the marks say who made a choice, not that one is open
- **Supersedes / amends**: amends ADR-0024 clause 1, which gains the two kinds of clause 4 below; a new record because ADR-0024 takes no further in-place amendment (ADR-0021 clause 5), as ADR-0058 did. Builds on ADR-0039 (a judging policy is read at the base, failing closed) and ADR-0034 (the required keys)
- **Superseded by**: — (amended 2027-01-01: the operator's confirmation of every **[session]** choice, on the Deciders line; amended 2027-01-02 for T-260: ADR-0070, Proposed, settles the untouched function in a changed file, which the consequences below leave to T-159)

## Context and problem statement

A green suite says the tests passed, not whether they would have failed had
the code been wrong. PRD-20 scores each change with two outside tools:
crapper, complexity weighed against coverage per function (CRAP), and mutator,
the mutants a suite lets survive. Seven tickets build on the first run's
answers (T-158 to T-163): what "the change" is, where the limits are read,
what of a tool's output is believed, and what the trace keeps.

crapper's `--changed` takes no base. It selects the files `git status` lists
as added or modified, so on a clean checkout of a committed branch it selects
nothing, writes nothing, and leaves an earlier result file where it was.

## Decision drivers

1. A run that did not measure is never a pass.
2. No branch loosens the limit that judges it (ADR-0039).
3. A tool's output is data: none of its free text reaches a prompt.
4. The caller's checkout may hold work in progress, and is only read.

## Considered options

- **A throwaway worktree of the head, its index and HEAD reset to the base**
  *(chosen)* — the whole change reads as an uncommitted one, in a checkout
  nobody works in.
- **The caller's checkout, its index swapped for the run** — rejected: crapper
  writes its result and its coverage into the root it runs in, and a run
  killed half way leaves the swap behind.
- **crapper over the whole project, then filtered by changed file** —
  rejected: its result names a namespace, not a file, and it would measure
  the coverage of code nobody changed.

## Decision outcome

1. **The change is what `HEAD` adds to the merge base of `--base` and `HEAD`**
   **[session]**: a base that moved on after the branch left adds nothing of
   its own. It is put before crapper in the throwaway worktree **[session]**;
   that the caller's working tree, index and `HEAD` are left as they were is
   **[operator]**.
2. **The limits and the pins are the evidence policy's**,
   `scripts/evidence.config.sh`, read at the base through the policy reader
   **[operator]**, and then read, never run. It ships filled: the CRAP
   threshold 30, the mutant limit 50, the time limit 10 minutes, and a full
   commit id for each tool, since neither has a tag, a release or a checksum
   (T-156). There is one pin per tool, not one per language: one install of a
   tool serves every language it covers. A value out of shape fails closed
   like an unreadable file, exit 3, and records nothing **[session]**.
3. **The outcomes are closed**: `pass`, `over`, `survived`, `unavailable` and
   `capped` **[operator]**. A tool that ran and gave no result that can be
   read is `unavailable` too, with the reason on the event **[session]**: to a
   reader it is the same fact, that the change was not measured. The CRAP
   run's exit statuses are 0, 1 for `over` and 69 for `unavailable`
   **[session]**; T-159 gives the run a gate's status by its mode.
4. **Two new trace kinds** (TRACE_KINDS, TRACE_OUTCOMES, TRACE_SHAPES and
   TRACE_REQUIRED in `scripts/trace.sh`); any other outcome is refused, exit
   2, nothing written. That they exist, their outcomes, and that an event
   names the head and the base are **[operator]**; the keys and shapes are
   **[session]**:

   | Kind | Outcomes | Required | Shapes |
   | --- | --- | --- | --- |
   | `evidence.crap` | `pass`, `over`, `unavailable` | outcome, `data.head`, `data.base` | head and base full commit ids, 40 or 64 hex digits; scores printable, no space |
   | `evidence.mutation` | `pass`, `survived`, `unavailable`, `capped` | outcome, `data.head`, `data.base` | head and base the same |

   The subject is `commit:<head>`, and `data.base` is the merge base, so a
   reader finds the result for the exact diff it judges.
5. **Three fields of crapper's result are read**: the function, its namespace
   and its score **[operator]**. A name that is not one printable ASCII word,
   at most 120 characters, with none of the separators, is written `?` and its
   score is still judged **[session]**. A score that is not a plain decimal
   makes the whole result unreadable **[session]**.
6. **Coverage is Node's own where a JavaScript project names none**: a tree
   that changes JavaScript (`.js`, `.mjs`, `.cjs`) and has no `package.json` is
   offered one holding that `coverage` script, in the throwaway worktree, as
   T-156 settled. **Package managers stay offline**
   **[session]**: npm, pip, uv and cargo are told to stay offline, since an
   agent may make the run, and the trust boundary forbids it remote code.

## Consequences

- **Good**: a clean checkout, a dirty one and a hook all score the same
  commits, and none is changed by it.
- **Bad / trade-off**: a run checks the whole tree out once, and the throwaway
  worktree holds only what git tracks. A project whose coverage needs an
  untracked install (`node_modules`) has none there, and what crapper then
  does, fail or score the code as uncovered, is not yet seen.
- **Honest limitation**: crapper scores whole files and names no line, so an
  untouched function in a changed file is scored too. `over` can be about code
  the change did not touch, so no gate may block on it until T-159 settles
  that.
- **Honest limitation**: the program cannot tell which commit the crapper on
  `PATH` was built from, since it reports none. T-162's install checks the pin.
- **Honest limitation**: the offline settings are the package managers' own. A
  test or a tool that reaches the network itself is not stopped by them.
- Scores taken at different pins are not compared; a pin moves by a reviewed
  change to the policy.

## More information

- PRD-20 (factory item, D-05), `docs/specs/evidence.md`, the diary entry of
  2026-12-05 for T-156, ADR-0021, ADR-0024, ADR-0034, ADR-0039, ADR-0053,
  ADR-0058.
- Confirmation: `tests/evidence-crap.test.sh`,
  `tests/evidence-crap-edges.test.sh` and the outcome table of
  `tests/trace.test.sh` section 22.
