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
#   5. Look for the marker an earlier run of this same report left on the PR
#      (an HTML comment carrying the report's content hash). A review or
#      comment already carrying it is not posted again; its URL is printed
#      instead. A retried session lands the review once — and a lookup the
#      forge REFUSES is exit 69, never a silent "not there".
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
#      double-count.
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
# POSIX sh, `git` and `gh` only — no jq, no node: the JSON payload is built
# here, with one escaper walked character by character (the finding text is
# untrusted and carries quotes, backslashes and whatever else the worker
# wrote), and `gh api --input -` carries it as a body. `gh`'s own `--jq` is
# used to read single fields back; it is part of `gh`, not a dependency.
#
# tests/forge-broker.test.sh drives this file against a stub `gh` that records
# argv and stdin and answers with canned output.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)

EX_USAGE=2
EX_DATAERR=65
EX_UNAVAILABLE=69
EX_TEMPFAIL=75
EX_CONFIG=78

usage() {
	cat >&2 <<'EOF'
usage: sh scripts/forge-broker.kit.sh <PR> <report|-> [--dry-run] [--commit <sha>] [--model <id>] [--harness <name>]
                                     [--verifier --rung cross-provider|same-provider --provider <token> --staged <dir>]
       sh scripts/forge-broker.kit.sh <PR> <report|-> --validate [--commit <sha>] [--verifier …]
  <PR>       the pull request number the review lands on — the operator's, never the report's
  <report>   the dispatched reviewer's stdout, captured to a file; - reads standard input
  --dry-run  read the PR, print both payloads as they would be sent, post nothing
  --validate check the report against the contract only: no policy, no forge call, no trace event
  --commit   the sha the session recorded before dispatching; must equal the report's REVIEWED line.
             Optional when REVIEWED is the PR head; REQUIRED when it is behind the head
  --model, --harness   recorded on the trace event, nothing else
  --verifier the report is a verifier's: its own markers, V- ids, one verify.verdict;
             --rung and --provider are the resolver's answer for the run, required with it;
             --staged the directory the dispatcher staged the run's pins and findings in
exit: 0 posted (or already posted) · 2 usage · 65 report fails the contract, or drifted without --commit · 69 no forge CLI · 75 reviewed commit no longer in the PR · 78 policy
EOF
	exit "$EX_USAGE"
}

note() { echo "forge-broker: $1" >&2; }
die() {
	_d_status=$1
	shift
	note "$*"
	exit "$_d_status"
}

# --- arguments ---------------------------------------------------------------
PR=
REPORT=
DRY=0
VALIDATE=
COMMIT=
MODEL=
HARNESS=
VERIFIER=
RUNG=
PROVIDER=
STAGED=
RUNG_SET= PROVIDER_SET= STAGED_SET=
while [ $# -gt 0 ]; do
	case $1 in
	--dry-run) DRY=1 ;;
	--validate) VALIDATE=1 ;;
	--commit)
		[ $# -ge 2 ] || usage
		COMMIT=$2
		shift
		;;
	--model)
		[ $# -ge 2 ] || usage
		MODEL=$2
		shift
		;;
	--harness)
		[ $# -ge 2 ] || usage
		HARNESS=$2
		shift
		;;
	--verifier) VERIFIER=1 ;;
	--rung)
		[ $# -ge 2 ] || usage
		RUNG=$2 RUNG_SET=1
		shift
		;;
	--provider)
		[ $# -ge 2 ] || usage
		PROVIDER=$2 PROVIDER_SET=1
		shift
		;;
	--staged)
		[ $# -ge 2 ] || usage
		STAGED=$2 STAGED_SET=1
		shift
		;;
	-h | --help) usage ;;
	-) [ -n "$PR" ] && [ -z "$REPORT" ] || usage; REPORT=- ;;
	-*) note "unknown option '$1'"; usage ;;
	*)
		if [ -z "$PR" ]; then
			PR=$1
		elif [ -z "$REPORT" ]; then
			REPORT=$1
		else
			usage
		fi
		;;
	esac
	shift
done
[ -n "$PR" ] && [ -n "$REPORT" ] || usage
[ -z "$VALIDATE" ] || [ "$DRY" = 0 ] || { note "--validate and --dry-run do not combine: one asks the forge nothing, the other reads it"; usage; }
case $PR in '' | *[!0-9]*) note "'$PR' is not a pull request number"; usage ;; esac
if [ "$REPORT" != - ]; then
	[ -f "$REPORT" ] || { note "report '$REPORT' does not exist or is not a file"; usage; }
	[ -r "$REPORT" ] || { note "report '$REPORT' is not readable"; usage; }
fi
if [ -z "$VERIFIER" ]; then
	[ -z "$RUNG_SET$PROVIDER_SET$STAGED_SET" ] || { note "--rung, --provider and --staged describe a verifier's run; they need --verifier"; usage; }
else
	# runtime/R227: the rung the resolver named, passed on; nothing else.
	case $RUNG in
	cross-provider | same-provider) ;;
	'') die "$EX_DATAERR" "a verifier's report needs --rung, the rung the resolver named for its run (cross-provider or same-provider) — nothing posted, nothing recorded" ;;
	*) die "$EX_DATAERR" "--rung '$RUNG' is no rung: the resolver names cross-provider or same-provider — nothing posted, nothing recorded" ;;
	esac
	case $PROVIDER in
	[a-z]*) case $PROVIDER in *[!a-z0-9._-]*) PROVIDER= ;; esac ;;
	*) PROVIDER= ;;
	esac
	[ -n "$PROVIDER" ] || die "$EX_DATAERR" "a verifier's report needs --provider, its model's provider as a token (a lowercase letter, then lowercase letters, digits, . _ or -) — nothing posted, nothing recorded"
	# runtime/R212, R220: the report is held to what was staged for it.
	[ -n "$STAGED" ] && [ -f "$STAGED/pins" ] && [ -r "$STAGED/pins" ] && [ -f "$STAGED/findings" ] && [ -r "$STAGED/findings" ] ||
		die "$EX_DATAERR" "a verifier's report needs --staged <dir>, the directory its dispatch staged, holding a pins file and a findings file (either may be empty) — nothing posted, nothing recorded"
fi
if [ -n "$COMMIT" ]; then
	case $COMMIT in *[!0-9a-fA-F]* | '' | ? | ?? | ??? | ???? | ????? | ??????) die "$EX_USAGE" "--commit '$COMMIT' is not a hex sha of at least seven characters" ;; esac
	COMMIT=$(printf '%s' "$COMMIT" | tr 'A-F' 'a-f')
fi

# --- the policy: an allow-list, as data ----------------------------------------
# --validate posts nothing, so it reads no policy and needs no forge CLI.
if [ -z "$VALIDATE" ]; then
# Anchored on where THIS FILE lives unless named explicitly: a policy file is
# sourced, which is to say executed, and standing in a foreign clone must never
# run its code as you (the reason scripts/agents.lib.sh gives).
POLICY=${BROKER_CONFIG:-$ROOT/scripts/forge-broker.kit.config.sh}
[ -f "$POLICY" ] || die "$EX_CONFIG" "policy file '$POLICY' does not exist"
BROKER_OPERATIONS=
BROKER_OP_REVIEW_ENDPOINT=
BROKER_OP_REVIEW_EVENT=
BROKER_OP_COMMENT_ENDPOINT=
# shellcheck disable=SC1090
. "$POLICY"
allowed() {
	for _al_op in $BROKER_OPERATIONS; do
		[ "$_al_op" = "$1" ] && return 0
	done
	return 1
}
for op in review comment; do
	allowed "$op" || die "$EX_CONFIG" "the policy '$POLICY' does not allow the '$op' operation, and this broker performs it — nothing posted. BROKER_OPERATIONS is '$BROKER_OPERATIONS'."
done
[ -n "$BROKER_OP_REVIEW_ENDPOINT" ] || die "$EX_CONFIG" "the policy allows 'review' but names no BROKER_OP_REVIEW_ENDPOINT"
[ -n "$BROKER_OP_COMMENT_ENDPOINT" ] || die "$EX_CONFIG" "the policy allows 'comment' but names no BROKER_OP_COMMENT_ENDPOINT"
# The one value this script will not take on trust even from its own policy:
# any event but COMMENT lets a worker's report approve or block a PR.
[ "$BROKER_OP_REVIEW_EVENT" = COMMENT ] || die "$EX_CONFIG" "BROKER_OP_REVIEW_EVENT is '$BROKER_OP_REVIEW_EVENT'; the broker posts reviews with event COMMENT only — a review must never approve or block a PR on a worker's word (ADR-0009)"
REVIEW_EP="repos/{owner}/{repo}/$(printf '%s' "$BROKER_OP_REVIEW_ENDPOINT" | sed "s/{pr}/$PR/g")"
COMMENT_EP="repos/{owner}/{repo}/$(printf '%s' "$BROKER_OP_COMMENT_ENDPOINT" | sed "s/{pr}/$PR/g")"

# --- the forge CLI -------------------------------------------------------------
command -v gh >/dev/null 2>&1 || die "$EX_UNAVAILABLE" "the forge CLI 'gh' is not on PATH — the broker has no other way to reach the forge"
fi

# --- scratch ----------------------------------------------------------------------
TMP=$(mktemp -d "${TMPDIR:-/tmp}/forge-broker.XXXXXX") || die 1 "cannot create a scratch directory"
trap 'rm -rf "$TMP"' EXIT INT TERM HUP
mkdir -p "$TMP/findings"

if [ "$REPORT" = - ]; then
	cat >"$TMP/report.md"
else
	cp "$REPORT" "$TMP/report.md"
fi
[ -s "$TMP/report.md" ] || die "$EX_DATAERR" "the report is empty — nothing to validate, nothing posted"

# --- 2. the contract ----------------------------------------------------------------
# One awk pass, bytes not characters (the tags are emoji and the dash is
# multi-byte; C collation keeps every byte a byte). It writes what it found
# into scratch — one file per fact, one pair of files per finding — and every
# violation to $TMP/error. The shell reads the verdict of that pass, never the
# report again.
LC_ALL=C awk -v out="$TMP" '
BEGIN {
	order[1] = "CRITICAL"; order[2] = "HIGH"; order[3] = "MEDIUM"; order[4] = "LOW"
	initial["CRITICAL"] = "C"; initial["HIGH"] = "H"; initial["MEDIUM"] = "M"; initial["LOW"] = "L"
	want = 1; sev = ""; n = 0; infinding = 0; verdict = 0; axis1 = 0; axis2 = 0; tagged = 0
}
function err(msg) { print msg >> (out "/error") }
NR == 1 {
	if ($0 ~ /^REVIEWED:[ \t]*[0-9a-fA-F]+[ \t]*$/) {
		s = $0; sub(/^REVIEWED:[ \t]*/, "", s); sub(/[ \t]*$/, "", s)
		if (length(s) != 40) err("the REVIEWED line carries " length(s) " hex characters, not a full 40-character sha: " $0)
		else print tolower(s) > (out "/reviewed")
	} else err("the first line is not REVIEWED: <sha> — it reads: " substr($0, 1, 80))
	next
}
/^VERDICT:/ && !verdict {
	verdict = 1
	print $0 > (out "/verdict")
	next
}
# The two axis headings are part of the contract, and the second one closes
# Axis 1: findings stop being recognised there, tags start.
/^##[ \t]+Axis[ \t]*1/ { axis1 = 1; infinding = 0; next }
/^##[ \t]+Axis[ \t]*2/ { axis2 = 1; sev = "done"; infinding = 0; next }
/^#### (CRITICAL|HIGH|MEDIUM|LOW)[ \t]*$/ {
	h = $2
	infinding = 0
	if (want > 4) { err("a fifth severity heading: " $0); next }
	if (h != order[want]) { err("severity heading out of order: found #### " h " where #### " order[want] " was expected"); next }
	want++
	sev = h
	seen[h] = 1
	next
}
# An empty severity section STATES its absence; the broker never infers it.
sev != "" && sev != "done" && !infinding && /^[^A-Za-z0-9]*[Nn]one found/ { absent[sev] = 1; next }
sev != "" && sev != "done" && /^([-*][ \t]+)?\*\*[CHML]-[0-9]+\*\*/ {
	n++
	line = $0
	sub(/^[-*][ \t]+/, "", line)
	id = line; sub(/^\*\*/, "", id); sub(/\*\*.*$/, "", id)
	path = ""; lno = ""
	rest = line; sub(/^\*\*[^*]*\*\*[ \t]*/, "", rest)
	if (match(rest, /^`[^`]+`/)) {
		loc = substr(rest, 2, RLENGTH - 2)
		k = 0
		for (i = length(loc); i > 0; i--) if (substr(loc, i, 1) == ":") { k = i; break }
		if (k > 1 && k < length(loc)) {
			path = substr(loc, 1, k - 1); lno = substr(loc, k + 1)
			# A range, <first>-<last>, is anchored on its first line (T-212).
			if (lno ~ /^[0-9]+-[0-9]+$/) {
				last = lno; sub(/^[0-9]+-/, "", last); sub(/-[0-9]+$/, "", lno)
				if (last + 0 < lno + 0) lno = ""
			}
			if (lno !~ /^[0-9]+$/ || lno + 0 == 0) { path = ""; lno = "" }
		}
	}
	fid[n] = id
	cnt[sev]++
	if (substr(id, 1, 1) != initial[sev]) err("finding " id " sits under #### " sev " — IDs are C-1, H-1, M-1, L-1 …, numbered from 1 within their own severity")
	if (path == "") err("finding " id " carries no readable `path:line` — the shape is **<ID>** `<file>:<line>` — <text>, and a location the broker cannot read is a finding it cannot anchor")
	printf "%s\t%s\t%s\t%s\n", id, sev, path, lno > (out "/findings/" n ".meta")
	print line > (out "/findings/" n ".body")
	infinding = n
	next
}
infinding && /^[ \t]*$/ { infinding = 0; next }
infinding {
	if ($0 ~ /^[^A-Za-z0-9]*fix:[ \t]*[^ \t]/) hasfix[infinding] = 1
	print $0 >> (out "/findings/" infinding ".body"); next
}
(sev == "LOW" || sev == "done") && /^([-*][ \t]+)?[^A-Za-z0-9#`*]*(UNSPECIFIED|MISSING|MIXED COMMIT|SPECIFIED)([ \t]|$)/ {
	line = $0
	sub(/^[-*][ \t]+/, "", line)
	tagged++
	print line >> (out "/behavior")
	next
}
END {
	if (!verdict) err("no VERDICT: line")
	if (want <= 4) err("the severity heading #### " order[want] " is missing — all four appear, in order, always")
	if (!axis1) err("no `## Axis 1` heading — the standards axis opens with it")
	if (!axis2) err("no `## Axis 2` heading — the behavior confirm-list opens with it, and the broker never writes a confirm-list the worker did not")
	for (i = 1; i <= 4; i++) {
		s = order[i]
		if (seen[s] && !cnt[s] && !absent[s]) err("the #### " s " section holds no finding and does not state absence — an empty heading carries the line `— none found.`, so that absence is stated and never inferred")
	}
	for (i = 1; i <= n; i++) if (!hasfix[i]) err("finding " fid[i] " carries no `↳ fix:` line — a finding without the concrete change is half a finding")
	if (axis2 && !tagged) err("the `## Axis 2` section holds no item opening with its tag (⚠️ UNSPECIFIED, ❌ MISSING, 🔀 MIXED COMMIT, ✅ SPECIFIED) — a confirm-list the broker cannot read is not one it may publish as empty")
	print n > (out "/count")
}
' "$TMP/report.md"

# A report in which no lens ran says so with one line and no other (#817):
# /review-pr's NO-LENS.md verdict, which the broker traces as blocked with
# no lens counted. A VERDICT whose first word is "blocked" in any case is
# that line or it is refused — a near miss would otherwise post a verdict
# the trace reads as no outcome at all — and since no lens ran, no lens
# raised: a finding beside it contradicts it.
NO_LENS_VERDICT='BLOCKED — no lens ran; this is not a review'
NO_LENS=
VERDICT_LINE=$(head -n 1 "$TMP/verdict" 2>/dev/null)
VERDICT=$(printf '%s' "$VERDICT_LINE" | sed -e 's/^VERDICT:[ 	]*//' -e 's/[ 	]*$//')
if [ -n "$VERDICT_LINE" ]; then
	if printf '%s\n' "$VERDICT" | LC_ALL=C grep -qi '^blocked\([^A-Za-z]\|$\)'; then
		if [ "$VERDICT" != "$NO_LENS_VERDICT" ]; then
			echo "a VERDICT opening with BLOCKED is the no-lens verdict, and its one shape is: VERDICT: $NO_LENS_VERDICT" >>"$TMP/error"
		elif [ "$(cat "$TMP/count" 2>/dev/null)" != 0 ]; then
			echo "the verdict says no lens ran, yet the report carries a finding — no lens ran means no lens raised one" >>"$TMP/error"
		else
			NO_LENS=yes
		fi
	fi
fi
# The outcome is the kind's own word (ADR-0008 clause 1, as amended for #348),
# and the worker's VERDICT line is a sentence: its opening is the contract's
# "blocking or not", so that is read and nothing else — "not blocking",
# "no blocking" and the contract's own clean "no findings" are pass,
# "blocking" is blocked — and the sentence goes whole into the reason. An
# opening that is none of these is refused here, before anything is posted
# (ADR-0034, #832): the trace refuses a verdict with no outcome, so a review
# landed with an unreadable verdict would be one no reader could count.
case $(printf '%s' "$VERDICT" | tr '[:upper:]' '[:lower:]') in
'not blocking'* | 'no blocking'* | 'no findings'*) VERDICT_WORD=pass ;;
blocking*) VERDICT_WORD=blocked ;;
*) VERDICT_WORD= ;;
esac
[ -z "$NO_LENS" ] || VERDICT_WORD=blocked
if [ -n "$VERDICT_LINE" ] && [ -z "$VERDICT_WORD" ] && [ ! -s "$TMP/error" ]; then
	echo "the VERDICT line opens with none of the contract's words — not blocking, no blocking, no findings, blocking — so it carries no outcome: $VERDICT_LINE" >>"$TMP/error"
fi

if [ -s "$TMP/error" ]; then
	note "the report fails the worker contract; nothing posted:"
	sed 's/^/forge-broker:   /' "$TMP/error" >&2
	exit "$EX_DATAERR"
fi
REVIEWED=$(cat "$TMP/reviewed")
COUNT=$(cat "$TMP/count")

# --commit may be abbreviated; the report's REVIEWED sha is full, so agreement
# is a prefix match.
if [ -n "$COMMIT" ]; then
	case $REVIEWED in
	"$COMMIT"*) ;;
	*) die "$EX_DATAERR" "the report says REVIEWED: $REVIEWED but the session recorded --commit $COMMIT; the two must agree — nothing posted" ;;
	esac
fi

# --- 2b. a verifier's judgments (runtime/R212, R220; #943) -------------------------
# Each staged pin and each staged finding is answered once, in its shape, with
# a word of its closed list, and each finding verdict's span is found on the
# line it cites at the reviewed commit — or nothing posts and nothing records.
# Read before the forge is asked anything. The ids and the words reach the
# trace; the span reaches only the posted comment, as the findings' text does.
V_DISPUTED=0
: >"$TMP/pins.got"
: >"$TMP/judged"
if [ -n "$VERIFIER" ]; then
	: >"$TMP/verror"
	cut -f1 "$STAGED/pins" | sed '/^$/d' >"$TMP/pins.want"
	cut -f1 "$STAGED/findings" | sed '/^$/d' >"$TMP/finds.want"
	V_WORDS=$(sh "$ROOT/scripts/vocab.sh" fields 2>/dev/null | sed -n 's/^finding-verdict: //p')
	[ -n "$V_WORDS" ] || [ ! -s "$TMP/finds.want" ] ||
		echo "the vocabulary declares no finding-verdict field, so no finding verdict can be read (scripts/vocab.config.sh)" >>"$TMP/verror"
	LC_ALL=C awk -v out="$TMP" -v words=" $V_WORDS " '
		function err(m) { print m >> (out "/verror") }
		function trim(x) { sub(/^[ \t]+/, "", x); sub(/[ \t\r]+$/, "", x); return x }
		# cut <x> — the text before the first " — ", and the rest in rest.
		function cut(x,    k) { k = index(x, " — "); if (!k) { rest = ""; return "" } rest = substr(x, k + length(" — ")); return trim(substr(x, 1, k - 1)) }
		BEGIN {
			while ((getline l < (out "/pins.want")) > 0) { if (!(l in pwant)) porder[++np] = l; pwant[l] = 1 }
			while ((getline l < (out "/finds.want")) > 0) { if (!(l in fwant)) forder[++nf] = l; fwant[l] = 1 }
		}
		/^[ \t]*([-*][ \t]+)?pin:/ {
			x = $0; sub(/^[ \t]*([-*][ \t]+)?pin:[ \t]*/, "", x)
			id = cut(x); w = trim(rest)
			if (id == "" || w == "") { err("a pin line not in the shape pin: <id> — <upheld|disputed>: " substr($0, 1, 80)); next }
			if (!(id in pwant)) { err("a pin line for " id ", which is no pass row staged for this run"); next }
			if (w != "upheld" && w != "disputed") { err("the pin line for " id " says \"" substr(w, 1, 40) "\" — a pin is upheld or disputed, no third word"); next }
			if (pgot[id]++) { err("two pin lines for " id " — one per pass row"); next }
			print id "\t" w > (out "/pins.got")
			next
		}
		/^[ \t]*([-*][ \t]+)?finding:/ {
			x = $0; sub(/^[ \t]*([-*][ \t]+)?finding:[ \t]*/, "", x)
			id = cut(x); x = rest; w = cut(x); x = rest; ev = cut(x); span = trim(rest)
			if (id == "" || w == "" || ev == "" || span == "") { err("a finding verdict line not in the shape finding: <id> — <word> — <path>:<line> — <span>: " substr($0, 1, 80)); next }
			if (!(id in fwant)) { err("a finding verdict for " id ", which is no kit finding staged for this run"); next }
			if (index(words, " " w " ") == 0 || w !~ /^[a-z][a-z0-9-]*$/) { err("the finding verdict for " id " says \"" substr(w, 1, 40) "\" — the vocabulary'"'"'s finding-verdict field holds" words); next }
			k = 0; for (i = length(ev); i > 0; i--) if (substr(ev, i, 1) == ":") { k = i; break }
			path = k ? substr(ev, 1, k - 1) : ""; ln = k ? substr(ev, k + 1) : ""
			if (path !~ /^[A-Za-z0-9._][A-Za-z0-9._\/-]*$/ || ln !~ /^[1-9][0-9]*$/) { err("the finding verdict for " id " cites no readable <path>:<line> in the plain set: " substr(ev, 1, 80)); next }
			if (fgot[id]++) { err("two finding verdicts for " id " — one per staged finding"); next }
			gsub(/\t/, " ", span)
			print id "\t" w "\t" path "\t" ln "\t" span > (out "/judged")
			next
		}
		END {
			for (i = 1; i <= np; i++) if (!(porder[i] in pgot)) err("no pin line for " porder[i] ", a pass row staged for this run")
			for (i = 1; i <= nf; i++) if (!(forder[i] in fgot)) err("no finding verdict for " forder[i] ", a kit finding staged for this run")
		}
	' "$TMP/report.md"
	if [ -s "$TMP/judged" ]; then
		if ! (unset GIT_DIR GIT_WORK_TREE && git cat-file -e "$REVIEWED^{commit}") 2>/dev/null; then
			echo "the reviewed commit $REVIEWED is not in this checkout, so no finding verdict's span can be found — run the broker from the checkout that holds it" >>"$TMP/verror"
		else
			while IFS='	' read -r j_id j_word j_path j_line j_span; do
				# Tabs read as spaces on both sides: the span's were folded
				# when it was lifted, so the line's are folded here.
				j_text=$( (unset GIT_DIR GIT_WORK_TREE && git show "$REVIEWED:$j_path") 2>/dev/null | sed -n "${j_line}p" | tr '\t' ' ')
				J_TEXT=$j_text J_SPAN=$j_span awk 'BEGIN { exit !index(ENVIRON["J_TEXT"], ENVIRON["J_SPAN"]) }' ||
					echo "the finding verdict for $j_id quotes a span not found on $j_path:$j_line at $REVIEWED" >>"$TMP/verror"
			done <"$TMP/judged"
		fi
	fi
	if [ -s "$TMP/verror" ]; then
		note "the verifier's judgments fail the contract; nothing posted, nothing recorded:"
		sed 's/^/forge-broker:   /' "$TMP/verror" >&2
		exit "$EX_DATAERR"
	fi
	V_DISPUTED=$(awk -F'\t' '$2 == "disputed" { n++ } END { print n + 0 }' "$TMP/pins.got")
fi
if [ -n "$VALIDATE" ]; then
	echo "valid: the report at $REVIEWED meets the worker contract${VERIFIER:+ and answers what was staged}; nothing posted"
	exit 0
fi

# --- 3. the head, and the commit the review is anchored to -----------------------
HEAD=$(gh pr view "$PR" --json headRefOid --jq .headRefOid 2>"$TMP/gh.err") || {
	sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
	die "$EX_UNAVAILABLE" "the forge did not answer for PR #$PR"
}
HEAD=$(printf '%s' "$HEAD" | tr -d ' \r\n' | tr 'A-F' 'a-f')
[ -n "$HEAD" ] || die "$EX_UNAVAILABLE" "the forge returned no head sha for PR #$PR"
# Three cases, decided by the PR's own commit list (PRD #261, ADR-0009's
# amendment of clause 6). The review is always anchored to the commit it
# REVIEWED, never to whatever the head is at post time:
#   head      — post as ever;
#   in list   — commits were added since: with --commit, post at the reviewed
#               commit, check locations against base...reviewed, and say so
#               first in the body; without it, post nothing, exit 65;
#   not there — the branch was rewritten: the reviewed code no longer exists
#               on the PR, and posting would not make it current. Exit 75.
# The forge lists at most 250 commits of a PR; a reviewed commit beyond that
# reads as "not there", which fails safe — a re-run, never a misplaced review.
DRIFT=
if [ "$REVIEWED" != "$HEAD" ]; then
	gh api "repos/{owner}/{repo}/pulls/$PR/commits" --paginate --jq '.[].sha' >"$TMP/commits" 2>"$TMP/gh.err" || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge did not list the commits of PR #$PR"
	}
	tr 'A-F' 'a-f' <"$TMP/commits" | tr -d ' \r' | grep -qx "$REVIEWED" ||
		die "$EX_TEMPFAIL" "reviewed commit $REVIEWED is not in PR #$PR (head is $HEAD) — the branch was rewritten; re-run the review. Nothing posted"
	# Behind the head, the forge no longer vouches for REVIEWED — it is the
	# worker's word alone, and any commit in the list would be accepted. So
	# on drift the session's own record is mandatory: without --commit,
	# nothing posts, exit 65, the family of a contradicting --commit.
	[ -n "$COMMIT" ] ||
		die "$EX_DATAERR" "reviewed commit $REVIEWED is behind the head $HEAD of PR #$PR, and a drifted review needs --commit <sha> to vouch for it — nothing posted"
	DRIFT=$HEAD
fi

# --- 4. locations against the diff that was reviewed ----------------------------------------
# What a withheld finding is said to be missing from: on drift it is the
# reviewed commit's diff, never the PR's current one (the log and the body).
if [ -z "$DRIFT" ]; then
	DIFF_LOG="the diff of PR #$PR"
	DIFF_BODY="this PR diff"
	gh pr diff "$PR" >"$TMP/pr.diff" 2>"$TMP/gh.err" || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge did not return the diff of PR #$PR"
	}
else
	DIFF_LOG="the diff from the base to reviewed commit $REVIEWED"
	DIFF_BODY="the diff at the reviewed commit"
	# The diff the worker saw: base...reviewed, three dots, as the PR's own
	# diff is computed — so a location valid at the reviewed commit is kept,
	# and one the later commits added is not claimed for it. The base is
	# named by its commit, never its branch: a ref name may carry characters
	# a URL path does not survive, and an oid is only ever hex.
	BASE=$(gh pr view "$PR" --json baseRefOid --jq .baseRefOid 2>"$TMP/gh.err") || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge did not name the base commit of PR #$PR"
	}
	BASE=$(printf '%s' "$BASE" | tr -d ' \r\n' | tr 'A-F' 'a-f')
	case "$BASE" in
	'' | *[!0-9a-f]*) die "$EX_UNAVAILABLE" "the forge returned no usable base commit for PR #$PR" ;;
	esac
	gh api -H 'Accept: application/vnd.github.diff' "repos/{owner}/{repo}/compare/$BASE...$REVIEWED" >"$TMP/pr.diff" 2>"$TMP/gh.err" || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge did not return the diff from $BASE to $REVIEWED"
	}
fi
# The right-hand side of every hunk, as `path<TAB>start<TAB>end`; a finding's
# line must sit inside one of its file's ranges.
#
# THE PATH IS THE WHOLE REST OF THE LINE, NOT ITS SECOND FIELD. A name with
# spaces is truncated by `$2`, and git QUOTES a name that is not plain ASCII
# (core.quotePath) in C style, octal escapes and all. Either way a valid
# finding on that file would be dropped as "not in the diff" and its severity
# section published as "none found" — absence inferred from a parse bug. So:
# take the rest of the line, unquote it when it is quoted, then strip `b/`,
# and keep the ranges TAB-separated so a space in a path stays inside it.
LC_ALL=C awk '
	function unquote(s,   r, i, n, c, o, v, k) {
		s = substr(s, 2, length(s) - 2)
		r = ""; n = length(s)
		for (i = 1; i <= n; i++) {
			c = substr(s, i, 1)
			if (c != "\\") { r = r c; continue }
			i++; c = substr(s, i, 1)
			if (c == "n") r = r "\n"
			else if (c == "t") r = r "\t"
			else if (c == "r") r = r "\r"
			else if (c == "a") r = r sprintf("%c", 7)
			else if (c == "b") r = r sprintf("%c", 8)
			else if (c == "f") r = r sprintf("%c", 12)
			else if (c == "v") r = r sprintf("%c", 11)
			else if (c >= "0" && c <= "7") {
				o = c
				while (length(o) < 3 && substr(s, i + 1, 1) >= "0" && substr(s, i + 1, 1) <= "7") { i++; o = o substr(s, i, 1) }
				v = 0
				for (k = 1; k <= length(o); k++) v = v * 8 + (substr(o, k, 1) + 0)
				r = r sprintf("%c", v)
			}
			else r = r c
		}
		return r
	}
	/^\+\+\+ / {
		p = substr($0, 5)
		sub(/\r$/, "", p)
		if (substr(p, 1, 1) == "\"") p = unquote(p)
		if (p == "/dev/null") { p = ""; next }
		sub(/^b\//, "", p)
		next
	}
	/^@@ / && p != "" {
		m = $3; sub(/^\+/, "", m)
		split(m, a, ",")
		s = a[1] + 0
		c = (a[2] == "" ? 1 : a[2] + 0)
		if (c > 0) printf "%s\t%s\t%s\n", p, s, s + c - 1
	}
' "$TMP/pr.diff" >"$TMP/hunks"
in_diff() { LC_ALL=C awk -F'\t' -v p="$1" -v l="$2" '$1 == p && $2 + 0 <= l + 0 && l + 0 <= $3 + 0 { f = 1 } END { exit !f }' "$TMP/hunks"; }

# --- the payloads --------------------------------------------------------------------------
# json_str — standard input as the inside of a JSON string, on one line:
# backslash, quote, tab and CR escaped, lines joined with \n, every other
# control character removed first (tr, whose octal ranges are POSIX).
json_str() {
	tr -d '\001-\010\013\014\016-\037' | LC_ALL=C awk '
		NR > 1 { printf "\\n" }
		{
			n = length($0)
			for (i = 1; i <= n; i++) {
				c = substr($0, i, 1)
				if (c == "\\") printf "\\\\"
				else if (c == "\"") printf "\\\""
				else if (c == "\t") printf "\\t"
				else if (c == "\r") printf "\\r"
				else printf "%s", c
			}
		}
	'
}

HASH=$( (unset GIT_DIR GIT_WORK_TREE && git hash-object "$TMP/report.md") 2>/dev/null) || die 1 "git hash-object failed — git is required"
# A verifier's report carries a marker of its own (runtime/R209-R210): the
# lookup below greps for the whole marker, so the two never read as each other.
if [ -n "$VERIFIER" ]; then
	MARKER="<!-- forge-broker-verifier: $HASH -->"
	WHO="a verifier, an advisory reviewer from the run's $RUNG rung (provider \`$PROVIDER\`), that ran offline and read-only"
else
	MARKER="<!-- forge-broker: $HASH -->"
	WHO="a dispatched reviewer that ran offline and read-only"
fi

# The review body: the marker, the verdict, and the four headings, each
# stating absence or listing the findings that are inline below it. The
# finding text itself lives on the inline comment, once.
DROPPED=
NDROPPED=0
nlow=0
: >"$TMP/comments.json"
: >"$TMP/raises"
for sev in CRITICAL HIGH MEDIUM LOW; do
	printf '\n#### %s\n' "$sev" >>"$TMP/body.md"
	any=0
	secdrop=0
	i=1
	while [ "$i" -le "$COUNT" ]; do
		IFS='	' read -r f_id f_sev f_path f_line <"$TMP/findings/$i.meta"
		if [ "$f_sev" = "$sev" ]; then
			if [ "$sev" = LOW ]; then
				# /review-pr §5's band rule (#635): a LOW is counted and
				# traced, never posted by an agent path — so it takes no
				# inline comment, and its location is never the forge's to
				# refuse.
				printf '%s no\n' "$i" >>"$TMP/raises"
				nlow=$((nlow + 1))
			elif ! in_diff "$f_path" "$f_line"; then
				note "dropped $f_id: $f_path:$f_line is not in $DIFF_LOG — the forge would refuse the whole review for it"
				DROPPED="${DROPPED:+$DROPPED, }$f_id ($f_path:$f_line not in diff)"
				NDROPPED=$((NDROPPED + 1))
				secdrop=$((secdrop + 1))
			else
				any=1
				printf '%s yes\n' "$i" >>"$TMP/raises"
				printf '**%s** `%s:%s` — inline below.\n' "$f_id" "$f_path" "$f_line" >>"$TMP/body.md"
				[ -s "$TMP/comments.json" ] && printf ',' >>"$TMP/comments.json"
				printf '{"path":"%s","line":%s,"side":"RIGHT","body":"%s"}' \
					"$(printf '%s' "$f_path" | json_str)" "$f_line" "$(json_str <"$TMP/findings/$i.body")" >>"$TMP/comments.json"
			fi
		fi
		i=$((i + 1))
	done
	# Absence is only ever REPORTED absence. A section whose findings were all
	# withheld says so — "none found." there would be the broker putting a
	# claim the worker never made under its own review.
	if [ "$nlow" -gt 0 ]; then
		printf -- '— %s found; counted, not posted (a LOW is never posted by an agent: /review-pr §5).\n' "$nlow" >>"$TMP/body.md"
	elif [ "$any" != 1 ]; then
		if [ "$secdrop" = 0 ]; then
			printf -- '— none found.\n' >>"$TMP/body.md"
		else
			printf -- '— %s finding(s) withheld: their locations are not in %s; see the broker log.\n' "$secdrop" "$DIFF_BODY" >>"$TMP/body.md"
		fi
	fi
done
{
	# The drift line shares the marker's line: the marker must open the body
	# (step 5 finds it there), and the drift line must be the first thing a
	# reader sees. Plain text, because the rest of a line that opens with an
	# HTML comment is not rendered as markdown.
	if [ -n "$DRIFT" ]; then
		printf '%s Reviewed at %s; the head has since moved to %s, so comments on lines changed since show as outdated.\n' "$MARKER" "$REVIEWED" "$DRIFT"
	else
		printf '%s\n' "$MARKER"
	fi
	printf '%s\n\n' "$VERDICT_LINE"
	printf '## Axis 1 — Standards\n'
	cat "$TMP/body.md"
	printf '\n---\n_Standards axis of a review by %s; landed by the forge broker (`scripts/forge-broker.kit.sh`) at %s' "$WHO" "$REVIEWED"
	[ -n "$MODEL" ] && printf ', model `%s`' "$MODEL"
	[ -n "$HARNESS" ] && printf ' on `%s`' "$HARNESS"
	printf '. Event: COMMENT, by policy — this review never approves or blocks._\n'
} >"$TMP/review.md"
printf '{"commit_id":"%s","event":"%s","body":"%s","comments":[%s]}\n' \
	"$REVIEWED" "$BROKER_OP_REVIEW_EVENT" "$(json_str <"$TMP/review.md")" "$(cat "$TMP/comments.json")" >"$TMP/review.json"

{
	printf '%s\n' "$MARKER"
	printf '## Axis 2 — Behavior (for a human)\n\n'
	cat "$TMP/behavior"
	if [ -s "$TMP/pins.got" ]; then
		printf '\n### Check-table rows, judged\n\n'
		while IFS='	' read -r p_id p_word; do printf -- '- `%s` — %s\n' "$p_id" "$p_word"; done <"$TMP/pins.got"
	fi
	if [ -s "$TMP/judged" ]; then
		printf '\n### The kit review'"'"'s findings, judged\n\n'
		while IFS='	' read -r j_id j_word j_path j_line j_span; do
			printf -- '- **%s** — %s — `%s:%s` — quoting: %s\n' "$j_id" "$j_word" "$j_path" "$j_line" "$j_span"
		done <"$TMP/judged"
	fi
	[ -z "$VERIFIER" ] || printf '\n---\n_The verifier is advisory: this is not the review a landing requires, and it decides nothing (ADR-0044)._\n'
	printf '\n---\n_Behavior axis of the same dispatched review; a confirm-list for a human, never resolved by an agent (shared invariant §5)._\n'
} >"$TMP/comment.md"
printf '{"body":"%s"}\n' "$(json_str <"$TMP/comment.md")" >"$TMP/comment.json"

if [ "$DRY" = 1 ]; then
	printf 'POST %s\n' "$REVIEW_EP"
	cat "$TMP/review.json"
	printf 'POST %s\n' "$COMMENT_EP"
	cat "$TMP/comment.json"
	[ "$NDROPPED" = 0 ] || printf 'dropped %s finding(s): %s\n' "$NDROPPED" "$DROPPED"
	[ -z "$DRIFT" ] || printf 'drift: reviewed %s, head %s\n' "$REVIEWED" "$DRIFT"
	note "dry run — nothing posted, nothing traced"
	exit 0
fi

# --- 5. already landed? -----------------------------------------------------------------------
# `url<TAB>body` per review or comment; the marker is the first line of every
# body this script writes, so it follows the tab directly.
#
# A LISTING THAT FAILED IS NOT AN EMPTY LISTING. The marker is the whole of
# clause 8's recovery guarantee: a lookup that 502s, or that a stale token
# refuses, must never read as "the marker is not there", or the retry posts
# the review a second time. So the forge's own status is kept — the `grep`
# runs on a file, never in the pipeline whose status the shell would read —
# and a refusal on EITHER lookup is exit 69 before either write.
existing() {
	gh api "$1" --paginate --jq '.[] | "\(.html_url)\t\(.body)"' >"$TMP/listing" 2>"$TMP/gh.err" || return 1
	grep -F "	$MARKER" "$TMP/listing" | head -n 1 | cut -f1
}
REVIEW_URL=$(existing "$REVIEW_EP") || {
	sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
	die "$EX_UNAVAILABLE" "the forge did not list the reviews of PR #$PR, so an absent marker cannot be told from an unread one — nothing posted; re-run when the forge answers"
}
COMMENT_URL=$(existing "$COMMENT_EP") || {
	sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
	die "$EX_UNAVAILABLE" "the forge did not list the comments of PR #$PR, so an absent marker cannot be told from an unread one — nothing posted; re-run when the forge answers"
}

# --- 6. the two operations ---------------------------------------------------------------------
# Both bodies already carry the marker: a retry of a run that reached step 7.
RETRY=
[ -n "$REVIEW_URL" ] && [ -n "$COMMENT_URL" ] && RETRY=1
if [ -n "$REVIEW_URL" ]; then
	note "the review for this report already landed: $REVIEW_URL"
else
	REVIEW_URL=$(gh api --method POST "$REVIEW_EP" --input - --jq .html_url <"$TMP/review.json" 2>"$TMP/gh.err") || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge refused the review on PR #$PR; the behavior comment was not attempted"
	}
fi
if [ -n "$COMMENT_URL" ]; then
	note "the behavior comment for this report already landed: $COMMENT_URL"
else
	COMMENT_URL=$(gh api --method POST "$COMMENT_EP" --input - --jq .html_url <"$TMP/comment.json" 2>"$TMP/gh.err") || {
		sed 's/^/forge-broker:   /' "$TMP/gh.err" >&2
		die "$EX_UNAVAILABLE" "the forge refused the behavior comment on PR #$PR; the review is at $REVIEW_URL"
	}
fi
printf '%s\n%s\n' "$REVIEW_URL" "$COMMENT_URL"
[ "$NDROPPED" = 0 ] || printf 'dropped %s finding(s): %s\n' "$NDROPPED" "$DROPPED"
[ -z "$DRIFT" ] || printf 'drift: reviewed %s, head %s\n' "$REVIEWED" "$DRIFT"

# --- 7. the trace ------------------------------------------------------------------------------
# Never load-bearing: the review landed whatever the trace says (ADR-0008
# clause 4). Kit-only script, so the kit's own policy is the default seam —
# scripts/trace.sh read through scripts/trace.kit.config.sh, what
# scripts/trace.kit.sh runs; a caller's TRACE_CONFIG still wins.
#
# trace loud|quiet <field>=<value> … — `quiet` silences the unconfigured note.
# The note's switch is set on the external command, never in front of this
# function: POSIX leaves unspecified whether an assignment before a function
# call outlives it, and a quiet that leaked would silence the loud call too.
trace() {
	_tr_quiet=
	[ "$1" = quiet ] && _tr_quiet=1
	shift
	[ -z "$MODEL" ] || set -- "$@" "model=$MODEL"
	[ -z "$HARNESS" ] || set -- "$@" "harness=$HARNESS"
	TRACE_QUIET="${_tr_quiet:-${TRACE_QUIET:-}}" TRACE_CONFIG="${TRACE_CONFIG:-$ROOT/scripts/trace.kit.config.sh}" \
		sh "$ROOT/scripts/trace.sh" emit "$@" </dev/null || :
}
# agent_token <finding body> — the /review-pr §3 roster token for the lens
# the finding names. Its `↳ lens:` line is read first (#412): a roster token
# is the answer, any other word is `unattributed` — never the title beside
# it, never the spelling. With no lens line, the one sub-agent the text
# names by number or by title, `unattributed` when it names none or more
# than one. The answer is always a token from the closed list, never the
# report's spelling, and never a lens guessed from the text.
agent_token() {
	LC_ALL=C awk '
		BEGIN {
			split("security api-crud pattern simplicity reuse-dry test-hygiene", tok, " ")
			for (k = 1; k <= 6; k++) roster[tok[k]] = 1
			t[1] = "Security Sentinel"; t[2] = "API & CRUD Contract Manager"; t[3] = "Pattern & Refactor Enforcer"
			t[4] = "Simplicity Advocate"; t[5] = "Reuse & DRY Auditor"; t[6] = "Test Hygiene Inspector"
		}
		# The first lens line decides, present even when empty. The value is
		# read as a TOKEN: the backticks, asterisks and carriage return a copy
		# of the contract may carry are stripped, the case folded, and the
		# rest cut at the first character a token cannot hold — then the
		# closed list decides, so nothing the report spelled is what prints.
		!seen && /^[^A-Za-z0-9]*[Ll]ens:/ {
			seen = 1
			lens = $0; sub(/^[^A-Za-z0-9]*[Ll]ens:/, "", lens)
			gsub(/[`*\r]/, "", lens); sub(/^[ \t]+/, "", lens)
			lens = tolower(lens); sub(/[^a-z0-9-].*$/, "", lens)
			next
		}
		{
			for (k = 1; k <= 6; k++) if (index($0, t[k]) || $0 ~ ("Agent " k "([^0-9]|$)")) hit[k] = 1
		}
		END {
			if (seen) { print (lens in roster ? lens : "unattributed"); exit }
			for (k in hit) { n++; a = tok[k] }
			print (n == 1 ? a : "unattributed")
		}
	' "$1"
}
# A retry traces nothing the first run traced. Both bodies carrying the
# marker means the first run got past both writes, and so reached the emits
# below — this section never exits early — so a second set would double-count
# every finding /retro reads. One note says the retry happened. A run that
# found only the review posted the comment itself: the first run died before
# the trace, and this run's emits are the only ones.
if [ -n "$RETRY" ]; then
	trace loud kind=note "subject=pr:#$PR" outcome=retry data.via=broker "data.review=$REVIEW_URL" "data.comment=$COMMENT_URL" \
		"reason=the review already landed with this report's marker; its raises and verdicts are the first run's"
	exit 0
fi
# One raise per finding that landed inline, before the verdicts (/review-pr
# §6: record, then verdict). The unconfigured note is said once, by the
# Axis-1 verdict below, not once per finding.
# A posted finding says posted=yes; a counted LOW says posted=no.
while read -r i f_posted; do
	IFS='	' read -r f_id f_sev f_path f_line <"$TMP/findings/$i.meta"
	f_where="${f_path}:${f_line}"
	case $f_where in *[!A-Za-z0-9./_:-]*) f_where=unsafe-path ;; esac
	f_note="posted inline by the forge broker"
	[ "$f_posted" = no ] && f_note="a LOW, counted in the review body and never posted (/review-pr §5)"
	[ "$f_where" = unsafe-path ] && f_note="$f_note; its path is outside the plain set, so data.where says unsafe-path"
	if [ -n "$VERIFIER" ]; then
		f_id=V-$f_id f_agent=verifier
	else
		f_agent=$(agent_token "$TMP/findings/$i.body")
	fi
	trace quiet kind=finding.raise "subject=pr:#$PR" outcome=raised "data.id=$f_id" \
		"data.severity=$(printf '%s' "$f_sev" | tr 'A-Z' 'a-z')" "data.agent=$f_agent" \
		"data.where=$f_where" data.via=broker "data.posted=$f_posted" "reason=$f_note"
done <"$TMP/raises"
# A verifier's verdict is its own kind and nothing else (runtime/R211,
# R227, ADR-0044): no review.verdict, so no reader of the kit's review counts
# it. Blocked on a CRITICAL or HIGH finding the report holds — posted or
# withheld, it is the report's — on a disputed check-table row, or on the
# no-lens verdict; pass otherwise. A finding verdict is one finding.verify
# each (runtime/R222), and moves the verdict not at all.
if [ -n "$VERIFIER" ]; then
	while IFS='	' read -r j_id j_word j_path j_line j_span; do
		trace quiet kind=finding.verify "subject=pr:#$PR" "outcome=$j_word" "data.id=$j_id" "data.where=$j_path:$j_line" \
			data.agent=verifier data.via=broker "reason=the verifier's verdict on a finding of the kit's review, its evidence on the posted comment"
	done <"$TMP/judged"
	V_OUT=pass
	[ -z "$NO_LENS" ] || V_OUT=blocked
	[ "$V_DISPUTED" = 0 ] || V_OUT=blocked
	i=1
	while [ "$i" -le "$COUNT" ]; do
		IFS='	' read -r f_id f_sev f_path f_line <"$TMP/findings/$i.meta"
		case $f_sev in CRITICAL | HIGH) V_OUT=blocked ;; esac
		i=$((i + 1))
	done
	V_REASON=$VERDICT
	[ -z "$NO_LENS" ] || V_REASON='no lens ran'
	trace loud kind=verify.verdict "subject=pr:#$PR" "outcome=$V_OUT" "reason=$V_REASON" data.via=broker \
		"data.reviewed=$REVIEWED" "data.provider=$PROVIDER" "data.rung=$RUNG" "data.disputed=$V_DISPUTED" \
		"data.review=$REVIEW_URL" "data.comment=$COMMENT_URL" "data.dropped=$NDROPPED"
	exit 0
fi
# VERDICT_WORD was read at validation, above, and is never empty here.
# The no-lens verdict is traced as /review-pr's NO-LENS.md records it in
# session — blocked, no lens counted, the roster the worker contract's six
# lenses, the reason its own — so the landing script (ADR-0032) refuses a
# head it is the only Axis-1 verdict on.
V_REASON=$VERDICT
[ -z "$NO_LENS" ] || V_REASON='no lens ran'
# shellcheck disable=SC2086 # the no-lens counts split into two words on purpose
trace loud kind=review.verdict "subject=pr:#$PR" "outcome=$VERDICT_WORD" "reason=$V_REASON" data.axis=1 ${NO_LENS:+data.lenses=0 data.roster=6} data.via=broker "data.review=$REVIEW_URL" "data.comment=$COMMENT_URL" "data.reviewed=$REVIEWED" "data.dropped=$NDROPPED"
# Axis 2, counted by tag as /review-pr §5b records it: `confirm` when any item
# needs the human, `pass` when none does.
tagcount() { LC_ALL=C grep -c "^[^A-Za-z0-9]*$1" "$TMP/behavior" || :; }
N_UNSPEC=$(tagcount UNSPECIFIED)
N_MIXED=$(tagcount 'MIXED COMMIT')
N_MISSING=$(tagcount MISSING)
# Of those, the approved acceptance tests the diff changed (acceptance/R33):
# a MISSING item whose line ends `— approved test changed`.
N_APPROVED=$(LC_ALL=C grep -c '^[^A-Za-z0-9]*MISSING.*— approved test changed[[:blank:]]*$' "$TMP/behavior" || :)
# The ⚠️ items read as outward (process/R54–R55, ADR-0038): every one but an
# item whose tag is followed by `scope: inside`, a word the vocabulary's scope
# field holds; a missing or unknown scope fails closed to the operator.
# Each outward item is listed as A2-<n>:<surface> (runtime/R142, ADR-0048
# clause 7), n its place in the confirm-list counted from 1 — every tagged
# line the report kept — and the surface the token written right after its
# scope when the vocabulary's surface field holds it, else `other`
# (process/R148). The count is the list's, so the two never disagree.
VOCAB_FIELDS_OUT=$(sh "$ROOT/scripts/vocab.sh" fields 2>/dev/null || :)
HAS_INSIDE=0
printf '%s\n' "$VOCAB_FIELDS_OUT" | grep -qE '^scope:( .*)? inside( |$)' && HAS_INSIDE=1
SURFACES=$(printf '%s\n' "$VOCAB_FIELDS_OUT" | sed -n 's/^surface: //p')
OUTWARD_ITEMS=$(LC_ALL=C awk -v inside="$HAS_INSIDE" -v words=" $SURFACES " '
	{ n++ }
	/^[^A-Za-z0-9]*UNSPECIFIED/ {
		rest = $0
		sub(/^[^A-Za-z0-9]*UNSPECIFIED[ \t]*/, "", rest)
		scope = ""
		if (match(rest, /^scope:[ \t]*[a-z-]*/)) {
			scope = substr(rest, RSTART, RLENGTH); sub(/^scope:[ \t]*/, "", scope)
			rest = substr(rest, RLENGTH + 1); sub(/^[ \t]*/, "", rest)
		}
		if (inside && scope == "inside") next
		s = "other"
		if (match(rest, /^surface:[ \t]*[a-z0-9-]*/)) {
			w = substr(rest, RSTART, RLENGTH); sub(/^surface:[ \t]*/, "", w)
			if (w != "" && index(words, " " w " ")) s = w
		}
		out = out (out == "" ? "" : ",") "A2-" n ":" s
	}
	END { print out }' "$TMP/behavior")
N_OUTWARD=0
[ -z "$OUTWARD_ITEMS" ] || N_OUTWARD=$(printf '%s\n' "$OUTWARD_ITEMS" | tr ',' '\n' | grep -c .)
AX2=pass
[ $((N_UNSPEC + N_MIXED + N_MISSING)) = 0 ] || AX2=confirm
trace quiet kind=review.verdict "subject=pr:#$PR" "outcome=$AX2" data.axis=2 data.via=broker \
	"data.unspecified=$N_UNSPEC" "data.outward=$N_OUTWARD" ${OUTWARD_ITEMS:+"data.outward_items=$OUTWARD_ITEMS"} "data.mixed=$N_MIXED" "data.missing=$N_MISSING" "data.approved_changed=$N_APPROVED" \
	"reason=the confirm-list counted by tag; the items are on the PR comment"
exit 0
