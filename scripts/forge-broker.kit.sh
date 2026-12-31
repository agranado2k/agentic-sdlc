#!/bin/sh
# forge-broker.kit.sh — land a dispatched reviewer's report on the pull request.
# Kit-authoring only, never shipped (bootstrap.sh's KIT_ONLY list deletes it,
# with scripts/forge-broker.kit.config.sh and tests/forge-broker.test.sh).
#
#   sh scripts/forge-broker.kit.sh <PR> <report|-> [--dry-run] [--commit <sha>]
#                                  [--model <id>] [--harness <name>]
#                                  [--verifier --rung <rung> --provider <token> --staged <dir>]
#   sh scripts/forge-broker.kit.sh <PR> <report|-> --validate [--commit <sha>] [--verifier …]
#
# --validate runs steps 2 and 2b below and stops: the report is held to the
# contract (and a verifier's to what was staged for it) exactly as a posting
# run holds it, with no policy read, no forge CLI needed or called, and no
# trace event — exit 0 valid, 65 not. The review replay (scripts/replay.kit.sh
# run, replay/R9, R11) checks each trial's reports with it, posting nothing.
#
# WHY THIS EXISTS. When /implement reaches its review step with no review
# workflow wired, this repo dispatches the reviewer tier to another vendor's
# agent harness (scripts/agent-dispatch.sh). That worker runs in the harness's
# default sandbox — a read-only tree and NO NETWORK — which is the right
# place for an agent whose input is a diff the root manual classifies as
# untrusted content: with network it would hold private data, untrusted
# content and an external action at once, the lethal trifecta, with the
# operator's own forge token in reach. So the worker never posts. It prints
# its findings on stdout in the machine contract .agents/prompts/review-worker.md
# defines, the coordinating session captures that to a file, and THIS script —
# on the host, where the credentials and the network already are — validates
# the report and performs the only two forge operations the policy allows.
# ADR-0009 is the record; PRD #261 the design.
#
# THE BROKER, NOT A GATE AND NOT A GUARD. A gate checks the tree, a guard
# checks a diff; the broker ACTS on a forge on a worker's behalf, under a
# policy, and refuses everything the policy does not name. Nothing in the
# report can choose the operation, the target PR or the review event: the PR
# is the operator's first argument, the operations are the policy file's
# list, and the event is the policy file's constant — COMMENT, always
# explicit, because a blank event leaves the forge's review PENDING and
# visible to nobody, and APPROVE would let a worker's word satisfy branch
# protection.
#
# WHAT IT DOES, IN ORDER — validation before action, and nothing posted
# unless everything validated:
#   1. Refuse to run without the forge CLI (`gh`) on PATH — exit 69.
#   2. Parse the report against the contract: a `REVIEWED: <full sha>` first
#      line, a `VERDICT:` line, both axis headings, the four severity headings
#      in order with an empty one STATING its absence, findings in the
#      `**ID** \`path:line\` — text` / `↳ fix:` shape with an ID whose letter
#      matches its section — a `path:first-last` range read as its first
#      line (T-212) — and a confirm-list whose items open with their
#      tag. A VERDICT opening with BLOCKED is the no-lens verdict (#817),
#      `BLOCKED — no lens ran; this is not a review` exactly, over a report
#      carrying no finding; any other VERDICT opens with `not blocking`,
#      `no blocking`, `no findings` or `blocking`, so its trace carries an
#      outcome (#832). A report that fails ANY of this posts nothing
#      — exit 65 — and a `REVIEWED` that contradicts `--commit` is the same
#      failure, as is a
#      drifted report (step 3) that carries no `--commit` at all. What the
#      worker did not say, the broker does not write: absence is published
#      only where the report stated it.
#   3. Ask the forge for the PR head and, when the reviewed commit is not it,
#      the PR's commit list. Reviewed == head posts as ever. Reviewed in the
#      list but behind the head (commits were added) posts ANCHORED to the
#      reviewed commit — `commit_id` is it, the review body's first line
#      names it and the current head, stdout carries a `drift:` line — and
#      exits 0, but ONLY when --commit vouches for it: a drifted report
#      without --commit posts nothing and is exit 65. Reviewed not in the
#      list (the branch was rewritten) posts nothing and is exit 75: re-run
#      the review, whether --commit was given or not.
#   4. Ask the forge for the diff that was reviewed — the PR diff, or on
#      drift the base...reviewed diff — and check every finding's `path:line`
#      against its right-hand side. A finding whose location is not in the
#      diff is DROPPED from the inline comments and named on stderr — the
#      forge refuses a review that cites a line outside the diff, and one
#      fabricated location must not sink the rest. Its severity section then
#      says how many it withheld — never "none found.".
#   5. Look for the marker an earlier attempt left on the PR: an HTML comment
#      carrying the report's content hash and, under a run (TRACE_RUN, else the
#      caller's open one), the step's IDEMPOTENCY KEY, `key=<run>:review-post`
#      or `key=<run>:comment-post`, beside the commit reviewed. A review or
#      comment carrying this report's hash, or this run's key at this commit,
#      is not posted again; its URL is printed instead. A retried session
#      lands the review once, even when its report was rewritten in between —
#      and a lookup the forge REFUSES is exit 69, never a silent "not there":
#      under a run any unanswered read before the posts says
#      `unknown-outcome` and records one `note` of that outcome, naming the
#      key (docs/specs/reliability.md, R1 to R4). The broker never retries a
#      post itself; only its caller does.
#   6. Perform the two operations: one review with `event` COMMENT and the
#      CRITICAL, HIGH and MEDIUM findings as inline comments — a LOW is
#      counted in the review body and never posted, /review-pr §5's band
#      rule (ADR-0009, amended for #646), so step 4 never checks one — and
#      one top-level comment with the behavior confirm-list. Print the two URLs on stdout, one per line, then one
#      `dropped …` line when anything was withheld, then one `drift: …` line
#      when the review was anchored behind the head.
#   7. Record what landed in the trace, subject `pr:#<N>`: one
#      `finding.raise` per finding posted inline or LOW counted (withheld
#      ones are not raised), each saying which — `data.posted=yes`, or `no`
#      for a LOW, the key /retro's dismissal denominator counts, and `data.agent` a /review-pr roster token — then
#      one `review.verdict` per axis — Axis 1 with the verdict
#      as outcome (the no-lens verdict as /review-pr's NO-LENS.md records
#      it: blocked, data.lenses=0, data.roster=6, reason `no lens ran`),
#      Axis 2 as /review-pr §5b counts it — each marked
#      `data.via=broker`, with the model and agent harness when the caller
#      passed them. The report is untrusted: what reaches an event is lifted
#      by shape or mapped onto a closed list — a raise's agent is the
#      finding's `↳ lens:` token when it is on the roster, `unattributed`
#      when it is not, the title match when there is none (#412) — never a
#      line of it pasted into a reason. Never load-bearing (ADR-0008 clause
#      4). A retry that found both bodies already landed records one `note`
#      instead: the first run traced them, and a second set would
#      double-count — unless, under a run, the trace holds no line naming the
#      review found, so the first attempt died before it traced. A retry that
#      found a body of ANOTHER report by its run's key records one `note` and
#      only what is true of the PR: this report's raises and Axis-1 verdict
#      when the review there is its own, its Axis-2 verdict when the comment is.
#
# A VERIFIER'S REPORT (--verifier; ADR-0044, PRD-13 runtime/R209-R211, R227).
# The verifier is an advisory reviewer from another provider (or, on the
# walk's second rung, another family) whose report is in the same worker
# contract and is validated by the same pass. Three things differ, and only
# three. Its bodies carry the marker `forge-broker-verifier`, never this
# script's own, so step 5 reads the two apart: a kit review already posted
# never stops a verifier's post, nor the reverse. Its raises carry a `V-` id
# and `data.agent=verifier`. And it records ONE `verify.verdict` in place of
# the two `review.verdict` lines — no reader of the kit's review counts it —
# with `data.reviewed`, `data.provider`, `data.disputed` and `data.rung`:
# `blocked` when the report holds a CRITICAL or HIGH finding (or is the
# no-lens verdict, which is no review), `pass` otherwise. The rung is the one
# the resolver named for that run, passed by the dispatcher; with no rung, a
# word other than `cross-provider` or `same-provider`, or no provider token,
# the run is exit 65 before anything is read from the forge.
#
# WHAT A VERIFIER JUDGES BESIDES THE DIFF (#943; runtime/R212, R220, R222).
# --staged names the directory the dispatcher staged the run in: its `pins`
# file, one line per `pass` row of the PR's check table, and its `findings`
# file, one line per finding the kit's own review raised at the head. The
# report answers each pin with one `pin: <id> — upheld|disputed` line (the CI
# review prompt's own shape) and each finding with one `finding: <id> —
# <word> — <path>:<line> — <span>` line, the word one the vocabulary's
# `finding-verdict` field holds and the span text found on that line of that
# file at the reviewed commit, read with git from the checkout this runs in.
# A missing or doubled line, an id that was not staged, another word, or a
# span not found there is exit 65, nothing posted and nothing recorded. A
# disputed pin counts in `data.disputed` and blocks the verdict; a finding
# verdict is shown in the comment and recorded as one `finding.verify`, and
# never moves the verdict.
#
# --dry-run performs the READS (head, commits, base, diff) and prints both payloads exactly
# as they would be sent, and makes no mutating call and no trace emit.
#
# STREAMS AND EXIT STATUSES. stdout is the answer: URLs, one per line, then
# the dropped and drift lines; under --dry-run, the two JSON payloads. Every reason is
# on stderr, prefixed `forge-broker:`. Exit 0 posted, or already posted; 2 a
# usage error; 65 (EX_DATAERR) a report that fails the contract, a REVIEWED
# that contradicts --commit, or a drifted report without --commit; 69
# (EX_UNAVAILABLE) no forge CLI, or a forge call that failed; 75 (EX_TEMPFAIL)
# the reviewed commit is no longer in the PR, re-run the review; 78 (EX_CONFIG) a
# policy file that is missing, or does not allow an operation this script
# performs.
#
# THE NO-LENS VERDICT, spelled here as the program spells it and as
# /review-pr's NO-LENS.md does (tests/review-pr-output.test.sh reads this line;
# the program's unit tests hold it to its own):
#   NO_LENS_VERDICT='BLOCKED — no lens ran; this is not a review'
#
# THE FORWARD (PRD-18, T-123; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `forge-broker-kit`, which this file runs with the same
# arguments and streams; it runs `git` and `gh`, and scripts/trace.sh and
# scripts/vocab.sh from beside this file. The policy is read by the program's
# policy parser, never run: a line that is no comment, blank or assignment is
# exit 78, nothing asked of the forge. With no program on PATH this file prints
# one line naming the install command and exits 127.
#
# tests/forge-broker.test.sh drives this file against a stub `gh` that records
# argv and stdin and answers with canned output.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x forge-broker.kit: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc forge-broker-kit "$@"
