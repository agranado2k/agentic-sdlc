# Reliability

The kit's living spec for the **reliability** area: an outward action checked
before it is retried, by its **idempotency key**; one retry layer with a
budget per run; a skill hash on every spawn; missing usage counted; per-run
budgets; and a completion gate. The file's format is the starter a consumer
gets, `templates/docs/specs/README.md`.

Seeded by T-142 from PRD-21's Requirements (factory item, D-05), keeping its
numbers R1 to R21; each requirement joins this file with the ticket that
delivers it. R1 to R4 name every outward action and join here with the first
tool to hold them, the broker (T-142); the landing script follows with T-143,
a push and a pull request opening with T-144. R21 holds for each port-first
tool as its ticket lands, the broker's first (T-123, T-142), then the trace's
(T-119, T-147), whose cost summary R12 to R14 hold. Outside this file
a requirement is cited as `reliability/R<n>`, and the docs gate fails one that
no suite under `tests/` names. The kit's own: bootstrap strips it, so no
consumer inherits a spec whose tests it does not have.

R1. Each outward action the kit's tools take (a push, a PR opened, a review or comment posted, a merge) SHALL carry an idempotency key made of the run id and the step. [UC1 1]
R2. WHEN an outward action is retried, the tool SHALL look the key up in the trace and at the forge before acting, and SHALL reuse the found result without acting again. [UC1 2, 3]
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
