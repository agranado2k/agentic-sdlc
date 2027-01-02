# Evidence

The kit's living spec for the **evidence** area: a change scored by an
outside tool, so that it is judged by evidence about its tests and not only by
the tests passing. ADR-0065 is the decision it stands on; the file's format is
the starter a consumer gets, `templates/docs/specs/README.md`.

Seeded by T-157 from PRD-20's Requirements (factory item, D-05), keeping its
numbers R1 to R17. T-157 delivered R1, and R3 and R7 for the CRAP run; T-260
narrowed R1 to the functions the change touched (ADR-0070); T-158
brings the mutation run under the same two. Outside this file a requirement is
cited as `evidence/R<n>`, and the docs gate fails one that no suite under
`tests/` names. The kit's own: bootstrap strips it, so no consumer inherits a
spec whose tests it does not have.

R1. WHEN `agentic-sdlc evidence crap --base <ref>` runs, it SHALL run crapper on the code changed since `<ref>` and print one line per changed function with its CRAP score. [UC1 2]
R3. Each evidence run SHALL record one `evidence.crap` or `evidence.mutation` trace event with its scores and outcome. [UC1 3, 5]
R7. IF a tool is not installed, THEN the wrapper SHALL record the outcome `unavailable` and print the install command. [UC1 2a]

## The CRAP run

`agentic-sdlc evidence crap --base <ref>`, in order:

1. The change is every commit after the merge base of `<ref>` and `HEAD`. The
   caller's uncommitted edits are no part of it.
2. The evidence policy, `scripts/evidence.config.sh`, is read at `<ref>`
   through the policy reader, and never run. One that is missing there, does
   not parse, holds anything but assignments, or gives a threshold or a pin
   out of shape is one `fail-closed` line, exit 3: nothing runs, and nothing
   is recorded.
3. crapper's `--changed` takes no base: it selects the files `git status`
   lists as added or modified. So it runs in a throwaway worktree of `HEAD`
   whose index and `HEAD` are the merge base. The caller's working tree, index
   and `HEAD` are only read, no hook of the project's runs for the worktree,
   and it is removed when the run ends, by a signal too.
4. Coverage is crapper's to run. For JavaScript it runs the project's own
   `coverage` script; a tree that changes JavaScript and has no `package.json`
   is offered one in the throwaway worktree, holding Node's built-in coverage
   written as LCOV and no dependency. npm, pip, uv and cargo are told to stay
   offline; nothing else is kept off the network.
5. crapper's `.metrics/crap.edn` is read into three closed fields: namespace,
   function and score. Any `.metrics` the commit carries is removed first, so
   a result is this run's own. crapper's other text is neither printed nor
   recorded, and a name that is not one printable word is shown as `?`, its
   score still judged.
6. Of the functions crapper scored, those the change added or gave another
   text are judged, and any the run cannot tell about; the next section says
   how. The others are neither printed nor recorded.
7. One line per function judged, `<namespace>#<function> <score>`, ` over`
   after a score above the threshold; then `crap: <outcome>`. With no function
   to judge the last line is `crap: pass, no function to judge`.

| Outcome | When | Exit |
| --- | --- | --- |
| `pass` | no function judged scores above the threshold, a change that leaves none to judge included | 0 |
| `over` | one does: 30 passes, 31 is over | 1 |
| `unavailable` | crapper is not on `PATH`, or its run gave no result that can be read | 69 |

A caller error is exit 2: no `--base`, a ref that names no commit, or one that
shares no commit with `HEAD`. Only exit 0 is a pass.

**The event** is one `evidence.crap` on `commit:<head>`, with `data.head`,
`data.base` (the merge base), `data.threshold`, `data.functions`, `data.over`
and `data.scores`, a comma-joined `<namespace>#<function>=<score>` list. A
list too long for the event's line is its blob, one entry a line. An
`unavailable` run carries why in `reason`, and no score. So does a `pass` with
no function to judge: `crapper scored no function`, or `no function crapper
scored was added or changed`. No other run has a reason.

**Which functions the change touched** (ADR-0070). crapper names a function
and gives no line, so its text is looked up by its name, in the changed files
at the head and at the merge base. A function is left out only when all of
this holds:

- its file is JavaScript, TypeScript, Python or Rust;
- the head holds as many functions of that name as crapper scored, and the end
  of each is found, in its file where its namespace is that file's path
  (`src.board` for `src/board.js`), and over all the changed files otherwise;
- each has the same text in the file of the same path at the merge base. The
  text runs from the decorators or attributes above the function to its end.

So a function that is new, rewritten, renamed or moved to another file is judged, whatever it
scored, and so is one shown as `?`. A function left alone is not, though its
score moved with its tests.

**Known limits.**

- Functions of one name in a file are judged together, and over all the
  changed files where the namespace is not the file's path: when one is
  touched, each one crapper scored is judged.
- A function whose end cannot be found, a bracket in one of its strings being
  the usual cause, is judged though the change left it alone. So is every
  function of a changed file in another language, and one that is a property
  of a TypeScript object, which reads like a type.
- Finding a function is a reading of its text, not a parse: one laid out
  against its language's habits can be cut short, and a change past the cut is
  missed.
- The throwaway worktree holds what git tracks, so a project whose coverage
  needs an untracked install, such as `node_modules`, has none there. What
  crapper then does, fail or score the code as uncovered, is not yet seen.

## Not built yet

The fence keeps these out of the gate's reading, since no suite holds them
yet. The ticket that delivers one moves its line above, beside the test that
names it: T-158 R2 and R8, T-159 R4 to R6 and R9, T-160 R10 and R11, T-162 R12
to R15, T-163 R16, and T-161 R17.

```md
R2. WHEN `agentic-sdlc evidence mutation --base <ref>` runs, it SHALL run mutator on the code changed since `<ref>` and print the killed and surviving counts and one line per surviving mutant. [UC1 4]
R4. The `crap-diff` gate SHALL judge a change blocked when any changed function scores above the evidence policy's CRAP threshold, 30 as shipped. [UC1 3]
R5. The `mutation-diff` gate SHALL judge a change blocked when any mutant survives in the changed code. [UC1 5]
R6. Both gates SHALL run on PRD-19's modes, and SHALL start in `observe` in the shipped gates policy. [UC1 1, 1a]
R8. A mutation run SHALL stop at the evidence policy's mutant limit or time limit, 50 mutants and 10 minutes as shipped, whichever comes first, and record the outcome `capped` with the counts so far. [UC1 4a]
R9. WHILE a gate is `enforce`, an outcome of `unavailable` or `capped` SHALL be judged blocked. [UC1 Accept]
R10. The check-table reader SHALL accept `crap` and `mutation` rows. [UC1 6]
R11. WHEN `/implement` opens a PR, it SHALL put the latest evidence results for the PR's head in the check table's `crap` and `mutation` rows. [UC1 6]
R12. WHEN `agentic-sdlc evidence install` runs, it SHALL list the project's languages, the tools covering each at the evidence policy's pinned versions, and the commands it would run. [UC2 2]
R13. `agentic-sdlc evidence install` SHALL run nothing before the person answers `yes`, and SHALL exit non-zero with nothing run on any other answer. [UC2 3, 3a, 3c]
R14. IF a project language is covered by neither tool, THEN `evidence install` SHALL list it as `not covered` and offer nothing for it. [UC2 2a]
R15. WHEN an install command has run, `evidence install` SHALL check that the tool reports its pinned version, and SHALL fail naming the tool when it does not. [UC2 3, 3b]
R16. WHEN bootstrap is answered yes to the evidence gates, it SHALL copy in a workflow running both gates in `observe`; answered no, it SHALL copy nothing for them. [UC3 2, 2a]
R17. In the kit, the evidence gates SHALL score the Node docs harness's validators, and `scripts/mutation.kit.sh` SHALL stay as the whole-validator baseline. [UC1 2, 4]
```
