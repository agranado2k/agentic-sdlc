# ADR-0057: The landing reads a job no runner took as neutral

- **Status**: Accepted
- **Date**: 2026-12-15
- **Deciders**: the operator (factory ticket T-202, approved 2026-12-15); written by the implementer session for T-202; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none. Builds on the landing script's gate (step 1) and its wait on the base's workflows (step 3, #850)
- **Superseded by**: —

## Context and problem statement

The kit CI's shell-parse job, "Every shell file parses under bash 3.2 and
dash", runs on `macos-latest` because only macOS has both bash 3.2 and
dash. On 2026-12-14 it was cancelled five times while waiting for a runner.
Each time the forge recorded it the same way: conclusion `cancelled`, no
runner name, no step run, about fifteen minutes after it was queued. That
cancellation is the forge's queue limit, not the job's `timeout-minutes`.
The run's conclusion was `failure`, so the landing script judged main red
after each merge and exited 1. That stopped the merge train, even though no
shell file had failed to parse. The same cancellation on a PR's own run
makes the PR's checks non-green, and the landing refuses it.

A job that started and was then cancelled leaves a different record: a
runner and at least the "Set up job" step. Run 48891504500 shows this. Its
first attempt has one job cancelled after five steps.

The shell-parse job is not a required check in `.github/rulesets.kit.json`.
The landing script is the only thing that blocks on it: `/merge-train` boards
a PR on its required checks and lands each one through the script.

## Decision drivers

1. A shell file that fails to parse under bash 3.2 or dash still turns the
   job red, and the landing with it.
2. A job no runner took says nothing about the code, so it alone must not
   stop a landing or the train.
3. The rule must hold whatever causes the shortage, and a suite must be able
   to drive it red and green with no live forge.
4. No required check, ruleset or runner image changes.

## Considered options

1. **The landing script reads a job cancelled with no step run as neutral**
   *(chosen)*. This applies to the PR's checks and to the base's workflows
   after the merge. A job that ran and failed, or ran and was then
   cancelled, is still red.
2. **A longer queue allowance for the job**: rejected. Actions has no
   setting for how long a job may wait in the queue. `timeout-minutes`
   counts from when a runner takes the job, and the fifteen-minute
   cancellation is applied before that. Nothing in the workflow can extend
   it, so this option fails driver 2.
3. **Run the job only on main and on PRs that change a shell file**:
   rejected. Most of the kit's PRs change a shell file under `scripts/` or
   `tests/`, and every push to main still runs the job. The shortage would
   still turn main red and stop the train, which fails driver 2. A job-level
   path filter also needs a third-party action or a second workflow, which
   goes against driver 4.

## Decision outcome

Chosen: **option 1.**

1. **A job is *unrun* when the forge records it with conclusion
   `cancelled` and no steps.** No runner took it, so it checked nothing. A
   job with any step recorded, or with any other conclusion, is not unrun.
2. **After the merge, the wait on the base's workflows reads a run as
   green** when the forge's watch calls it red but its job records show all
   of the following: every job that did not succeed was skipped, neutral or
   unrun; at least one job is unrun; and at least one job succeeded. Stderr
   names each unrun job and says that it was cancelled before a runner took
   it. `merge.land` records `data.workflows=success`. If any other job is
   red, the run is red as before. A run in which no job succeeded is never
   green.
3. **The gate on the PR (step 1) applies the same reading to its checks.**
   It applies when `gh pr checks` exits 1, or when the forge's merge state
   is `UNSTABLE`. The PR passes only when every check that did not pass is
   skipped or is a cancelled check whose job (found through its link) is
   unrun, and at least one check passed. Stderr names each unrun job. In any
   other case the refusal is the same as before, exit 2.
4. **Explicit non-goal**: the low-risk lane's `base-red` hold. It reads each
   workflow's last conclusion on the base's head, and this record does not
   change that hold. The lane is closed in this repo (ADR-0047). A later
   ticket can apply clause 1 to the hold if the lane opens.
5. **Explicit non-goal**: re-running the job. The landing does not re-run an
   unrun job. The next push to main or to the PR runs it again.
6. **`merge.land` marks an excused landing.** When the landing excused any
   unrun job, on the PR's checks or on the base's runs, `merge.land` carries
   `data.unrun=<count>`, the number of jobs it excused. A landing that
   excused none carries no such key.
7. **A job's name is data, never a verdict.** The workflow's author writes
   each job's name. The verdict on each job is read as one fixed word
   (`pass`, `unrun` or `red`), and the name is read separately with each
   control character and each backslash turned into a space. No name can
   forge a passing job, and none can write control bytes to the operator's
   terminal, raw or through an `echo` that expands backslash escapes.

## Consequences

- **Good**: a runner shortage no longer stops landings or the train. A shell
  file that fails to parse still stops both, because that job ran.
- **Bad / trade-off**: a commit can land on main while its shell-parse job
  has not run. That commit is not checked for bash 3.2 and dash until the
  next run. Stderr names the job, and `merge.land` records the count as
  `data.unrun` (clause 6), so `/retro` and the trace readers can find these
  landings.
- **Neutral**: every gh call the new reading makes happens only after the
  forge has already called a run red or the PR non-green. A green landing
  makes no new call.
- **Honest limitation**: the rule depends on the forge leaving a job's step
  list empty when no runner took the job. The 2026-12-14 records show this.
  If the forge ever recorded a "Set up job" step for a queued job, the rule
  would read the job as having run, and the result would be today's red,
  never a false green.

## More information

- Implemented in: factory ticket T-202; held by `tests/land.test.sh`
  section 28.
- Related: #850 (a job stuck in progress, re-run once), #1077 (the release
  workflow's macOS builds merged into one job), ADR-0047 (the lane).
