# Reliability

The kit's living spec for the **reliability** area: an outward action checked
before it is retried, by its **idempotency key**; one retry layer with a
budget per run; a skill hash on every spawn; missing usage counted; per-run
budgets; and a completion gate. The file's format is the starter a consumer
gets, `templates/docs/specs/README.md`.

Seeded by T-142 from PRD-21's Requirements (factory item, D-05), keeping its
numbers R1 to R21; each requirement joins this file with the ticket that
delivers it. R1 to R4 name every outward action and join here with the first
tool to hold them, the broker (T-142); a push and a pull request opening
joined with T-144, the landing script's merge, pull requests and issues with
T-143. R21 holds for each
port-first tool as its ticket lands, the broker's first (T-123, T-142), then the trace's
(T-119, T-147), whose cost summary R12 to R14 hold, then the landing script's
(T-121, T-143). Outside this file
a requirement is cited as `reliability/R<n>`, and the docs gate fails one that
no suite under `tests/` names. The kit's own: bootstrap strips it, so no
consumer inherits a spec whose tests it does not have.

R1. Each outward action the kit's tools take (a push, a PR opened, a review or comment posted, a merge) SHALL carry an idempotency key made of the run id and the step. [UC1 1]
R2. WHEN an outward action is retried, the tool SHALL look the action up where it would have landed, by its key at the forge or by its commit at the remote, before acting, and SHALL reuse the found result without acting again. [UC1 2, 3]
R3. IF the key is not found, THEN the tool SHALL act once, as on a first attempt. [UC1 2a]
R4. IF the lookup cannot reach the forge, THEN the tool SHALL not act, and SHALL fail with the outcome `unknown-outcome`. [UC1 2b]
R12. The trace's cost summary SHALL count the spawns and sessions in its window that have no usage. [UC4 1]
R13. IF more than 5% of the window's spawns and sessions have no usage, THEN the cost summary SHALL print `unknown (<n> missing)` and no total. [UC4 2]
R14. WHILE 5% or fewer have no usage, the cost summary SHALL print the total and the count missing. [UC4 1a]
R21. WHEN this PRD changes an sh tool, that tool SHALL first be ported to the Rust program with its existing suites passing unchanged. [UC1 1]

## The broker's two steps

The broker posts under two steps, `review-post` and `comment-post`. The key
sits in the hidden marker that opens each body, beside the report's content
hash and the commit reviewed (ADR-0063):

`<!-- forge-broker: <hash> key=<run>:review-post commit=<sha> -->`

The run is `TRACE_RUN`, else the one open on the caller's stack. With neither,
the marker carries the hash alone and the lookup reads the hash alone, as
before the key.

- **What counts as found.** A body with this run's key at the same commit, or
  with this report's hash. The same run reviewing a later commit is a new
  review, so it posts. A verifier's marker keeps its own name, so neither
  review's lookup reads the other's (runtime/R210).
- **The forge is the source of truth.** A body found there is the result; a
  body the forge does not hold is posted, whatever the trace says. The trace
  is asked whether it already names the review found, so its URL is recorded
  once.
- **A rewritten report.** Each axis is recorded only for a body of this
  report. The key finding another report's review leaves out this one's raises
  and Axis-1 verdict; finding another's comment, its Axis-2 verdict. One `note`
  says so. A verifier's one verdict judges both, so either leaves it out.
- **What is read.** Under a run, only the first line of a body by an owner, a
  member or a collaborator of the repository: a posted key makes the run id
  public, and a worker's report is posted under the operator's name.
- **`unknown-outcome`.** A forge that does not answer before the posts, at the
  head, the diff or a listing, stops both, exit 69; one `note` with that
  outcome and `data.key` is what the caller counts as a retry.

## A skill's push and pull request opening

`/implement` pushes and opens a pull request, `/pr-iterate` pushes a fix. Each
acts for itself, so each asks one command before it retries: `agentic-sdlc
lookup push` or `agentic-sdlc lookup pr-open`, which names the key, reads and
never acts. The checkout it runs in gives the branch, the commit and the
remote, `origin`; the run is the one the broker's steps take.

- **What counts as found.** A push: the remote branch holds HEAD's commit, at
  its tip or below it, so a later commit of the same run is a new push. An
  opening: a pull request open from the branch in the forge's own repository,
  whose body's first line opens with `<!-- idempotency: key=<run>:pr-open -->`.
  A pull request from a fork is not looked for, and one whose author is no
  owner, member or collaborator is not read, under a run or not.
- **Who is asked.** The remote and the forge alone. Not the clone's tracking
  ref, nor the trace: a push or an opening that reported a failure was recorded
  in neither.
- **The answer.** Exit 0 and a `found:` line ending with the commit's place or
  the pull request's URL, 1 and `not-found:`, 69 and `unknown-outcome` when the
  remote or the forge does not answer, 2 a caller error. An `unknown-outcome`
  under a run records one `note`, its subject the branch, with `data.key`.
- **With no run** there is no key and no marker. The commit alone answers for a
  push and the branch alone for an opening, and the line says so.

## What the landing script does at the forge

Under a run, `scripts/land.kit.sh` gives each merge, pull request and issue it
makes a key, and asks the forge for it first (ADR-0068). The run is the one the
broker's steps take; with none, it asks and writes nothing of this.

| Step | The action | Where the key sits | How it is looked up |
| --- | --- | --- | --- |
| `merge` | the pull request's merge | the first line of the merge commit's body, the title under it | the pull request's own merge commit |
| `escape-revert-<N>` | the revert pull request of escape `<N>` | the body's first line | its branch, which any run's attempt uses |
| `escape-fix-<N>` | the fix ticket when the revert does not apply | the body's first line | its title, then the key |
| `escape-notice-<N>` | the notice to the operator | the body's first line | the latest 200 issues this login filed |
| `base-red-notice-<N>` | the notice of a red base after landing `<N>` | the body's first line | the same |

- **A merge found.** The landing goes on from there: the release tagged, the
  workflows waited for, one `merge.land`. No refusal and no lane hold is asked
  of it. A landing the trace already holds is not recorded or asked about
  again, and its failed runs are not re-run; its workflows are read again for
  the exit status.
- **The lane's merges say so.** A merge the lane made ends its body with `via:
  lane`. A retry that is not the lane's of a lane merge, or the reverse, is
  refused, naming the flag to change: a landing is never recorded as the
  lane's when the lane did not judge it.
- **Any other merged pull request**, merged by hand or by another run, is
  refused as it was.
- **`unknown-outcome`.** The pull request or its merge commit unread is exit
  69. An escape's lookup unread holds the lane with `escape`, exit 4; a red
  base's notice unread is not filed. Each says `unknown-outcome` on standard
  error and records one `note` with `data.key`.
- **Not a retry of the merge:** the one re-run of a release's failed run, and
  of a stuck job, stays the script's own.

## The cost summary's missing usage

`agentic-sdlc trace summary` counts a **spawn** per `agent.stop` subject and a
**session** per `session.usage` subject, each once however many events it has,
and calls one missing when none of its events carries a token count, or the
`data.last_msg` a hook carries forward when nothing is new since a message an
earlier event counted.

- **The threshold.** `TRACE_USAGE_MISSING_PCT` in the trace policy, read at
  `POLICY_BASE` when that is set; 5 when the policy names none. A value that
  is no whole percentage, or a policy that cannot be read, allows none missing.
- **The lines.** `cost: <total> (<n> missing)` or `cost: unknown (<n>
  missing)`, after the table. With none missing there is no such line, and the
  table reads as it did before the count.
- **The marks.** A group row holding an event of a missing spawn or session
  ends on `partial` after its cost. `export --csv` prints `missing` in such an
  event's `cost_usd` cell. Those events are the `agent.stop` and
  `session.usage` with no tokens, or, where none was written, the `spawn`,
  `spawn.end` and `session.start`. When a run has fewer stops than spawns the
  trace does not say which spawn is short, so each of that sort, in-session or
  dispatched, is marked: the `cost:` line's count is the number missing, never
  the count of marks.

A spawn or session that wrote neither event counts as missing too, unless its
run is still open (T-251):

- **A spawn** is a `spawn` event, save a `refused` one, a cascade's verdict on
  a rung, and a skill's record of a dispatch, which the agent dispatcher
  records too, its subject the run it opened for the worker. It names no
  sub-agent, so the count is per run: the in-session spawns beyond the
  sub-agents that stopped in the run, and a dispatched one with no
  `session.usage` in the worker's run. Tokens on a `spawn` or its `spawn.end`
  are its usage, and one with both those and a stop or a session is counted
  once: nothing pairs them, so of a run's stops and tokens the more numerous
  answers. A spawn that failed before it ran is counted, since nothing says it
  spent nothing.
- **A session** is a `session.start`. Any started in a worker's run that wrote
  no usage is taken for the worker, counted as its spawn and never as a session,
  a second one too; one that wrote a `session.usage` is counted by it.
- **Still open is not missing.** A run is open while it is in the open-run
  registry and not `stale` (ADR-0026). A session is open when its last word is
  a start and it is the caller's own, the last one started in some checkout, or
  one holding an open run. An open one is no unit of the window yet.
- **Crashed, or closed as stale, is missing.** A run whose process or checkout
  is gone reads `stale`; one closed by any form of `end` has left the registry.
  Neither is expected to record more.
- **Where it errs.** A session killed with a run on its stack reads open until
  that run is ended, and so does a killed session that no later one followed in
  its checkout. A session still working with no open run is counted once a
  later one starts in its checkout. A stop filed under another run leaves its
  spawn counted as missing, and a stop with no `spawn` event can stand in for
  one that is. A detached run reads `stale` once the process that began it
  exits, so a cascade's rung handed back to the session is counted while it
  still runs. A spawn and a stop that carry no run are matched with each other
  across the window, and such a spawn is never open. A `session.start` with no
  subject names no session, and is not counted.
