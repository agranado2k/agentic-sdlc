#!/bin/sh
# land.kit.sh — land ONE green PR by hand, and record it the way the train does.
# Kit-authoring only, never shipped (bootstrap.sh's KIT_ONLY list deletes it,
# with tests/land.test.sh).
#
#   sh scripts/land.kit.sh <PR#> [--ticket <N|T-NN>] [--unasked '<reason>'] [--no-iteration '<reason>'] [--no-review '<reason>'] [--train]
#   sh scripts/land.kit.sh <PR#> --lane [--ticket <N|T-NN>]
#   sh scripts/land.kit.sh --escapes
#
# WHY THIS EXISTS. /merge-train records every landing it makes — a merge.land
# with the merge sha, then the operator's verdict as a feedback event — and
# /retro reads the pair. A PR merged by hand outside a train recorded neither:
# three retros running found a quarter to a third of the landings missing from
# the trace (retro G2, #386). This is the train's step 4 for one PR, so the
# merge keeps a human's name — the operator runs it, no agent does (shared
# invariant §7) — and the trace keeps the record.
#
# WHAT IT DOES, in order:
#   1. Reads the PR and REFUSES, exit 2 with nothing merged and nothing
#      emitted, unless it is open, not a draft, mergeable, CLEAN against its
#      base, carries no human "changes requested", and every check is green.
#      A PR behind its base is refused too: the train's update-branch step
#      is the train's to take. A merge state or mergeability of UNKNOWN —
#      the forge still recomputing it — is read again for a bounded time
#      first, and refused naming the wait when it never settles (T-197). A
#      check cancelled before a runner took its job (no step recorded) is
#      neutral: with every other non-passing check skipped and one passed,
#      the PR is green — an UNSTABLE merge state on that excuse alone is
#      clean — and stderr names the job (ADR-0057).
#   1b. REFUSES the same way a PR with no /pr-iterate iteration at its head
#      commit: no pr.iterate event on pr:#<N> in the trace stamped at or
#      after the head commit's committed date (#630, ADR-0019). The operator
#      overrides it with --no-iteration '<reason>', and merge.land records
#      data.iterated=no with the reason as data.no_iteration; with one at
#      head, data.iterated=yes. The same for the review (#673): no Axis-1
#      review.verdict on pr:#<N>, any outcome but blocked (#816, ADR-0032),
#      at or after the head commit's date refuses it, unless --no-review
#      '<reason>' names why — data.reviewed=no with data.no_review, or
#      data.reviewed=yes. One refusal names every check that failed. A
#      prose-only PR nobody iterated or reviewed — a diary stamp — lands on
#      both overrides, each with its reason. The verifier is read beside
#      them and never checked: merge.land carries data.verified, the
#      outcome of the latest verify.verdict on pr:#<N> at or after the head
#      commit's date, or none; no outcome of it refuses, waits or merges
#      (runtime/R214, R215, ADR-0044). Unconfigured, the trace holds
#      nothing to read and records nothing: both checks are skipped, and
#      stderr says so.
#   1c. REFUSES the same way a PR that moves a file VERSION's files: list
#      names — at its merge base or its head — with no new version on the
#      shared-layer line (#728, ADR-0025): a shared-layer change is a release
#      (hard rule 3). The diff is the PR's own, read with git from its merge
#      base; one that cannot be read refuses too. No override. The one
#      allowance (ADR-0053): every moved listed path named on a `Moves:` line
#      of a fragment, `.unreleased/<name>.md`, the PR's own diff adds or
#      changes, read at the head — an unreadable fragment, or one naming an
#      unlisted path, refuses. A bump whose head still holds any fragment
#      refuses too, naming each.
#   1d. Writes pr.open on pr:#<N> (data.via=land, related to the ticket and
#      the head branch) when the trace holds none for it: a PR opened outside
#      /implement still joins its ticket for /retro (#638).
#   1e. Marks merge.land data.ticket_start=no when the trace holds no
#      ticket.start on the landed ticket (#775): /retro then tells a ticket
#      nobody started from one the trace lost. Never a refusal.
#   2. Merges with the merge-commit method (`gh pr merge <N> --merge`) — the
#      one /merge-train's hard rule 3 reads from the local workflow article
#      (in this repo, the root AGENTS.md). A merge the forge rejects
#      records merge.land `stopped` and exits 1; no verdict is asked.
#   2b. When the merge moves VERSION's shared-layer line it is a release:
#      tags the merge commit v<version> (`git tag -a`, the operator's own
#      signing config) and pushes the tag BEFORE waiting — a release is not
#      landed until that tag exists (hard rule 3), and the kit's CI holds
#      main red until it does (ADR-0015, #509). A tag origin already holds
#      on the merge commit is kept; one naming any other commit is never
#      moved, and the release is reported not landed.
#   3. Waits for the base branch's workflows on the merge commit, each one
#      watched to its end. For a tagged release, each run that failed —
#      started on the merge push, before the tag could exist — is re-run
#      once (`gh run rerun <id> --failed`) and only its second result is
#      judged. A re-run refused because the run is already running is no
#      verdict: that run is watched to its end and judged (#661); any other
#      refusal is a failure. An untagged merge's red is never re-run.
#      A job whose record stays "in progress" after it ended is re-run once,
#      by its job id, and named on stderr; the same job stuck again is a stop,
#      judged as a red check is (#850). A run the watch calls red whose only
#      red jobs were cancelled before a runner took them, with one job
#      passed, is green, each such job named on stderr (ADR-0057); a job that
#      ran and failed, or ran and was cancelled, is red. Records it cannot
#      read leave for the forge's watch, bounded by the wait: a watch that
#      outlives it stops the wait, data.workflows=unknown, exit 1.
#   4. Emits merge.land (`landed`, the sha, the method, the wait, the
#      workflows' result) on pr:#<N>, related to the ticket — and whether
#      /implement opened the PR (data.implement=yes|no, with
#      data.implement_tier when yes — a key of its own, never the event's
#      top-level tier), read from the one line /implement writes in the PR
#      body (#480). When the landing excused any job no runner took, on the
#      PR's checks or the base's runs, data.unrun carries their count
#      (ADR-0057).
#   5. Asks the verdict question when stdin is a terminal and emits feedback
#      `hit|adjusted|missed`; with no terminal, or --unasked, it emits
#      `unasked` with the reason — never a verdict nobody gave.
#   6. Fast-forwards the root checkout — the main worktree of this repo, or
#      LAND_ROOT_CHECKOUT — to origin's base when it is on that branch, with
#      nothing staged, no unstaged edit the fast-forward would overwrite, and
#      not diverged, and says so on stderr; such an edit (its paths and how
#      far behind the root is named), a staged change, an off-base, detached
#      or diverged root is left untouched and named (#636, #1026). No event,
#      no exit status: the landing is what the record is about.
#   7. Has the agentic-sdlc program, when it is on PATH, check the release
#      feed whatever the day and offer `agentic-sdlc update` on a newer
#      release, on stderr — never on the lane, never changing anything or the
#      exit status (distribution/R24, T-109).
#   ONCE PER RUN (PRD-21, T-143, ADR-0068). Under a run — TRACE_RUN, else the
#   one open here — the merge, and each pull request and issue this opens,
#   carries its idempotency key, `<run>:<step>`: the merge's on the first line
#   of the merge commit's body, the title under it. Run again in the same run,
#   a PR the forge says this run merged is finished from step 2b and recorded
#   once, with no refusal and no lane hold; an issue already filed is used. A
#   forge that does not answer is `unknown-outcome`: nothing merged, one note,
#   exit 69 — in an escape the lane's hold, exit 4. With no run, none of this.
#   With --train, /merge-train is the caller (#662): it ran its own ordering
#   and update-branch steps and lands each PR here, so a train meets the same
#   gate and writes merge.land through the same emitter. merge.land is marked
#   data.via=train, and step 5 is skipped: the train asks the verdict after
#   the merge and records who answered (data.by), which this run cannot.
#   --train with --unasked is a usage error — the train records the verdict.
#   With --lane, /pr-iterate is the caller and no operator is at it: the
#   LOW-RISK LANE (ADR-0047, PRD-10). Every refusal above is made first, with
#   the same exit and effect (runtime/R80); --lane with --no-iteration,
#   --no-review, --unasked or --train is a usage error, exit 2, nothing merged
#   or recorded (runtime/R81). Then the lane's own checks, between steps 1c and
#   1d, the first that applies HOLDING the PR: `closed` when the lane policy
#   (scripts/lane.kit.config.sh, read at origin's base through the policy
#   reader, scripts/policy.sh) names no operator or cannot be read
#   (runtime/R83); then the risk rule (scripts/risk.sh) at the PR's head with
#   the PR and its ticket, of whose lines only `effective:` and `switch:` are
#   read: `switch` when it prints `switch: tripped`, `risk` on any effective
#   risk but `low` — a missing line too (runtime/R88). Between `closed` and
#   `switch`, in runtime/R82's order: `drift` when this checkout's landing
#   script or risk rule differs from the base's (runtime/R84), or the program
#   on PATH was not built from the base's sources (T-121); `escape` once
#   the lane has run the outcome recorder and handled each lane landing's
#   escape with no lane.escape yet — for a failed QA nothing undid, a revert
#   of its merge commit in a throwaway worktree under the git directory and
#   one revert PR, or one fix ticket stamped `Risk: high unclear` when the
#   revert does not apply; for a PR a revert or a fix already answered,
#   neither; then one notice issue assigned to the lane's operator, one
#   lane.escape (revert, fix or notified) and one `lane: escape pr:#<N> …`
#   line — when handling one failed, which records nothing and names the
#   cause on stderr, or when a lane.escape names this PR in related or its
#   ticket (runtime/R92-R99, ADR-0049); `gate-escape` when a gate.escape
#   names the PR's head branch, or the trace's gate events cannot all be read
#   (gates/R9, ADR-0067); `path` when the
#   PR's diff touches a file VERSION's files: list names at either end, a
#   judging file the policy reader names, or a path the lane policy's
#   LANE_HOLD_PATTERNS select (runtime/R85); `base-red` when the latest run of
#   any workflow on the base's head commit is not a success (runtime/R86);
#   `check-table` when scripts/check-table.sh, given the PR's body and the
#   ticket's, exits anything but 0, or there is no ticket body (runtime/R87);
#   `verifier <reason>` when the latest verify.verdict at the head is not a
#   pass — `disputed`, `blocked`, `unavailable` or `none` (runtime/R104). A
#   hold prints `lane: held <token>`, merges nothing, exits 4 and records one
#   merge.land `skipped` with data.via=lane, data.hold, data.head and the
#   verifier's data.reason — none when the trace holds that PR, head and token
#   already (runtime/R91). Past every check the
#   merge pins the head the rule judged (`--match-head-commit`), so a head that
#   moved is the forge's refusal, exit 1 as today (runtime/R89); merge.land
#   carries data.via=lane and data.decisions, the decision-log ids in the PR
#   body, the feedback is `unasked` with data.by=lane, and the last line is
#   `lane: landed` (runtime/R90). What the lane prints and records is closed
#   tokens, numbers, shas and digits only: no title, branch or reason text, and
#   the forge's own chatter goes nowhere (runtime/R102).
#   With --escapes and no PR, the SWEEP (runtime/R101): what a lane run does
#   before it judges a PR — `closed`, `drift`, the outcome recorder and every
#   unhandled escape — with no PR, on the forge's default branch; it merges
#   nothing, records no landing or hold, and exits 0 (4 with `lane: held
#   <token>` when a check or an escape stopped it). It takes no other flag.
#   A failed post-merge workflow still records both events — the PR did land —
#   and then exits 1: escalate, as the train's hard rule 6 says. (After a lane
#   landing it also files one notice issue, assigned to the lane's operator,
#   naming the landed PR, its merge commit and each failed run; merge.land
#   carries its number as data.notice and stdout ends `lane: base-red notice
#   issue:#<N>` — runtime/R100; the next lane run holds with `base-red`. A
#   failure is a job that ran and failed, or was cancelled after it started;
#   a job cancelled before a runner took it is no failure, so it neither
#   exits 1 nor files the notice — ADR-0057.)
#   So does a merge commit the forge never names (data.workflows=unknown, no sha), and
#   one no run appeared for within the wait while the base branch's workflows
#   declare a push trigger, or could not be read (data.workflows=unknown,
#   #688: exit 1, never 2, so a train stops; `none` is only a base whose
#   workflows declare no push trigger), and
#   so does a release whose tag is not on origin: merged, not landed. A
#   release's merge.land carries data.release, data.tagged and data.reruns.
#
# THE TICKET is the PR's first closing reference, or --ticket — an issue
# number, or a canonical factory ticket id (T-07) — or, with neither, the
# factory ticket id its /implement landing line names (PRD-15, runtime/R243).
# An issue's events take ticket:#<N>, a factory ticket's ticket:T-<digits>.
# With no ticket at all, the feedback sits on the PR itself. A factory
# ticket's own close is the factory's: this script runs no `factory`
# subcommand and writes nothing under .factory/ (runtime/R245).
#
# THE TRACE's emits are never load-bearing (ADR-0008 clause 4): unconfigured,
# the merge and stdout are exactly what a traced run does. Its one read is
# step 1b's, and that read IS load-bearing when the trace is configured: no
# pr.iterate or no review.verdict at the head refuses the landing
# (ADR-0019). Kit-only, so the kit's own policy is the default seam —
# scripts/trace.sh read through scripts/trace.kit.config.sh, what
# scripts/trace.kit.sh runs; a caller's TRACE_CONFIG still wins (the broker's
# arrangement).
#
# THE KNOBS, each read from the environment, each with its default:
# LAND_POLL_TRIES (12) and LAND_POLL_SECONDS (10) — how many times, and how
# far apart, a read that waits on the forge is made again; LAND_RATE_WAIT_MAX
# (60) — the longest wait a rate-limited read takes; LAND_JOB_READ_TRIES (3)
# — how many reads in all a job read makes before it gives up, a positive
# whole number, anything else refused, exit 2, before any forge call (T-223);
# LAND_ROOT_CHECKOUT — the checkout step 6 fast-forwards.
#
# exit: 0 landed (or swept) · 1 merge rejected, a post-merge workflow failed, no merge commit named, or a release left untagged · 2 usage, the PR refused, or no base to sweep · 4 the lane held it (or stopped the sweep) · 69 no forge CLI, or unknown-outcome: the forge did not say whether this run already merged it
#
# tests/land.test.sh drives this file against a stub `gh` on PATH, and a stub
# `git` that answers the release questions and passes everything else through.
#
# THE FORWARD (PRD-18, T-121; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `land-kit` (src/land.rs and src/land/), which this
# file runs with the same arguments and streams. It is still the kit's one
# landing: its one forge merge is `gh pr merge`, its one landing event `emit
# kind=merge.land`. With no program on PATH it prints one line naming the
# install command and exits 127. The program runs the kit's other tools from
# beside this file: scripts/trace.sh, vocab.sh, and for the lane alone the
# steps below.
#
# --- 1L. what the lane runs beside this file ------------------------------------
# `sh scripts/policy.sh read scripts/lane.kit.config.sh --base <origin's base>`
# for the lane policy, whose copy the program's policy parser reads and never
# runs: a line that is no comment, blank or assignment is a policy that cannot
# be read, so the lane is closed. `sh scripts/policy.sh touched` and `sh
# scripts/check-table.sh` for `path` and `check-table`, `sh
# scripts/lens-slice.sh --areas` for an escape, and `sh scripts/risk.sh` for
# `switch` and `risk` — the program again, off the same PATH, which `drift`
# holds to the base's sources first, wherever this kit or
# its base holds Cargo.toml.
#
# --- 3L. a red base branch after a lane landing: one notice (runtime/R100) -----
# The lane merged and a base-branch workflow failed — a job that ran and
# failed, or was cancelled after it started; a job cancelled before a runner
# took it is no failure and files no notice (ADR-0057).
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x land.kit: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc land-kit "$@"
