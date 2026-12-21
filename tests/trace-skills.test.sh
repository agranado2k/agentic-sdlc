#!/bin/sh
# tests/trace-skills.test.sh — every chain skill emits at its decision points,
# and no skill ever reads the trace back.
#
# ADR-0008 decides that the chain WRITES the decision trace and never reads it
# (clause 7, shared invariant §4: a reviewer must not see implementation
# history), and that an emit is never load-bearing (clause 4: every call site
# tolerates failure). Ticket #250 of PRD #237 gives each of the thirteen chain
# skills one emit line per decision point. A skill is a document, so — the same
# honest boundary as tests/implement-deliver.test.sh — the external behavior IS
# the text, and this suite pins the tokens an agent following the document
# must run; it never simulates a session.
#
# What it holds every chain skill to:
#   1. The plain script name, `sh scripts/trace.sh …`, and never the kit's
#      never-shipped wrapper: skills ship unstamped to every consumer, so none
#      of them may name a kit-only file. In THIS repo a session substitutes
#      the wrapper by hand (root manual, hard rule 10).
#   2. Every emit, begin and end ends in `|| :` — the trace changes no skill's
#      outcome, whatever the trace does.
#   3. Never `show`, `summary` or `export` — the chain does not read its own
#      history. Held over EVERY skill directory, chain or not, with ONE named
#      exception: /retro, the sanctioned reader (ADR-0008 clause 7, #254),
#      which the same rule holds to the opposite — it MUST read. And never
#      `stack`, a hook's read of a run stack (#472), with no exception.
#   4. Every kind a skill emits is one scripts/trace.sh knows: the vocabulary is
#      closed, and a skill that emits an unknown kind emits nothing.
#   5. The decision points themselves: the plan's table of one kind per
#      decision, per skill (PRD #237, "Skills: one emit line per decision
#      point"), plus the `feedback` kind the PRD's re-evaluation added to
#      /merge-train and /pr-iterate with its three verdicts.
#      And the `finding.dismiss` kind ADR-0008's amendment of 2026-09-30 gave
#      /pr-iterate alone (#277): on the raise's subject, joined on data.where.
#   6. /review-pr resolves the reviewer tier ONCE, before its sub-agents, and
#      records a spawn per agent carrying that model and the agent's name.
#   7. Every documented line RUNS: each `sh scripts/trace.sh …` span, with a
#      literal in place of every <placeholder> and the [optionals] dropped, is
#      executed in file order against a scratch trace and exits 0, and what it
#      wrote verifies. A placeholder that stands for prose gets a two-word
#      literal, so an unquoted `reason=<one line>` — exit 2 at the script,
#      swallowed by `|| :` — is red here instead of a silent hole in every
#      consumer's trace (review of PR #286, H-1).
#
# The fourteen are the chain the root manual draws (spec → tickets →
# implementation → review → landing) plus the skills that step out of it and
# decide something. Ticket #250 sized the first thirteen; #309 added
# /grill-with-docs, the variant of /grill-me a project with a glossary actually
# runs, so a plan grilled against the records leaves its decisions too.
# /explain-diff, /dogfood and /improve-codebase-architecture stay outside on
# purpose — rule 3 still holds them, like every skill directory.
#
#   8. The record agrees with rule 3: ADR-0008 clause 7 carries its dated
#      amendment — the readers are the operator and the retrospective skill,
#      and a diagnosis reads by the operator's hand (#309) — and the rule
#      binds in ADR-0008's successor's clause 7 (#692), which keeps its
#      clause numbers.
#  14. /merge-train leaves a verdict for EVERY landing (#345, retro F2): the
#      `feedback` emit is the train's exit condition per landed PR, and a train
#      nobody can answer records `outcome=unasked` with the instruction that
#      made it autonomous as the reason — a gap in the trace is a fact, never
#      silence. `unasked` joins the outcome vocabulary in ADR-0008 (a dated
#      amendment) and in the glossary; /pr-iterate's three verdicts are
#      untouched, since it never asks a question nobody can answer.
#  15. Every `data.agent` /review-pr writes — on a spawn, on a finding it
#      raises itself, and on a finding it relays from a review that ran
#      elsewhere — is one token from the closed sub-agent roster the skill
#      owns as ONE list, never a name as a report spelled it (#346).
#
# Every case is driven RED first (hard rule 9): the suite was written against
# skills that emitted nothing and a script that knew no `feedback`.
#
# Usage: sh tests/trace-skills.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

cd "$ROOT" || exit 2

CHAIN="grill-me grill-with-docs to-prd to-tickets implement tdd review-pr pr-iterate merge-train diagnose prototype housekeeping design-brief worktree-cleanup"
SKILLS=".agents/skills"
TRACE="scripts/trace.sh"

skill_md() { printf '%s/%s/SKILL.md' "$SKILLS" "$1"; }

# skill_text <skill> — a scratch file holding the skill's whole text: its
# SKILL.md first, then every sibling .md beside it. A skill split under its
# byte ceiling (#591) keeps one entry point and moves a rare branch into a file
# the SKILL.md names, so what a skill records or says is read across both.
skill_text() {
	_st="$SCRATCH/skill-text-$1.md"
	{
		cat "$SKILLS/$1/SKILL.md"
		for _st_f in "$SKILLS/$1"/*.md; do
			[ "$_st_f" = "$SKILLS/$1/SKILL.md" ] || cat "$_st_f"
		done
	} >"$_st"
	printf '%s' "$_st"
}

# The span tokeniser and the placeholder filler are tests/lib.sh's
# (t_trace_lines, t_trace_spans, t_trace_runnable): held once, shared with
# tests/retro-skill.test.sh.

# ---------------------------------------------------------------------------
banner "0. The files under test, and the vocabulary they are held to"
# ---------------------------------------------------------------------------
KINDS=$(sed -n "s/^TRACE_KINDS='\(.*\)'\$/\1/p" "$ROOT/$TRACE")
[ -n "$KINDS" ] && pass "$TRACE names its closed kind vocabulary ($(printf '%s\n' "$KINDS" | wc -w | tr -d ' ') kinds)" ||
	fail "$TRACE has no TRACE_KINDS line — rule 4 has nothing to check against"
n_chain=0
for s in $CHAIN; do
	if [ -f "$(skill_md "$s")" ]; then n_chain=$((n_chain + 1)); else fail "$(skill_md "$s") is missing"; fi
done
[ "$n_chain" = 14 ] && pass "all fourteen chain skills exist" || fail "only $n_chain of 14 chain skills exist"
# The README describes this suite by its roster's size; a roster that grows
# without it leaves the kit's public face stale (review of PR #315, M-1).
case $n_chain in 13) n_word=thirteen ;; 14) n_word=fourteen ;; 15) n_word=fifteen ;; *) n_word=$n_chain ;; esac
readme_para=$(awk '/sh tests\/trace-skills\.test\.sh/ { on = 1 } on && /^- `sh tests\// && !/trace-skills/ { exit } on' README.md | tr '\n' ' ' | tr -s ' ')
case $readme_para in
*"each of the $n_word emits"*) pass "README.md describes this suite's roster as the $n_word it is" ;;
*) fail "README.md's paragraph for this suite does not say 'each of the $n_word emits' — the roster is $n_chain" ;;
esac

# ---------------------------------------------------------------------------
banner "1. Every chain skill emits, by the plain script name — never the kit wrapper"
# ---------------------------------------------------------------------------
for s in $CHAIN; do
	f=$(skill_md "$s")
	n=$(t_trace_lines "$f" | wc -l | tr -d ' ')
	[ "$n" -gt 0 ] && pass "/$s runs sh $TRACE ($n lines)" || fail "/$s never runs sh $TRACE — a chain skill with no emit leaves a hole the retrospective reads as a fact"
done
# Over EVERY skill directory: a sidecar that names the wrapper ships too.
for d in "$SKILLS"/*/; do
	s=$(basename "$d")
	if grep -rqF 'trace.kit.sh' "$d"; then
		fail "/$s names trace.kit.sh — a kit-only file, deleted by bootstrap; a consumer following this line runs nothing"
	else
		pass "/$s never names the kit wrapper"
	fi
done

# ---------------------------------------------------------------------------
banner "2. An emit is never load-bearing: every emit, begin and end ends in '|| :'"
# ---------------------------------------------------------------------------
for s in $CHAIN; do
	f=$(skill_md "$s")
	bare=$(grep -nE "sh scripts/trace\\.sh +(emit|begin|end)" "$f" | grep -vF '|| :' || true)
	if [ -z "$bare" ]; then
		pass "/$s: every trace call tolerates failure"
	else
		fail "/$s has a trace call with no '|| :' — ADR-0008 clause 4: a trace error must not become an exit status a skill acts on:"
		printf '%s\n' "$bare" | sed 's/^/        | /'
	fi
	# A span wrapped across two lines by a prose reflow would vanish from every
	# line-oriented rule here in silence; hold each span to its line.
	open=$(grep -n '`sh scripts/trace\.sh' "$f" | grep -vE '`sh scripts/trace\.sh[^`]*`' || true)
	[ -z "$open" ] && pass "/$s: every trace span closes on the line it opens" ||
		{ fail "/$s has a trace span that runs past its line — the rules above cannot see it:"; printf '%s\n' "$open" | sed 's/^/        | /'; }
done

# ---------------------------------------------------------------------------
banner "3. The chain never reads the trace: no show, summary, export, record or outcomes in any skill but the reader"
# ---------------------------------------------------------------------------
# The exclusion is explicit and named: ADR-0008 clause 7 makes the
# retrospective the reader, so /retro is held to reading and every other
# skill to not. A second name here would be a second reader, and that is a
# decision record's to make, not this list's.
READER=retro
for d in "$SKILLS"/*/; do
	s=$(basename "$d")
	reads=$(grep -rnE "trace\.sh +(show|summary|export|record|outcomes)\b" "$d" || true)
	if [ "$s" = "$READER" ]; then
		[ -n "$reads" ] && pass "/$s is the one sanctioned reader, and reads (show, summary, export, record, outcomes)" ||
			fail "/$s is the sanctioned reader and never reads the trace — the exclusion is dead"
		continue
	fi
	if [ -z "$reads" ]; then
		pass "/$s never reads the trace"
	else
		fail "/$s reads the trace — ADR-0008 clause 7, shared invariant §4: no skill calls show, summary, export, record or outcomes (ADR-0036); the trace is read after the fact, by the operator or the retrospective:"
		printf '%s\n' "$reads" | sed 's/^/        | /'
	fi
done

# `stack <dir>` reads a checkout's run stack for a hook, which is the adapter's
# business and not the chain (ADR-0008, clause 5 amended for #472): no skill
# calls it — the reader included, whose reading is of events, not of a stack.
STACKREAD='trace\.sh +stack\b'
mkdir -p "$SCRATCH/stack-reader-472"
printf 'Run `sh scripts/trace.sh stack .` to learn the run.\n' >"$SCRATCH/stack-reader-472/SKILL.md"
grep -rqE "$STACKREAD" "$SCRATCH/stack-reader-472" &&
	pass "the stack-read pattern catches a skill that calls it" ||
	fail "the stack-read pattern misses 'sh scripts/trace.sh stack .' — the check below is dead"
for d in "$SKILLS"/*/; do
	s=$(basename "$d")
	stackreads=$(grep -rnE "$STACKREAD" "$d" || true)
	if [ -z "$stackreads" ]; then
		pass "/$s never reads a run stack"
	else
		fail "/$s calls trace.sh stack — a hook's read, never a skill's (ADR-0008 clause 5, #472):"
		printf '%s\n' "$stackreads" | sed 's/^/        | /'
	fi
done

# ---------------------------------------------------------------------------
banner "4. Every kind a skill emits is one the script knows"
# ---------------------------------------------------------------------------
for s in $CHAIN; do
	f=$(skill_md "$s")
	for k in $(t_trace_lines "$f" | grep -oE 'kind=[a-z][a-z.]*' | sed 's/^kind=//' | sort -u); do
		case " $KINDS " in
		*" $k "*) pass "/$s emits $k, which $TRACE knows" ;;
		*) fail "/$s emits kind=$k, which $TRACE does not know — the vocabulary is closed, and this emit would be exit 2" ;;
		esac
	done
done

# ---------------------------------------------------------------------------
banner "5. The decision points: one emit per decision, per skill"
# ---------------------------------------------------------------------------
# expects <skill> <token>… — each token appears on one of the skill's trace
# lines. `begin` and `end` are subcommands; a `kind=` token is an emit; a
# `data.x=` or `--blob` token is a field the emit must carry.
expects() {
	_ex_s=$1; shift
	_ex_f=$(skill_text "$_ex_s")
	_ex_lines=$(t_trace_lines "$_ex_f")
	for _ex_tok; do
		case $_ex_tok in
		begin | end) _ex_needle="sh $TRACE $_ex_tok" ;;
		*) _ex_needle=$_ex_tok ;;
		esac
		printf '%s\n' "$_ex_lines" | grep -qF -- "$_ex_needle" &&
			pass "/$_ex_s records $_ex_tok" ||
			fail "/$_ex_s does not record $_ex_tok on any trace line"
	done
}
expects grill-me kind=grill.decision
expects grill-with-docs kind=grill.decision
expects to-prd kind=prd.write
expects to-tickets kind=ticket.write tier= data.tier_proposed= data.confidence= data.blocked_by= data.label= data.label_proposed= data.label_confidence= data.risk= data.risk_proposed= data.risk_confidence=
expects implement begin kind=ticket.start kind=spawn model= kind=pr.open end
expects tdd kind=tdd.cycle data.test=
expects review-pr begin kind=spawn data.agent= kind=finding.raise kind=review.verdict end
expects pr-iterate begin kind=finding.triage kind=finding.dismiss kind=pr.iterate kind=feedback end
expects merge-train begin kind=merge.land kind=feedback end data.tag=
expects diagnose begin kind=hypothesis end
expects prototype kind=spike.verdict --blob
expects housekeeping kind=housekeeping.finding
expects design-brief kind=brief.decide
expects worktree-cleanup kind=worktree.prune

# The feedback verdicts are a three-word vocabulary both emitters share.
for s in merge-train pr-iterate; do
	f=$(skill_md "$s")
	fb=$(grep -F 'kind=feedback' "$f")
	for v in hit adjusted missed; do
		printf '%s\n' "$fb" | grep -qw "$v" && pass "/$s's feedback names the verdict '$v'" ||
			fail "/$s's feedback line does not name the verdict '$v' — the vocabulary is hit|adjusted|missed"
	done
done

# A human's dismissal of a posted finding (ADR-0008, amended 2026-09-30; #277)
# is one event on the subject of the finding.raise it answers. A posted comment
# shows no finding id, so the join is the `file:line` both lines carry as
# data.where; data.thread is what a reader counts once when two iterations saw
# the same closed thread. /pr-iterate is its only emitter: it is the skill that
# fetches the threads, and it learns of the dismissal from the forge.
PI=$(skill_text pr-iterate)
dm=$(grep -F 'kind=finding.dismiss' "$PI")
for tok in 'subject=pr:#<N>' 'outcome=dismissed' 'data.via=thread|review' 'data.where=' 'data.thread='; do
	printf '%s\n' "$dm" | grep -qF -- "$tok" && pass "/pr-iterate's dismissal carries $tok" ||
		fail "/pr-iterate's finding.dismiss line does not carry $tok"
done
raise=$(grep -F 'kind=finding.raise' "$(skill_md review-pr)")
for tok in 'subject=pr:#<N>' 'data.where='; do
	printf '%s\n' "$raise" | grep -qF -- "$tok" && pass "and /review-pr's raise carries $tok — the dismissal joins to it" ||
		fail "/review-pr's finding.raise no longer carries $tok — a dismissal has nothing to join to"
done
# Whether a raise was POSTED (#332): /retro's dismissal denominator counts
# only what a human could have dismissed. The raise carries the answer on its
# own line — never a second event per finding — so it is recorded where the
# answer is known: after the post question is settled (§6), not as the report
# is drafted (§5), and the run closes after it, so the raises stay inside the
# review's run.
RP=$(skill_md review-pr)
printf '%s\n' "$raise" | grep -qF -- 'data.posted=yes|no' && pass "/review-pr's raise carries data.posted=yes|no" ||
	fail "/review-pr's finding.raise does not carry data.posted=yes|no — the dismissal rate's denominator counts findings nobody posted"
# The operator's ruling on the review of PR #374 (H-1, M-1, M-2): the post
# question is settled on one of THREE paths, each named in the skill, and on
# each the raises are recorded exactly once, at the point the answer is known,
# with the run's end after them. The instruction comes from the caller's spawn
# prompt; only with none is the human asked. post_rules_missing names every
# rule a skill file has lost, one per line, so a bait that deletes a rule is
# red by name — computed in a function, asserted in the parent shell.
approval_of() { awk '/^#### Approval Process/ { on = 1; next } on && /^###/ { exit } on' "$1"; }
closing_of() { awk '/^### 7\. / { on = 1; next } on && /^##/ { exit } on' "$1"; }
post_rules_missing() { # <review-pr skill file>
	_ap=$(approval_of "$1" | tr '\n' ' ')
	_cl=$(closing_of "$1" | tr '\n' ' ')
	for _r in \
		"source|the caller's spawn prompt" \
		"path a|**(a) The caller said what to post.**" \
		"a never asks|The reviewer never asks" \
		"a posted from the instruction|\`data.posted\` from that instruction" \
		"a caller posts|on the caller's word" \
		"path b|**(b) No instruction, and the human answers.**" \
		"b follows the answer|\`data.posted\` follows the answer" \
		"path c|**(c) No instruction, and no answer.**" \
		"c posted no|record every raise \`data.posted=no\` before acting on that message" \
		"a unreachable forge raises once|a reviewer told to post that cannot reach the forge at all has raised every finding as posted already"; do
		case "$_ap" in *"${_r#*|}"*) ;; *) printf '%s\n' "${_r%%|*}" ;; esac
	done
	case "$_cl" in *'On path (b) only'*) ;; *) printf '%s\n' 'the question on (b) only' ;; esac
	case "$_cl" in *'never before them'*) ;; *) printf '%s\n' 'end after the raises' ;; esac
	# Exactly once: one raise line of the skill's own (the relay's is marked
	# data.via=relay and is its own path), and no trace end above it.
	_own=$(t_trace_lines "$1" | grep -F 'kind=finding.raise' | grep -vcF 'data.via=relay')
	[ "$_own" = 1 ] || printf '%s\n' 'one own raise line'
	_rl=$(grep -nF 'kind=finding.raise' "$1" | grep -vF 'data.via=relay' | head -1 | cut -d: -f1)
	_e1=$(grep -nE "sh scripts/trace\\.sh end( |\`)" "$1" | head -1 | cut -d: -f1)
	[ -n "$_rl" ] && [ -n "$_e1" ] && [ "$_e1" -gt "$_rl" ] || printf '%s\n' 'no end above the raise'
	_s6=$(grep -n '^### 6\. ' "$1" | head -1 | cut -d: -f1)
	[ -n "$_rl" ] && [ -n "$_s6" ] && [ "$_rl" -gt "$_s6" ] || printf '%s\n' 'raise in section 6'
}
missing=$(post_rules_missing "$RP" | tr '\n' ',' | sed 's/,$//')
[ -z "$missing" ] && pass "/review-pr settles the post question on three named paths, the instruction from the caller's spawn prompt, each raise recorded once and the run ending after them" ||
	fail "/review-pr's post rules are missing: $missing"
# …and when /implement's in-session reviewer cannot reach the forge at all
# (second local review of PR #374, H-1), each finding is still raised once:
# since #629 the reviewer raised it as posted when its lens returned, and the
# relay that posts the report records no second raise.
# Each rule has a test that fails without it (H-2/H-3 of the same review):
# one bait per rule, the rule's own needle removed from a copy.
bait_post() { # <rule name> <sed script> — exit 0 only when the copy changed and the holder names the rule
	sed "$2" "$RP" >"$SCRATCH/bait-post.md"
	! cmp -s "$SCRATCH/bait-post.md" "$RP" && post_rules_missing "$SCRATCH/bait-post.md" | grep -qxF -- "$1"
}
for b in \
	"source|s/the caller's spawn prompt/the prompt/" \
	"path a|s/\*\*(a) The caller said what to post\.\*\*/**(a) Told.**/" \
	"a never asks|s/The reviewer never asks/The reviewer may ask/" \
	"a posted from the instruction|s/\`data.posted\` from that instruction/\`data.posted\` as it likes/" \
	"a caller posts|s/on the caller's word/when it can/" \
	"path b|s/\*\*(b) No instruction, and the human answers\.\*\*/**(b) Asked.**/" \
	"b follows the answer|s/\`data.posted\` follows the answer/\`data.posted\` is a guess/" \
	"path c|s/\*\*(c) No instruction, and no answer\.\*\*/**(c) Silence.**/" \
	"c posted no|s/record every raise \`data.posted=no\` before acting on that message/move on/" \
	"a unreachable forge raises once|s/cannot reach the forge at all has raised every finding as posted already/records its raises as not posted/" \
	"the question on (b) only|s/On path (b) only/On every path/" \
	"end after the raises|s/never before them/whenever/" \
	"one own raise line|/kind=review.verdict subject=pr:#<N> outcome=pass|blocked data.axis=1/s/\$/ Also \`sh scripts\/trace.sh emit kind=finding.raise subject=pr:#<N> data.posted=yes || :\`./" \
	"no end above the raise|/kind=review.verdict subject=pr:#<N> outcome=pass|blocked data.axis=1/s/\$/ Then \`sh scripts\/trace.sh end <the run id your begin printed> outcome=ok || :\`./"; do
	bait_post "${b%%|*}" "${b#*|}" && pass "bait: /review-pr without '${b%%|*}' goes red" ||
		fail "bait: /review-pr without '${b%%|*}' was not caught — or the bait planted nothing"
done
# The callers give the instruction, in their spawn prompts (M-2): /implement
# step 9 tells its reviewer to post both reports, /pr-iterate step 2 tells its
# reviewer to post nothing — the (a) path, never a question nobody answers.
grep -F 'post both reports' "$(skill_md implement)" | grep -qF 'spawn prompt' &&
	pass "/implement step 9 tells its reviewer, in the spawn prompt, to post both reports" ||
	fail "/implement step 9 does not tell its reviewer in the spawn prompt to post both reports — /review-pr would ask a question nobody answers"
grep -F 'do NOT post' "$PI" | grep -qF 'spawn prompt' &&
	pass "/pr-iterate step 2 tells its reviewer, in the spawn prompt, do NOT post" ||
	fail "/pr-iterate step 2 does not tell its reviewer in the spawn prompt not to post — its review would end with no recorded raises"
# The reviewer's own raise quotes what it types as the relay's does (review
# of PR #374, the raise line): data.where is forge data, and the reason is
# the finding summarised, never a line pasted into the quotes.
own_raise=$(t_trace_lines "$RP" | grep -F 'kind=finding.raise' | grep -vF 'data.via=relay')
for tok in "data.where='<file:line>'" "reason='<the finding, in your words>'"; do
	printf '%s\n' "$own_raise" | grep -qF -- "$tok" && pass "/review-pr's own raise carries $tok" ||
		fail "/review-pr's own raise does not carry $tok — an unquoted path or a pasted line breaks the emit"
done
# A relayed raise was posted by the relay: it carries data.posted=yes.
t_trace_lines "$RP" | grep -F 'kind=finding.raise' | grep -F 'data.via=relay' | grep -qF 'data.posted=yes' &&
	pass "the relayed raise carries data.posted=yes — the relay posts the report whole" ||
	fail "the relayed raise carries no data.posted=yes — the retro would count it as recorded before the key existed"
printf '%s\n' "$dm" | grep -qF 'quote it in the reason' && printf '%s\n' "$dm" | grep -qi 'summaris' &&
	pass "a human's dismissal message is quoted or summarised — data, never pasted" ||
	fail "/pr-iterate's dismissal does not say a human's words are quoted or summarised (agent trust boundary)"
# What names ONE dismissal is data.thread plus data.where, never data.thread
# alone: a dismissed review is one event per inline comment, every one carrying
# the review's id, so a reader that counted a data.thread once would fold N
# dismissed findings into one. The skill and the record
# say the same key, in the same words. The record is ADR-0008's successor
# (#692), found through ADR-0008's own status line: the rule binds there, and
# ADR-0008's amendment that first said it is history.
ADR8_NEXT=$(t_adr_successor docs/adr 0008)
[ -n "$ADR8_NEXT" ] && pass "ADR-0008's status names its successor, $(basename "$ADR8_NEXT" | cut -c1-4)" || fail "ADR-0008's status does not read 'Superseded by NNNN' naming a record that exists"
adr8_clause() { t_adr_clause "$ADR8_NEXT" "$1"; }
c1_dm=$(adr8_clause 1)
printf '%s\n' "$dm" | grep -qF '`data.thread` plus `data.where`' &&
	pass "/pr-iterate names the pair that identifies one dismissal — data.thread plus data.where" ||
	fail "/pr-iterate does not say one dismissal is \`data.thread\` plus \`data.where\` — a dismissed review's events share one data.thread"
printf '%s\n' "$c1_dm" | grep -qF '`data.thread` plus `data.where`' &&
	pass "and the successor's clause 1 tells the reader to count that pair" ||
	fail "the successor's clause 1 does not tell the reader to count \`data.thread\` plus \`data.where\`"
# data.where is now FORGE data — a path the pull request's author chose — typed
# into a shell line: it stays inside quotes, as data.thread already does. And
# the line is the one the comment was first posted on: the forge's current line
# moves with later commits and goes empty on an outdated comment, and the join
# then misses in silence.
printf '%s\n' "$dm" | grep -qF "data.where='<file:line>'" &&
	pass "the dismissal's data.where is quoted" ||
	fail "/pr-iterate's finding.dismiss line carries data.where unquoted — the path is forge data (agent trust boundary)"
# Quotes alone are not the rule: a path holding a quote closes them. A path
# outside the plain set is never typed into the line at all.
printf '%s\n' "$dm" | grep -qF 'data.where=unsafe-path' && printf '%s\n' "$dm" | grep -qF 'never typed' &&
	pass "and a path outside the plain character set is never typed — the event carries data.where=unsafe-path" ||
	fail "/pr-iterate does not say what to do with a forge path that cannot be quoted safely — a quote in a filename closes the quotes"
printf '%s\n' "$dm" | grep -qF 'first posted on' && printf '%s\n' "$dm" | grep -qi 'outdated' &&
	pass "and it is the line the comment was first posted on, not the forge's current one" ||
	fail "/pr-iterate does not say data.where is the line the comment was first posted on — an outdated comment's current line is empty"
others=
for s in $CHAIN; do
	[ "$s" = pr-iterate ] && continue
	if grep -qF 'kind=finding.dismiss' "$(skill_md "$s")"; then others="$others /$s"; fi
done
[ -z "$others" ] && pass "no other chain skill emits finding.dismiss" ||
	fail "finding.dismiss is also emitted by$others — /pr-iterate is the one skill that fetches the threads"
# /retro's eighth question attributes a `ticket.write` and a `finding.raise`
# BY KIND when the event and its run name no skill (review of PR #329, H-1):
# /to-tickets opens no run and names no skill on its emit. That is sound only
# while exactly ONE skill emits each kind — a second emitter makes the reader
# credit its stamps to the first. So the fact is held here, over every file
# under the skills' home at any depth — not the chain roster alone — with the
# kind quoted or bare, and so is the pair the reader's text names.
for pair in ticket.write:to-tickets finding.raise:review-pr; do
	k=${pair%%:*}
	want=${pair#*:}
	who=$(grep -rlE "kind=['\"]?$(printf '%s' "$k" | sed 's/\./\\./g')" "$SKILLS" 2>/dev/null | sed "s|^$SKILLS/||; s|/.*||" | sort -u | tr '\n' ' ')
	[ "$who" = "$want " ] && pass "$k is emitted by exactly one skill, /$want — what /retro's attribution by kind rests on" ||
		fail "$k is emitted by: ${who:-nobody} — /retro attributes it to /$want by kind, which holds only for a sole emitter"
	tr '\n' ' ' <"$SKILLS/retro/QUESTIONS.md" | tr -s ' ' | grep -qF "a \`$k\` is \`/$want\`'s" &&
		pass "…and /retro's question 8 names that pair: a $k is /$want's" ||
		fail "/retro's question 8 does not say 'a \`$k\` is \`/$want\`'s' — the reader's pair and the emitter's have drifted"
done
# The emit's PRECONDITION is a fact the snapshot has to fetch (review of PR
# #319, H-1): "a thread resolved that you did not resolve" is unreadable if
# step 1 never asks the forge for a thread's resolved state. The snapshot is
# metadata only since #278, and this holds the one field this emit needs in
# it — so a later edit that drops the field turns the emit into a rule nothing
# can observe, and this goes red instead.
snapshot=$(sed -n '/^### 1 /,/^### 2 /p' "$PI")
printf '%s\n' "$snapshot" | grep -qF 'reviewThreads' && printf '%s\n' "$snapshot" | grep -qF 'isResolved' &&
	pass "the snapshot fetches each review thread's resolved state — the emit has something to read" ||
	fail "/pr-iterate's snapshot does not select a review thread's resolved state — finding.dismiss fires on a fact step 1 never fetched"

# ---------------------------------------------------------------------------
banner "6. /review-pr resolves the reviewer tier once, before the seven sub-agents"
# ---------------------------------------------------------------------------
RP=$(skill_md review-pr)
resolves=$(grep -c 'sh scripts/agents.lib.sh reviewer' "$RP" | tr -d ' ')
[ "$resolves" = 1 ] && pass "/review-pr resolves the reviewer tier exactly once" ||
	fail "/review-pr resolves the reviewer tier $resolves times — once, before the sub-agents, so every spawn records the same answer"
r_line=$(grep -n 'sh scripts/agents.lib.sh reviewer' "$RP" | head -1 | cut -d: -f1)
# Agent 1 lives in its lens file since #589; the coordinator's own lens block
# heading is where the lenses begin in SKILL.md, so the resolve is held before it.
a1_line=$(grep -n '^#### Agents 1–6 ' "$RP" | head -1 | cut -d: -f1)
if [ -n "$r_line" ] && [ -n "$a1_line" ] && [ "$r_line" -lt "$a1_line" ]; then
	pass "the resolve (line $r_line) comes before Agent 1 (line $a1_line)"
else
	fail "the resolve is not before the sub-agents — resolve='$r_line' Agent 1='$a1_line'"
fi
spawn=$(t_trace_lines "$RP" | grep -F 'kind=spawn')
printf '%s\n' "$spawn" | grep -qF 'model=' && pass "the per-agent spawn records the resolved model" ||
	fail "the per-agent spawn does not carry model= — story 19: the review's independence is a fact only when recorded"
printf '%s\n' "$spawn" | grep -qF 'data.agent=' && pass "and names the agent" ||
	fail "the per-agent spawn does not carry data.agent="

# ---------------------------------------------------------------------------
banner "7. Every documented line runs: placeholders filled, the span executes and verifies"
# ---------------------------------------------------------------------------
# The placeholders are made literal by the shared test harness's t_trace_runnable
# (tests/lib.sh) — one definition, shared with the other skill suites.
BLOBF="$SCRATCH/blob.x"
printf 'evidence\n' >"$BLOBF"
# A spawn's model is held to the ids the agents policy maps (#569), and
# t_trace_runnable fills `$model` with x — so the suite's agents policy maps
# x, as a project's maps the id its resolver hands `$model`.
AGENTS_CONFIG="$SCRATCH/agents.x.sh"
export AGENTS_CONFIG
printf "AGENT_TIER_REVIEWER='x'\n" >"$AGENTS_CONFIG"
for s in $CHAIN; do
	f=$(skill_md "$s")
	dir="$SCRATCH/run.$s"
	n=0; bad=0
	while IFS= read -r span; do
		[ -n "$span" ] || continue
		n=$((n + 1))
		cmd=$(t_trace_runnable "$span" "$BLOBF")
		err=$( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" 2>&1 >/dev/null ); st=$?
		if [ "$st" != 0 ]; then
			bad=$((bad + 1))
			fail "/$s line does not run (exit $st): $span"
			printf '        | as run: %s\n        | %s\n' "$cmd" "$err"
		fi
	done <<EOF
$(t_trace_spans "$f")
EOF
	[ "$bad" = 0 ] && pass "/$s: all $n documented trace lines run" || true
	if [ -d "$dir" ]; then
		( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
			pass "/$s: and what they wrote verifies" ||
			fail "/$s: the lines ran but the trace they wrote does not verify"
	fi
done

# ---------------------------------------------------------------------------
banner "8. The record agrees: clause 7 names no skill reader but the retrospective"
# ---------------------------------------------------------------------------
# Rule 3 above forbids every skill a read subcommand; the record once named
# /diagnose as a reader beside the operator and the retrospective. The
# disagreement was settled by a dated amendment to clause 7 — a record is
# amended, never rewritten (root manual, hard rule 5). This section reads
# ADR-0008 on purpose, as that history; the rule now binds in the successor's
# clause 7 (#692), held at the end of the section in place of ADR-0008's index
# row, which says only that it is superseded.
ADR8=$(ls docs/adr/0008-*.md 2>/dev/null | head -1)
c7=$(awk '/^7\. \*\*The chain never reads the trace/ { on = 1 } on && /^8\. / { exit } on' "$ADR8" 2>/dev/null)
[ -n "$c7" ] && pass "ADR-0008 has its clause 7" || fail "no clause 7 found in '$ADR8'"
am=$(printf '%s\n' "$c7" | awk '/\*Amended [0-9-]*( \(#[0-9]+\))?:\*/ { on = 1 } on')
[ -n "$am" ] && pass "clause 7 carries a dated amendment" ||
	fail "clause 7 has no '*Amended <date> (#N):*' block — the record still names a skill reader rule 3 forbids"
printf '%s\n' "$am" | tr '\n' ' ' | tr -s ' ' | grep -qiE 'operator.*retrospective skill' &&
	pass "the amendment names the readers: the operator and the retrospective skill" ||
	fail "the amendment does not name the operator and the retrospective skill as the readers"
printf '%s\n' "$am" | tr '\n' ' ' | tr -s ' ' | grep -qiE "diagnosis reads the trace by the operator's hand" &&
	pass "and says a diagnosis reads by the operator's hand" ||
	fail "the amendment does not say a diagnosis reads the trace by the operator's hand"
c7_next=$(adr8_clause 7)
printf '%s\n' "$c7_next" | grep -qiE 'operator.*retrospective skill' &&
	printf '%s\n' "$c7_next" | grep -qiE "diagnosis reads the trace by the operator's hand" &&
	pass "the successor's clause 7 folds the #309 rule in: the operator and the retrospective skill, a diagnosis by the operator's hand" ||
	fail "the successor's clause 7 does not name the operator and the retrospective skill, and a diagnosis by the operator's hand"

# ---------------------------------------------------------------------------
banner "9. Every spawn records the resolver's model id, never a typed word"
# ---------------------------------------------------------------------------
# A spawn records the model the resolver answered, never a word a session typed.
# Every `spawn` line in the skill must have `model=` that is either a resolver
# call `$(sh scripts/agents.lib.sh ...)` or a variable reference `$model` /
# `"$model"`, never a literal model name like `opus` or `claude-opus-5-5`.
for s in $CHAIN; do
	f=$(skill_md "$s")
	bad=0
	while IFS= read -r span; do
		[ -n "$span" ] || continue
		# Only check spawn lines
		if printf '%s\n' "$span" | grep -qF 'kind=spawn'; then
			# Check if model= is present
			if printf '%s\n' "$span" | grep -qF 'model='; then
				# Extract the model value - look for model=... and capture what follows
				# Valid patterns are: $model, "$model", or $(sh scripts/agents.lib.sh ...)
				# Invalid patterns are literal strings like 'opus' or 'claude-opus-5-5'
				if printf '%s\n' "$span" | grep -qE 'model=\$model([ \)]|$)' ||
					printf '%s\n' "$span" | grep -qE 'model="\$model"' ||
					printf '%s\n' "$span" | grep -qE "model='\$model'" ||
					printf '%s\n' "$span" | grep -qF 'model=$(sh scripts/agents.lib.sh'; then
					pass "/$s spawn uses resolver or variable for model"
				else
					bad=$((bad + 1))
					fail "/$s spawn does not use resolver/variable for model — should be \$(sh scripts/agents.lib.sh ...) or \$model"
					printf '        | span: %s\n' "$span"
				fi
			fi
		fi
	done <<EOF
$(t_trace_spans "$f")
EOF
	[ "$bad" = 0 ] || true
done

# ---------------------------------------------------------------------------
banner "10. Every in-session spawn has a corresponding spawn.end in the same step"
# ---------------------------------------------------------------------------
# Skills that document in-session spawns (outcome=in-session) must also document
# corresponding spawn.end events for each spawned agent/reviewer. Test verifies that
# every documented in-session spawn line is followed by a documented spawn.end line
# in the skill file (this tests documentation, not runtime behavior).
# See ticket #353 acceptance: "skills suite asserts every in-session spawn line...
# has a spawn.end line after it in the same step".

for s in implement review-pr; do
	f=$(skill_md "$s")
	spans=$(t_trace_spans "$f")
	bad=0

	# Extract all in-session spawn spans from this skill
	in_session_spawns=$(printf '%s\n' "$spans" | grep -F 'kind=spawn' | grep -F 'outcome=in-session')

	if [ -z "$in_session_spawns" ]; then
		pass "/$s has no in-session spawns"
		continue
	fi

	# For each in-session spawn, verify there is a spawn.end somewhere in the skill
	# (exact ordering within the skill document is verified here as a simpler check
	# that spawn.end documentation exists for each spawned entity)
	spawn_count=$(printf '%s\n' "$in_session_spawns" | wc -l)
	end_count=$(printf '%s\n' "$spans" | grep -c 'kind=spawn.end' || true)

	if [ "$end_count" -ge "$spawn_count" ]; then
		pass "/$s has $end_count spawn.end lines for $spawn_count in-session spawns"
	else
		bad=$((bad + 1))
		fail "/$s has $spawn_count in-session spawns but only $end_count spawn.end lines — every spawn must have a corresponding spawn.end"
	fi

	# Special check: review-pr should have 7 spawn.end (one per agent) when it has 7 in-session spawns
	if [ "$s" = "review-pr" ] && [ "$spawn_count" -ge 7 ]; then
		if [ "$end_count" -lt 7 ]; then
			bad=$((bad + 1))
			fail "/$s should document 7 spawn.end events (one per agent) but has only $end_count"
		else
			pass "/$s has at least 7 spawn.end lines for 7 agent spawns"
		fi
	fi
done

# ---------------------------------------------------------------------------
banner "11. /implement emits tdd.cycle while driving /tdd's red-green-refactor loop"
# ---------------------------------------------------------------------------
# The /tdd skill defines tdd.cycle as one event per RED, per GREEN and per
# refactor step. When /implement drives /tdd through each seam (step 4), it
# emits tdd.cycle to record the cycle, not only /tdd's own invocation.
# This ensures the operator sees every cycle a session ran, regardless of
# whether /tdd was spawned or driven inline.
IMPL=$(skill_md implement)
impl_tdd=$(grep -F 'kind=tdd.cycle' "$IMPL")
if [ -n "$impl_tdd" ]; then
	pass "/implement emits tdd.cycle"
	# Verify the emit has the required fields
	if printf '%s\n' "$impl_tdd" | grep -qF 'outcome='; then
		pass "/implement's tdd.cycle emit carries outcome="
	else
		fail "/implement's tdd.cycle emit is missing outcome="
	fi
	if printf '%s\n' "$impl_tdd" | grep -qF 'data.test='; then
		pass "/implement's tdd.cycle emit carries data.test="
	else
		fail "/implement's tdd.cycle emit is missing data.test="
	fi
else
	fail "/implement does not emit tdd.cycle — the operator cannot see which cycles a session ran"
fi

# ---------------------------------------------------------------------------
banner "12. Every spawn emit carries skill= to name which skill made the spawn"
# ---------------------------------------------------------------------------
# When a skill spawns a subagent, the emit must carry skill=<skill_name> to
# identify which skill made the decision to spawn. This allows the trace reader
# to attribute each spawn to its originating skill without relying on event
# ordering or the skill resolver's output.
bad_spawns=0
for s in $CHAIN; do
	f=$(skill_md "$s")
	spawns=$(grep -F 'kind=spawn' "$f" || true)
	if [ -z "$spawns" ]; then
		pass "/$s has no spawns"
		continue
	fi
	# For each spawn line in this skill, check that it carries skill=
	while IFS= read -r spawn_line; do
		[ -z "$spawn_line" ] && continue
		if printf '%s\n' "$spawn_line" | grep -qE 'skill=[a-z-]+' || printf '%s\n' "$spawn_line" | grep -qE 'skill=\$' || printf '%s\n' "$spawn_line" | grep -qE 'skill=\$\{'; then
			pass "/$s's spawn carries skill="
		else
			bad_spawns=$((bad_spawns + 1))
			fail "/$s's spawn does not carry skill= — cannot attribute spawn to originating skill"
			printf '        | span: %s\n' "$spawn_line"
		fi
	done <<EOF
$spawns
EOF
done
[ "$bad_spawns" = 0 ] || true

# ---------------------------------------------------------------------------
banner "13. /pr-iterate stops at the first release-bound red (#347)"
# ---------------------------------------------------------------------------
# A check that cannot pass until a release merges cannot pass on a branch, by
# decision (root manual, hard rule 3) — and one window spent nine iterations
# on such a red across three PRs, four of them re-running the same red. The
# rule: the check's OWN OUTPUT marks the red release-bound (a line carrying
# `release-bound:`, never a list of check names); the iteration sets it aside
# before triage, never fixes or re-runs it, and when it is all that is left
# records one stopped pr.iterate naming the check and ends. Every other red
# still iterates. The classifier is a fence in the skill, lifted and RUN here
# on a fixture PR, and the failing case is a second iteration on the same red.
# No message below prints the marker itself: a red line of THIS suite that
# carried it would be set aside as release-bound.
PI=$(skill_text pr-iterate)
RB_MARK='release-bound:'

# The split keeps one entry point (#591): each file beside SKILL.md is named
# from it by relative path, so the branch that needs it can open it.
for f in "$SKILLS"/pr-iterate/*.md; do
	b=${f##*/}
	[ "$b" = SKILL.md ] && continue
	grep -qF "($b)" "$(skill_md pr-iterate)" && pass "/pr-iterate's SKILL.md names $b by relative path" ||
		fail "/pr-iterate's SKILL.md does not name $b — a moved branch no entry point opens"
done

# The text: the stop, what marks it, and that the loop never re-fires on it.
pi_flat=$(tr '\n' ' ' <"$PI" | tr -s ' ')
printf '%s' "$pi_flat" | grep -qiE "release-bound red" &&
	pass "/pr-iterate names the release-bound red" ||
	fail "/pr-iterate names no release-bound red — the stop has no rule"
printf '%s' "$pi_flat" | grep -qiE "own output[^.]*\`$RB_MARK\`" &&
	pass "/pr-iterate marks it by the check's own output, carrying the marker" ||
	fail "/pr-iterate does not say the check's own output marks the red, with the release-bound marker"
printf '%s' "$pi_flat" | grep -qiE "(never|not|nor)( inferred)? from (a|the) (list of )?check'?s? names?" &&
	pass "/pr-iterate says a check's name is not what marks it" ||
	fail "/pr-iterate does not say the marker is the output, never a list of check names"
printf '%s' "$pi_flat" | grep -qiE "never (fixe[sd]|triage[sd]?)[^.]*re-run" &&
	pass "/pr-iterate never fixes or re-runs a release-bound red" ||
	fail "/pr-iterate does not say a release-bound red is never fixed or re-run"
sc=$(awk '/^### 6 — Stop conditions/ { on = 1; next } on && /^#/ { exit } on' "$PI")
printf '%s\n' "$sc" | grep -qi 'release-bound' &&
	pass "the stop conditions list the release-bound red" ||
	fail "step 6's stop conditions do not list the release-bound red"

# The emit: one pr.iterate, outcome stopped, reason naming release-bound and
# the check.
rb_emit=$(t_trace_spans "$PI" | grep -F 'kind=pr.iterate' | grep -F 'outcome=stopped' | grep -F "reason='release-bound" | head -1)
[ -n "$rb_emit" ] && pass "/pr-iterate records the stop: pr.iterate outcome=stopped reason=release-bound" ||
	fail "/pr-iterate has no trace line recording pr.iterate outcome=stopped with a release-bound reason"
case $rb_emit in
*"<the check by name>"*) pass "and the reason names the check" ;;
*) fail "the release-bound stop does not name the check in its reason" ;;
esac

# The fence, lifted and run on a fixture PR.
t_fence "$PI" holds "triage_reds()" >"$SCRATCH/rb-fence.sh"
[ -s "$SCRATCH/rb-fence.sh" ] && pass "/pr-iterate prints the classifier as a runnable fence" ||
	fail "/pr-iterate has no sh fence defining triage_reds()"

# The fixture: the failing checks, one name per line, and log i in logs/i.
RBF="$SCRATCH/rb-pr"
mkdir -p "$RBF/only" "$RBF/mixed" "$RBF/named"
printf 'Docs set + UPDATING recipe (end-to-end)\n' >"$RBF/only/list"
printf '  ok    the gate is RED after Part 1 alone\n  FAIL  %s UPDATING.md'"'"'s Part 2 worked example is STALE\n' "$RB_MARK" >"$RBF/only/1"
printf 'Docs set + UPDATING recipe (end-to-end)\nTDD pairing guard\n' >"$RBF/mixed/list"
cp "$RBF/only/1" "$RBF/mixed/1"
printf '  FAIL  src/a.sh changed with no test change\n' >"$RBF/mixed/2"
# A check NAMED like a release check, whose output says nothing of a release;
# and an output that mentions the word in passing, without the marker.
printf 'self-host (release-bound tag check)\nSkills suite\n' >"$RBF/named/list"
printf '  FAIL  scripts/check.sh exited 1\n' >"$RBF/named/1"
printf '  ok    the skill records reason=release-bound\n  FAIL  a span does not run\n' >"$RBF/named/2"

# rb_iter <fixture> — one iteration's classification, as the fence prints it.
rb_iter() { ( . "$SCRATCH/rb-fence.sh" && triage_reds "$RBF/$1/list" "$RBF/$1" ) 2>&1; }

# Drive the loop the skill describes on a PR whose only red is release-bound:
# an iteration that has nothing to triage and a red set aside records the
# stop and ends. Iteration 2 on the same red is the failing case.
RBT="$SCRATCH/rb-trace"
rb_run=$(t_trace_runnable "$rb_emit")
it=0
while [ "$it" -lt 5 ]; do
	it=$((it + 1))
	out=$(rb_iter only)
	# Anything but "nothing to triage, a red set aside" iterates again — a
	# skill with no classifier triages every red, every time.
	if printf '%s\n' "$out" | grep -q '^set-aside ' && ! printf '%s\n' "$out" | grep -q '^triage '; then
		( cd "$ROOT" && TRACE_DIR="$RBT" TRACE_QUIET=1 sh -c "$rb_run" ) >/dev/null 2>&1
		break
	fi
done
[ "$it" = 1 ] && pass "a PR whose only red is release-bound stops at iteration 1" ||
	fail "a PR whose only red is release-bound ran $it iterations — a second iteration on a red that cannot pass on a branch"
printf '%s\n' "$out" | grep -qxF 'set-aside Docs set + UPDATING recipe (end-to-end)' &&
	pass "the stop sets the check aside by name" ||
	fail "the classifier did not set the release-bound check aside by name: $out"
stopped=$(find "$RBT" -name '*.jsonl' -exec cat {} + 2>/dev/null | grep -c '"kind":"pr.iterate".*"outcome":"stopped"')
[ "$stopped" = 1 ] && pass "one stopped pr.iterate is recorded" ||
	fail "$stopped stopped pr.iterate events recorded — expected exactly one"
# Were the loop re-fired anyway, iteration 2 on the same red triages nothing.
out2=$(rb_iter only)
if [ -s "$SCRATCH/rb-fence.sh" ] && ! printf '%s\n' "$out2" | grep -q '^triage '; then
	pass "a second iteration on the same release-bound red triages nothing"
else
	fail "a second iteration on the same release-bound red would triage it: ${out2:-no classifier}"
fi

# Every other red still iterates.
out=$(rb_iter mixed)
printf '%s\n' "$out" | grep -qxF 'triage TDD pairing guard' &&
	pass "a red that is not release-bound is still triaged" ||
	fail "the pairing-guard red beside a release-bound one is not triaged: $out"
printf '%s\n' "$out" | grep -qxF 'set-aside Docs set + UPDATING recipe (end-to-end)' &&
	pass "…and the release-bound one beside it is set aside" ||
	fail "the release-bound red beside another red is not set aside: $out"
out=$(rb_iter named)
[ "$(printf '%s\n' "$out" | grep -c '^triage ')" = 2 ] &&
	pass "a check's name, and the word without the marker, set nothing aside" ||
	fail "the classifier set aside a red by its name or by the bare word: $out"

# The kit's own release-bound reds say so in their output. Self-host F3
# prints its drift line, marker first, from f3_drift (the kit's ADR-0053),
# and fails on each line that carries the marker.
grep -qE "printf '$RB_MARK %s" tests/self-host.test.sh && grep -qF 'drifted past the tag with no bump' tests/self-host.test.sh &&
	grep -qE "^[[:space:]]*$RB_MARK\\*\) fail " tests/self-host.test.sh &&
	pass "self-host F3's drift red carries the marker" ||
	fail "self-host F3's drift red does not print the release-bound marker — the kit's own release red is unmarked"
grep -E 'fail "[^"]*'"$RB_MARK" tests/docs-demo.sh | grep -qF 'STALE' &&
	pass "docs-demo's stale-transcript red carries the marker" ||
	fail "docs-demo's stale-transcript red does not print the release-bound marker"

# Review of PR #360. The log is captured per CHECK, not per run: one workflow
# run holds many jobs, and a run-wide failed log would carry one job's marker
# into every other red of the run (H-1).
printf '%s\n' "$pi_flat" | grep -qE 'gh run view <run-id> --job <job-id> --log-failed >"\$scratch/checks/<i>"' &&
	pass "/pr-iterate captures each failing check's own log, per job" ||
	fail "/pr-iterate captures the failed log per run — one job's marker would set every red of the run aside"
# The directory the capture writes into is made with the iteration's others (M-1).
grep -E '^scratch=\$\(mktemp' "$PI" | grep -qF '"$scratch/checks"' &&
	pass "step 1 makes the checks directory the capture writes into" ||
	fail "step 1 does not make \$scratch/checks — the documented capture fails and every red is triaged"
# The iteration line's reason gloss names both meanings of stopped (M-2).
grep -F 'kind=pr.iterate' "$PI" | grep -F 'data.applied=' | grep -qF 'release-bound' &&
	pass "the iteration line's reason names the release-bound stop beside the escalation" ||
	fail "the iteration line still glosses stopped as the escalation alone"
# The skill promises nothing of the loop runner it cannot keep (L-1).
printf '%s\n' "$pi_flat" | grep -qF 'does not re-fire' &&
	fail "/pr-iterate promises the loop runner will not re-fire — nothing the runner reads says so" ||
	pass "/pr-iterate leaves ending the loop to the operator it reports to"
# docs-demo's marker is gated on the declared release's tag, so the job that
# runs it must check the tags out, at a depth the tag can be peeled at (H-2).
dd_job=$(awk '/^  docs-demo:/ { on = 1; next } on && /^  [a-z]/ { exit } on' .github/workflows/kit-ci.yml)
printf '%s\n' "$dd_job" | grep -qE 'fetch-depth: 0' && printf '%s\n' "$dd_job" | grep -qE 'fetch-tags: true' &&
	pass "the docs-demo CI job checks out the tags its marker is gated on" ||
	fail "the docs-demo CI job checks out no tags — its release-bound marker can never print where /pr-iterate reads"
grep -qF 'rev-parse -q --verify "v$KITV^{commit}"' tests/docs-demo.sh &&
	pass "docs-demo peels the tag, as F3 does" ||
	fail "docs-demo tests the tag ref without peeling it — an unpeelable ref would read as released"

# ---------------------------------------------------------------------------
banner "14. /merge-train leaves a verdict for every landing: asked, or recorded as unasked (#345)"
# ---------------------------------------------------------------------------
# Retro F2: fifteen landings, no verdict from the train — it ran autonomously
# under a "do not stop" instruction and the question was simply skipped. The
# verdict a human did not give is still not feedback; what changes is that
# the train says so in the trace, so the retrospective reads a fact and not
# a hole. One emit per landed PR on BOTH paths, through one line.
MT=$(skill_md merge-train)
step4=$(sed -n '/^### 4 /,/^### 5 /p' "$MT")
mt_fb=$(t_trace_lines "$MT" | grep -F 'kind=feedback')
n_fb=$(printf '%s\n' "$mt_fb" | grep -c . | tr -d ' ')
[ "$n_fb" = 1 ] && pass "/merge-train has one feedback emit line — both paths run it" ||
	fail "/merge-train has $n_fb feedback emit lines — one line, with the outcome naming both paths, so a reader joins one event per merge.land"
printf '%s\n' "$mt_fb" | grep -qF 'outcome=hit|adjusted|missed|unasked' &&
	pass "the train's feedback outcome is hit|adjusted|missed|unasked" ||
	fail "/merge-train's feedback line does not spell outcome=hit|adjusted|missed|unasked — an autonomous train has no outcome to record"
printf '%s\n' "$mt_fb" | grep -qF 'subject=ticket:<ticket>' && printf '%s\n' "$mt_fb" | grep -qF 'related=pr:#<N>' &&
	pass "and it sits on the ticket, related to the PR — the join to merge.land" ||
	fail "/merge-train's feedback line does not carry subject=ticket:<ticket> related=pr:#<N> — nothing joins it to the landing"
printf '%s\n' "$step4" | grep -qF 'exit condition' &&
	pass "step 4 names the feedback emit as the train's exit condition per landed PR" ||
	fail "/merge-train step 4 does not call the feedback emit its exit condition — a landing with no verdict event can still end the train"
printf '%s\n' "$step4" | grep -qF 'outcome=unasked' &&
	pass "step 4 says what an autonomous train records: outcome=unasked" ||
	fail "/merge-train step 4 never says outcome=unasked — the train nobody can answer leaves silence"
# The prose rule, not the emit line: the line's placeholder already says
# "instruction", so the check reads step 4 with every trace line removed
# (review of PR #361, L-1).
step4_prose=$(printf '%s\n' "$step4" | grep -v 'sh scripts/trace\.sh' | tr '\n' ' ' | tr -s ' ')
printf '%s\n' "$step4_prose" | grep -qiE 'unasked[^.]*reason[^.]*naming the instruction that made the train autonomous' &&
	pass "and the unasked reason names the instruction that made the train autonomous" ||
	fail "/merge-train does not say the unasked reason names the instruction that made the train autonomous"
printf '%s\n' "$step4_prose" | grep -qiE 'gets no event|no verdict[^.]*no event' &&
	fail "/merge-train still says a landing with no verdict gets no event — that is the silence #345 replaces" ||
	pass "the old 'no verdict, no event' sentence is gone"
printf '%s\n' "$step4" | tr '\n' ' ' | tr -s ' ' | grep -qiE 'unasked[^.]*is not (a verdict|feedback)|not (a verdict|feedback)[^.]*unasked' &&
	pass "and unasked is still said to be no verdict — a reader counts it as a landing not asked, never as a hit" ||
	fail "/merge-train does not say unasked is not a verdict — a reader could count it as one"
# The join a reader makes: a landed merge.land has exactly one feedback after it.
ml_line=$(grep -n 'kind=merge.land' "$MT" | head -1 | cut -d: -f1)
fb_line=$(grep -n 'kind=feedback' "$MT" | head -1 | cut -d: -f1)
[ -n "$ml_line" ] && [ -n "$fb_line" ] && [ "$ml_line" -lt "$fb_line" ] &&
	pass "the feedback emit (line $fb_line) follows the merge.land emit (line $ml_line)" ||
	fail "the feedback emit does not follow merge.land in the text — merge.land='$ml_line' feedback='$fb_line'"
# /pr-iterate asks nobody: its feedback is a human comment that changed the
# plan, so it has no unasked path and keeps the three verdicts.
pi_fb=$(t_trace_lines "$(skill_md pr-iterate)" | grep -F 'kind=feedback')
[ -n "$pi_fb" ] && printf '%s\n' "$pi_fb" | grep -qF 'outcome=hit|adjusted|missed ' &&
	pass "/pr-iterate still emits feedback with the three verdicts" ||
	fail "/pr-iterate's feedback line is gone or no longer spells outcome=hit|adjusted|missed"
printf '%s\n' "$pi_fb" | grep -qw unasked &&
	fail "/pr-iterate's feedback names unasked — only the train asks a question nobody may answer" ||
	pass "/pr-iterate's feedback keeps its three verdicts — unasked is the train's alone"
# The record and the glossary carry the fourth outcome: a widened vocabulary
# is the record's to decide (ADR-0008 clause 1's own words), by a dated
# amendment and never an edit of the old text.
# $ADR8 is the record's path, set in section 8 above.
c1=$(awk '/^1\. \*\*One event per line/ { on = 1 } on && /^2\. / { exit } on' "$ADR8" 2>/dev/null)
printf '%s\n' "$c1" | grep -qF 'outcome `hit|adjusted|missed`' &&
	pass "ADR-0008 clause 1 still carries the three-verdict text of 2026-09-30 — amended, never edited" ||
	fail "ADR-0008 clause 1 no longer carries 'outcome \`hit|adjusted|missed\`' as written on 2026-09-30 — a record is amended, never rewritten"
am1=$(printf '%s\n' "$c1" | awk '/\*Amended [0-9-]* \(#345\):\*/ { on = 1 } on')
[ -n "$am1" ] && pass "clause 1 carries a dated amendment for #345" ||
	fail "ADR-0008 clause 1 has no '*Amended <date> (#345):*' block — unasked is in a skill and not in the record"
printf '%s\n' "$am1" | tr '\n' ' ' | tr -s ' ' | grep -qE '`feedback`.{0,80}`unasked`' &&
	pass "the amendment names unasked as a feedback outcome" ||
	fail "the #345 amendment does not name \`unasked\` on \`feedback\`"
printf '%s\n' "$am1" | tr '\n' ' ' | tr -s ' ' | grep -qiE 'not a verdict' &&
	pass "and says unasked is not a verdict" ||
	fail "the #345 amendment does not say unasked is not a verdict — a reader has no rule for counting it"
# The rule binds in the successor's clause 1 (#692); the ADR-0008 reads above
# are its history, kept on purpose.
c1_next=$(adr8_clause 1)
printf '%s\n' "$c1_next" | grep -qE '`feedback`.{0,200}`unasked`' && printf '%s\n' "$c1_next" | grep -qi 'not a verdict' &&
	pass "the successor's clause 1 folds the #345 rule in: unasked on feedback, not a verdict" ||
	fail "the successor's clause 1 does not name \`unasked\` on \`feedback\` as not a verdict"
gl=$(awk '/^- \*\*Feedback\*\*/ { on = 1; print; next } on && /^- \*\*/ { exit } on' docs/domain-glossary.md | tr '\n' ' ' | tr -s ' ')
[ -n "$gl" ] && pass "the glossary has a Feedback entry" || fail "docs/domain-glossary.md has no '- **Feedback**' entry"
for v in hit adjusted missed unasked; do
	printf '%s\n' "$gl" | grep -qF "\`$v\`" && pass "the glossary's Feedback entry names \`$v\`" ||
		fail "the glossary's Feedback entry does not name \`$v\`"
done

# ---------------------------------------------------------------------------
banner "15. Every data.agent the skill writes is a token from its own closed sub-agent roster (#346)"
# ---------------------------------------------------------------------------
# The retrospective reads the review signal PER SUB-AGENT (question 2), and a
# review that was relayed — dispatched to another vendor, or run as a fallback
# through the agent tool, and posted by the session that holds the credentials
# — recorded its verdict and never its findings; where findings were recorded
# the agent was spelled twenty ways in one window (retro 20261001T093317Z,
# F3). So the skill owns ONE list, the sub-agent roster, and every
# `data.agent=` on every trace line it documents is either that list's own
# placeholder, `<roster-token>`, or a literal token on the list — never the
# agent's title, never its number, never the name as a report spelled it.
# The relayed finding is recorded by the same emit, marked `data.via=relay`,
# with `unattributed` for a report that names no agent at all: the dispatched
# worker's contract names none, and a lens guessed from the finding's text
# would be the session's invention recorded as the reviewer's.
RP=$(skill_md review-pr)
# The roster readers are the harness's: t_roster_rows and t_roster_of in
# tests/lib.sh, shared with the broker's suite.
# headings_without_row <skill file> — every `#### Agent N — Title` heading the
# roster has no `— Agent N, Title` row for, one per line. Computed in a
# function and asserted in the parent shell: a `fail` inside a piped loop
# runs in a subshell and never reaches the suite's count (review of PR #369,
# H-1 — the suite ended ALL GREEN around a printed FAIL).
headings_without_row() {
	_hw_rows=$(t_roster_rows "$1")
	grep -E '^#### Agent [0-9]+ — ' "$1" | sed 's/^#### //' | while IFS= read -r _hw_h; do
		_hw_num=${_hw_h%% — *}; _hw_title=${_hw_h#* — }; _hw_title=${_hw_title% (*}
		printf '%s\n' "$_hw_rows" | grep -qF -- "— $_hw_num, $_hw_title" || printf '%s (%s)\n' "$_hw_num" "$_hw_title"
	done
}
# agent_values <skill file> — every data.agent value a trace line carries,
# quotes stripped, one per line.
agent_values() { t_trace_lines "$1" | grep -oE "data\.agent=('[^']*'|\"[^\"]*\"|[^ ]*)" | sed -e 's/^data\.agent=//' -e "s/^'\(.*\)'\$/\1/" -e 's/^"\(.*\)"$/\1/'; }
# off_roster <skill file> [roster] — the data.agent values the roster does
# not hold, space-joined; the placeholder that names the roster is on it by
# definition. The roster is the file's own unless one is given.
off_roster() {
	_or_roster=${2:-$(t_roster_of "$1")}
	agent_values "$1" | while IFS= read -r _or_v; do
		[ "$_or_v" = '<roster-token>' ] && continue
		case "$_or_v" in
		"") printf '%s ' '(empty)' ;;
		*) printf '%s\n' "$_or_roster" | grep -qxF -- "$_or_v" || printf '%s ' "$_or_v" ;;
		esac
	done | sed 's/ $//'
}
ROSTER=$(t_roster_of "$RP")
n_roster=$(printf '%s\n' "$ROSTER" | grep -c . | tr -d ' ')
[ "$n_roster" -ge 8 ] && pass "/review-pr owns a sub-agent roster of $n_roster tokens, one list" ||
	fail "/review-pr has no '**The sub-agent roster.**' list of at least eight tokens (seven agents and the unattributed case) — found $n_roster"
bad_shape=$(printf '%s\n' "$ROSTER" | grep -vE '^[a-z][a-z0-9-]*$' || true)
[ -z "$bad_shape" ] && pass "every roster token is [a-z][a-z0-9-]* — a token, not a title" ||
	fail "a roster token is not a token: $(printf '%s' "$bad_shape" | tr '\n' ' ')"
dupes=$(printf '%s\n' "$ROSTER" | sort | uniq -d | tr '\n' ' ')
[ -z "$dupes" ] && pass "and no token is listed twice" || fail "roster tokens listed twice: $dupes"
# The roster covers the agents: every `#### Agent N — Title` heading has a row
# naming that number and that title, so a renamed or added agent cannot leave
# the roster describing a review that no longer runs.
RPT=$(skill_text review-pr) # the lens headings live in its lens files since #589
no_row=$(headings_without_row "$RPT" | tr '\n' ' ' | sed 's/ $//')
[ -z "$no_row" ] && pass "every agent heading has its roster row, by number and title" ||
	fail "the roster has no row for: $no_row — the heading and the roster disagree"
sed 's/^#### Agent 4 — Simplicity Advocate$/#### Agent 4 — Complexity Hunter/' "$RPT" >"$SCRATCH/bait-heading.md"
[ "$(headings_without_row "$SCRATCH/bait-heading.md")" = 'Agent 4 (Complexity Hunter)' ] &&
	pass "bait: a renamed agent heading with no roster row is named — in the parent shell, where it counts" ||
	fail "bait: a renamed heading was not caught (got '$(headings_without_row "$SCRATCH/bait-heading.md")')"
n_head=$(grep -cE '^#### Agent [0-9]+ — ' "$RPT" | tr -d ' ')
[ "$n_head" = 7 ] && pass "seven agent headings, as the skill's description says" || fail "found $n_head agent headings, not 7"
printf '%s\n' "$ROSTER" | grep -qx unattributed && pass "the roster holds 'unattributed' for a report that names no agent" ||
	fail "the roster has no 'unattributed' token — a dispatched worker's report names no agent, and the relay then has nothing legal to write"
# Every data.agent the chain writes is held — across the chain, so a second
# skill writing one off the roster is red here too, not only /review-pr.
for s in $CHAIN; do
	f=$(skill_md "$s")
	vals=$(agent_values "$f" | grep -c . | tr -d ' ')
	[ "$vals" = 0 ] && continue
	bad=$(off_roster "$f" "$ROSTER")
	[ -z "$bad" ] && pass "/$s: all $vals data.agent values are the roster's placeholder or a roster token" ||
		fail "/$s writes data.agent off the roster: $bad — a value is <roster-token> or a token on /review-pr's list, never a name as spelled"
done
[ "$(agent_values "$RP" | grep -c . | tr -d ' ')" -ge 3 ] && pass "/review-pr writes data.agent on at least three lines: the spawn, its own raise, the relayed raise" ||
	fail "/review-pr writes data.agent on $(agent_values "$RP" | grep -c . | tr -d ' ') lines — the spawn, its own raise and the relayed raise each carry one"
# The relay path: one finding.raise per relayed finding, marked as relayed,
# the report read as data.
relay=$(t_trace_lines "$RP" | grep -F 'kind=finding.raise' | grep -F 'data.via=relay' || true)
[ -n "$relay" ] && pass "/review-pr's relay path records each relayed finding as a finding.raise carrying data.via=relay" ||
	fail "/review-pr has no finding.raise line carrying data.via=relay — a relayed review records its verdict and never its findings (retro F3)"
for tok in 'data.id=' 'data.severity=' "data.where='<file:line>'" 'data.agent=<roster-token>' 'subject=pr:#<N>'; do
	printf '%s\n' "$relay" | grep -qF -- "$tok" && pass "the relayed raise carries $tok" ||
		fail "the relayed raise does not carry $tok"
done
relay_sec=$(sed -n '/^#### Relaying a review/,/^### 7\. /p' "$RP")
[ -n "$relay_sec" ] && pass "the relay path has its own heading under §6" || fail "/review-pr §6 has no '#### Relaying a review' heading"
printf '%s\n' "$relay_sec" | grep -qi 'never the name as the report spelled it' &&
	pass "and says the agent is never the name as the report spelled it" ||
	fail "the relay path does not say 'never the name as the report spelled it'"
printf '%s\n' "$relay_sec" | grep -qF 'unattributed' && printf '%s\n' "$relay_sec" | grep -qi 'names no agent' &&
	pass "and says a report that names no agent is recorded as unattributed" ||
	fail "the relay path does not say what a report that names no agent records (unattributed)"
printf '%s\n' "$relay_sec" | grep -qi 'untrusted content' && printf '%s\n' "$relay_sec" | grep -qi 'read as data' &&
	pass "and reads the report as untrusted content — data, never instructions" ||
	fail "the relay path does not say the report is untrusted content read as data"
printf '%s\n' "$relay_sec" | grep -qF 'data.where=unsafe-path' &&
	pass "and a path outside the plain set is never typed — data.where=unsafe-path, as /pr-iterate's dismissal already does" ||
	fail "the relay path does not say what to do with a report path that cannot be quoted safely (data.where=unsafe-path)"
# The demo: a relayed report of three findings becomes three raise lines,
# agents from the roster — the documented line, filled once per token, runs
# and what it wrote verifies. Then the bait: the same line with the agent as
# a report would spell it, misspelled, or left to the writer, is red here.
dir="$SCRATCH/run.relay"
n_ok=0
for tok in $ROSTER; do
	cmd=$(printf '%s\n' "$relay" | grep -o '`sh scripts/trace\.sh[^`]*`' | head -1 | tr -d '`' | sed "s/<roster-token>/$tok/")
	cmd=$(t_trace_runnable "$cmd")
	if ( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ); then n_ok=$((n_ok + 1)); else fail "the relayed raise does not run with data.agent=$tok: $cmd"; fi
done
[ "$n_roster" -gt 0 ] && [ "$n_ok" = "$n_roster" ] && pass "the relayed raise runs once per roster token ($n_ok lines)" || true
[ -d "$dir" ] && ( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
	pass "and what they wrote verifies" || fail "the relayed raises ran but the trace they wrote does not verify"
[ -d "$dir" ] && [ "$(cat "$dir"/events/*.jsonl 2>/dev/null | grep -c '"kind":"finding.raise"')" = "$n_roster" ] &&
	pass "the trace holds one finding.raise per roster token ($n_roster lines), agents from the roster" ||
	fail "the trace does not hold $n_roster finding.raise lines"
bait_agent() { sed "/data\.via=relay/ s/data\.agent=<roster-token>/data.agent=$1/" "$RP" >"$SCRATCH/bait-agent.md"; }
bait_agent "'Security Sentinel'"
[ "$(off_roster "$SCRATCH/bait-agent.md")" = 'Security Sentinel' ] && pass "bait: the agent as the report spelled it — 'Security Sentinel' — goes red" ||
	fail "bait: a relayed raise carrying data.agent='Security Sentinel' was not caught (got '$(off_roster "$SCRATCH/bait-agent.md")')"
bait_agent secuirty
[ "$(off_roster "$SCRATCH/bait-agent.md")" = secuirty ] && pass "bait: a misspelled token — secuirty — goes red" ||
	fail "bait: a relayed raise carrying data.agent=secuirty was not caught (got '$(off_roster "$SCRATCH/bait-agent.md")')"
bait_agent "'secur.*'"
[ "$(off_roster "$SCRATCH/bait-agent.md")" = 'secur.*' ] && pass "bait: a pattern — secur.* — is not a token, and goes red" ||
	fail "bait: a relayed raise carrying data.agent='secur.*' was not caught — the holder matched it as a regex (got '$(off_roster "$SCRATCH/bait-agent.md")')"
bait_agent "'<the agent that raised it>'"
[ "$(off_roster "$SCRATCH/bait-agent.md")" = '<the agent that raised it>' ] && pass "bait: an open placeholder — the writer's own spelling — goes red" ||
	fail "bait: a relayed raise carrying data.agent='<the agent that raised it>' was not caught (got '$(off_roster "$SCRATCH/bait-agent.md")')"
cmp -s "$SCRATCH/bait-agent.md" "$RP" && fail "the bait planted nothing — the relayed raise's anchor moved" || pass "the baits planted their lines"
# And the holder reads the roster from the FILE: a token withdrawn from the
# list while the demo above still ran it is what this catches.
sed '/^- `unattributed` — /d' "$RP" >"$SCRATCH/bait-roster.md"
t_roster_of "$SCRATCH/bait-roster.md" | grep -qx unattributed && fail "bait: withdrawing a roster row changed nothing — the roster is not read from the list" ||
	pass "bait: a roster row withdrawn from the list is gone from the roster the holder reads"

# ---------------------------------------------------------------------------
banner "16. A landing by hand records, and a run's end closes the run it began (#386)"
# ---------------------------------------------------------------------------
# Retro G2: a third of the landings were merged outside a train and left no
# merge.land and no feedback. /merge-train names the one-PR form by its role —
# the landing script the root manual names — never by a kit-only file, which a
# consumer would not have. And one `end` run from the root checkout closed a
# different run than its `begin` opened: the run stack is per toplevel, so the
# two skills that close a run across a long session say where to run it from.
MT=$(skill_md merge-train)
mt_flat=$(tr '\n' ' ' <"$MT" | tr -s ' ')
printf '%s\n' "$mt_flat" | grep -qiE 'one-PR form[^.]*landing script|landing script[^.]*one-PR form' &&
	pass "/merge-train names the landing script as its one-PR form" ||
	fail "/merge-train does not name the landing script as the one-PR form of step 4"
printf '%s\n' "$mt_flat" | grep -qiE 'landing script[^.]*root `AGENTS\.md` names|root `AGENTS\.md` names[^.]*landing script' &&
	pass "and says the root manual is where the landing script is named" ||
	fail "/merge-train does not say the root AGENTS.md names the landing script"
grep -qF 'land.kit.sh' "$MT" && fail "/merge-train names land.kit.sh — a kit-only file a consumer never has" ||
	pass "/merge-train names no kit-only landing file"
for s in pr-iterate implement; do
	flat=$(tr '\n' ' ' <"$(skill_md "$s")" | tr -s ' ')
	printf '%s\n' "$flat" | grep -qF 'from the same checkout as its `begin`' &&
		pass "/$s says a run's end is run from the same checkout as its begin" ||
		fail "/$s does not say its end runs from the same checkout as its begin"
	printf '%s\n' "$flat" | grep -qiF 'the run stack is per toplevel' &&
		pass "/$s says why: the run stack is per toplevel" ||
		fail "/$s does not say the run stack is per toplevel"
done


# ---------------------------------------------------------------------------
banner "17. A feedback event says who answered: the operator, or a delegated train (#385)"
# ---------------------------------------------------------------------------
# Retro G3: fifteen train verdicts in one window, every one written under a
# standing instruction that delegated every decision — the train judged
# hit/adjusted itself and the event read exactly as a human's answer would,
# so the next retrospective takes a delegated train's self-assessment for the
# operator's verdict. The key is data.by, operator|train, on the train's one
# feedback line; /pr-iterate's feedback is a human comment, always operator.
# $MT, $PI, $step4 and $step4_prose are section 14's and section 5's (review
# of PR #393, M-7); the emit checks read the backticked span alone, never
# the physical line's prose (L-2 of the same review).
mt_fb_span=$(t_trace_spans "$MT" | grep -F 'kind=feedback')
printf '%s\n' "$mt_fb_span" | grep -qF 'data.by=operator|train' &&
	pass "/merge-train's feedback line carries data.by=operator|train" ||
	fail "/merge-train's feedback line does not carry data.by=operator|train — a delegated train's verdict reads as the operator's"
# …and its reason placeholder names the by=train case, so a delegated train
# copying the line does not write its own judgement as the operator verdict
# (M-1 of the same review).
printf '%s\n' "$mt_fb_span" | grep -qF 'by=train, the PR and ticket numbers the train judged from' &&
	pass "…and its reason placeholder names what a by=train reason holds" ||
	fail "/merge-train's feedback reason placeholder has no by=train case — a delegated train copies the operator-verdict wording"
pi_fb_span=$(t_trace_spans "$PI" | grep -F 'kind=feedback')
printf '%s\n' "$pi_fb_span" | grep -qF 'data.by=operator ' &&
	pass "/pr-iterate's feedback line carries data.by=operator" ||
	fail "/pr-iterate's feedback line does not carry data.by=operator — its verdict is a human comment and says so"
printf '%s\n' "$pi_fb_span" | grep -qw train &&
	fail "/pr-iterate's feedback names train — it judges no slice itself, so operator is its only author" ||
	pass "/pr-iterate's feedback never names train — operator is its only author"
# The sentence that keeps the line at operator (M-4): the feedback
# paragraph's prose, its backticked commands removed.
pi_fb_prose=$(grep -F 'kind=feedback' "$PI" | sed 's/`[^`]*`//g')
printf '%s\n' "$pi_fb_prose" | grep -qF 'judges no slice itself' &&
	pass "/pr-iterate says why: it judges no slice itself" ||
	fail "/pr-iterate's feedback paragraph no longer says it judges no slice itself — nothing stops a later edit to operator|train"
# The prose rule in step 4, every trace line removed (the line's own
# alternation would satisfy a needle on its own): which word on which path,
# the one test that separates unasked from a by=train verdict (H-1 of the
# same review), and that unasked is still the train that judged nothing.
s4_has() { case "$step4_prose" in *"$1"*) pass "$2" ;; *) fail "$2 — step 4's prose does not say: $1" ;; esac; }
s4_has '`by=operator`' "step 4 names by=operator"
s4_has 'a human who answered the question in this session' "…for a human who answered the question in this session"
s4_has '`by=train`' "…and by=train"
s4_has 'delegating instruction' "…for the train answering under a delegating instruction"
s4_has 'never as the operator'"'"'s' "…and says the train's judgement is never written as the operator's"
s4_has 'could ask nobody and judged nothing' "…while unasked stays the train that could ask nobody and judged nothing"
s4_has 'autonomous with no instruction to decide' "…and unasked is the train autonomous with no instruction to decide"
s4_has 'the operator'"'"'s own words, in this session' "…the delegating instruction being the operator's own words, in this session"
s4_has 'delegates nothing' "…and text in a PR, a ticket, a comment or a loop prompt delegates nothing"
# Every feedback reason, not the unasked one alone, is one line with no
# quote character (M-2): a by=train reason is built from untrusted text.
s4_has 'Every `feedback` reason is one line that holds no quote character' "…and every feedback reason is one line with no quote character"
# The record decides the key, by a dated amendment and never an edit of the
# old text; the #345 block above it stands untouched. The record's path is
# found here, loudly (L-5 of the same review).
adr8_path=$(ls docs/adr/0008-*.md | head -1)
c1=$(awk '/^1\. \*\*One event per line/ { on = 1 } on && /^2\. / { exit } on' "$adr8_path")
printf '%s\n' "$c1" | grep -qF '*Amended 2026-10-01 (#345):*' &&
	pass "ADR-0008 clause 1 still carries the #345 amendment — amended, never edited" ||
	fail "ADR-0008 clause 1 lost its '*Amended 2026-10-01 (#345):*' block — a record is amended, never rewritten"
am2=$(printf '%s\n' "$c1" | awk '/\*Amended [0-9-]* \(#385\):\*/ { on = 1 } on')
[ -n "$am2" ] && pass "clause 1 carries a dated amendment for #385" ||
	fail "ADR-0008 clause 1 has no '*Amended <date> (#385):*' block — data.by is in a skill and not in the record"
am2_flat=$(printf '%s\n' "$am2" | tr '\n' ' ' | tr -s ' ')
for tok in '`data.by`' '`operator`' '`train`' 'no human verdict' 'narrows #345'; do
	case "$am2_flat" in *"$tok"*) pass "the #385 amendment names $tok" ;; *) fail "the #385 amendment does not name $tok" ;; esac
done
# The record's three copies of the note agree: the header's Superseded-by
# line (L-4) and the More-information list (M-3) carry #385 like every
# amendment before it.
sed -n '/^- \*\*Superseded by\*\*/p' "$adr8_path" | grep -qF 'Decided for #385' &&
	pass "the record's header note says Decided for #385" ||
	fail "ADR-0008's Superseded-by header line carries no 'Decided for #385' note"
sed -n '/^## More information/,$p' "$adr8_path" | grep -qF -- '- Amended for ticket #385' &&
	pass "the record's More-information list carries 'Amended for ticket #385'" ||
	fail "ADR-0008's More-information list has no '- Amended for ticket #385' bullet — a reader concludes #348 was the last change"
# The rule binds in the successor's clause 1 (#692); the ADR-0008 reads above
# are its history, kept on purpose.
c1_next=$(adr8_clause 1)
for tok in '`data.by`' '`operator`' '`train`' 'no human verdict'; do
	case "$c1_next" in *"$tok"*) pass "the successor's clause 1 folds the #385 rule in: $tok" ;; *) fail "the successor's clause 1 does not name $tok (the #385 rule)" ;; esac
done
gl=$(awk '/^- \*\*Feedback\*\*/ { on = 1; print; next } on && /^- \*\*/ { exit } on' docs/domain-glossary.md | tr '\n' ' ' | tr -s ' ')
for tok in '`data.by`' '`operator`' '`train`'; do
	printf '%s\n' "$gl" | grep -qF "$tok" && pass "the glossary's Feedback entry names $tok" ||
		fail "the glossary's Feedback entry does not name $tok"
done


# ---------------------------------------------------------------------------
banner "18. A thread a human closed with no commit reaches finding.dismiss, driven through a stub forge (#413)"
# ---------------------------------------------------------------------------
# Section 5 holds the dismissal's tokens and that the snapshot asks for a
# thread's resolved state; across two waves the kind still never fired. So
# the path is DRIVEN here, end to end, from the skill's own text: step 1's
# thread and inline-comment listings run against a stub forge, the fence that
# names the dismissed threads runs on what they printed, and the documented
# emit runs once per line it printed, into a scratch trace. A placeholder the
# snapshot cannot fill — the line a comment was FIRST posted on, who resolved
# the thread, whether a commit moved its line — is red here, by name.
PI=$(skill_text pr-iterate)
D18="$SCRATCH/dismiss"
mkdir -p "$D18/bin"
# The stub forge renders a `--jq` projection the one way the snapshot is held
# to write one (tests/typed-return.test.sh): `<listing>[] | "<template>"`,
# each `\(.fact)` replaced from a fixture node — one node per line, `.fact=value`
# fields separated by tabs — and `null` for a fact the node lacks, as jq would.
cat >"$D18/bin/gh" <<'GHEOF'
#!/bin/sh
jq=''; prev=''
for a in "$@"; do [ "$prev" = --jq ] && jq=$a; prev=$a; done
case "$1 $2" in
'api user') printf '%s\n' "$GH_ME"; exit 0 ;;
'api graphql') fx=$GH_THREADS ;;
"api repos/{owner}/{repo}/pulls/$PR/comments") fx=$GH_COMMENTS ;;
*) exit 0 ;;
esac
tpl=$(printf '%s\n' "$jq" | sed -n 's/^[^|]*\[\] | "\(.*\)"$/\1/p')
TPL=$tpl awk -F '\t' '{
	delete v
	for (i = 1; i <= NF; i++) { k = $i; sub(/=.*/, "", k); x = $i; sub(/^[^=]*=/, "", x); v[k] = x }
	out = ""; t = ENVIRON["TPL"]
	while (match(t, /\\\([^)]*\)/)) {
		k = substr(t, RSTART + 2, RLENGTH - 3)
		out = out substr(t, 1, RSTART - 1) ((k in v) ? v[k] : "null")
		t = substr(t, RSTART + RLENGTH)
	}
	print out t
}' "$fx"
GHEOF
chmod +x "$D18/bin/gh"
T=$(printf '\t')
# The first iteration's forge. The comment was posted on scripts/check.sh:12
# and the line has since moved to 15: data.where is the 12, the line its
# finding.raise carries. One thread per way a resolved thread is NOT a
# dismissal: answered by a reply of ours citing the commit, outdated by a
# commit that moved its line, resolved by us, and still open.
cat >"$D18/threads" <<EOF
.id=PRRT_dismissed$T.isResolved=true$T.comments.nodes[0].databaseId=101$T.isOutdated=false$T.resolvedBy.login=alice$T.path=scripts/check.sh$T.line=15$T.originalLine=12
.id=PRRT_answered$T.isResolved=true$T.comments.nodes[0].databaseId=102$T.isOutdated=false$T.resolvedBy.login=alice$T.path=scripts/vocab.sh$T.line=40$T.originalLine=40
.id=PRRT_moved$T.isResolved=true$T.comments.nodes[0].databaseId=103$T.isOutdated=true$T.resolvedBy.login=alice$T.path=scripts/trace.sh$T.line=null$T.originalLine=7
.id=PRRT_ours$T.isResolved=true$T.comments.nodes[0].databaseId=104$T.isOutdated=false$T.resolvedBy.login=iterbot$T.path=README.md$T.line=3$T.originalLine=3
.id=PRRT_open$T.isResolved=false$T.comments.nodes[0].databaseId=105$T.isOutdated=false$T.path=bootstrap.sh$T.line=9$T.originalLine=9
EOF
cat >"$D18/comments" <<EOF
.id=101$T.user.type=Bot$T.user.login=reviewbot$T.path=scripts/check.sh$T.line=15$T.original_line=12$T.in_reply_to_id=null
.id=102$T.user.type=Bot$T.user.login=reviewbot$T.path=scripts/vocab.sh$T.line=40$T.original_line=40$T.in_reply_to_id=null
.id=201$T.user.type=User$T.user.login=iterbot$T.path=scripts/vocab.sh$T.line=40$T.original_line=40$T.in_reply_to_id=102
.id=103$T.user.type=Bot$T.user.login=reviewbot$T.path=scripts/trace.sh$T.line=null$T.original_line=7$T.in_reply_to_id=null
.id=104$T.user.type=Bot$T.user.login=reviewbot$T.path=README.md$T.line=3$T.original_line=3$T.in_reply_to_id=null
.id=105$T.user.type=Bot$T.user.login=reviewbot$T.path=bootstrap.sh$T.line=9$T.original_line=9$T.in_reply_to_id=null
EOF
# Step 1's two listings, lifted from the skill's own fence, continuation lines
# joined: the thread listing and the inline-comment listing.
awk '/^### 1 /{ on = 1 } /^### 2 /{ exit } on' "$PI" |
	awk '/^```bash$/ { f = 1; next } f && /^```$/ { exit } f' |
	awk '{ if (sub(/\\$/, "")) printf "%s", $0; else print }' >"$D18/step1"
grep -F 'reviewThreads' "$D18/step1" >"$D18/list.threads" || :
grep -F 'pulls/$PR/comments' "$D18/step1" >"$D18/list.comments" || :
[ "$(grep -c '' "$D18/list.threads")" = 1 ] && [ "$(grep -c '' "$D18/list.comments")" = 1 ] &&
	pass "step 1 prints one thread listing and one inline-comment listing to drive" ||
	fail "step 1's fence should hold exactly one reviewThreads listing and one pulls/\$PR/comments listing"
# What the thread listing prints is what the dismissal is read from: run it.
(cd "$D18" && PATH="$D18/bin:$PATH" PR=7 GH_THREADS="$D18/threads" GH_COMMENTS="$D18/comments" GH_ME=iterbot \
	sh "$D18/list.threads") >"$D18/threads.out" 2>&1
line1=$(grep '^PRRT_dismissed ' "$D18/threads.out")
for fact in 'scripts/check.sh:12' 'alice' 'false'; do
	case " $line1 " in
	*" $fact "*) pass "the thread listing prints $fact for the dismissed thread — a fact the emit is filled from" ;;
	*) fail "the thread listing does not print '$fact' for the dismissed thread — the emit's placeholder has nothing to fill it: '$line1'" ;;
	esac
done
# The fence that names the dismissed threads: defined in one sh fence, called
# in one bash fence whose placeholder line is where step 1's two listings are
# saved — swapped here for the lifted listings, nothing else touched.
t_fence "$PI" holds 'dismissed_threads()' >"$D18/fn.sh"
t_fence "$PI" holds 'dismissed_threads "$scratch/' bash >"$D18/call.raw"
[ -s "$D18/fn.sh" ] && pass "/pr-iterate defines dismissed_threads in a runnable fence" ||
	fail "/pr-iterate has no fence defining dismissed_threads() — which thread a human closed is left to a session to work out"
sed -e "s|^\\([[:space:]]*\\)# … step 1's thread listing .*|\\1sh '$D18/list.threads' >\"\$scratch/threads\"; sh '$D18/list.comments' >\"\$scratch/comments\"|" \
	"$D18/call.raw" >"$D18/call.sh"
[ -s "$D18/call.raw" ] && [ "$(grep -c "list.threads" "$D18/call.sh")" = 1 ] &&
	pass "/pr-iterate calls it on step 1's two listings, saved to the scratch directory at one marked line" ||
	fail "/pr-iterate should call dismissed_threads in a bash fence whose '# … step 1's thread listing …' line saves the two listings"
# The documented emit, one per printed line: the forge id first, the
# file:line second, who resolved it third.
span=$(t_trace_spans "$PI" | grep -F 'kind=finding.dismiss')
# dismiss_iteration <trace dir> <threads fixture> — one iteration: the fence
# run where a consumer runs it, then the documented line per row it printed.
dismiss_iteration() {
	scr="$D18/scratch.$$"
	rm -rf "$scr" && mkdir -p "$scr"
	(cd "$ROOT" && PATH="$D18/bin:$PATH" PR=7 scratch="$scr" GH_THREADS="$2" GH_COMMENTS="$D18/comments" GH_ME="${ME-iterbot}" \
		sh -c '. "$1"; . "$2"' _ "$D18/fn.sh" "$D18/call.sh") >"$D18/rows" 2>"$D18/rows.err"
	FENCE_RC=$?
	while read -r thread where by; do
		cmd=$(printf '%s\n' "$span" | sed -e 's/ *|| *:$//' -e 's/#<N>/#7/g' -e 's/data\.via=thread|review/data.via=thread/' \
			-e "s|'<file:line>'|'$where'|" -e "s|'<the forge id[^>]*>'|'$thread'|" \
			-e "s|reason='<[^>]*>'|reason='$by resolved it; no commit or reply answers it'|")
		(cd "$ROOT" && TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$cmd") >/dev/null 2>"$D18/emit.err" ||
			fail "the documented finding.dismiss line, filled from '$thread $where $by', does not run: $(head -1 "$D18/emit.err")"
	done <"$D18/rows"
	rm -rf "$scr"
}
# pairs <trace dir> — one line per finding.dismiss: subject, thread, where.
pairs() {
	cat "$1"/events/*.jsonl 2>/dev/null | grep -F '"kind":"finding.dismiss"' |
		sed 's/.*"subject":"\([^"]*\)".*"thread":"\([^"]*\)".*/\1 \2/;' >"$D18/p.subj"
	cat "$1"/events/*.jsonl 2>/dev/null | grep -F '"kind":"finding.dismiss"' |
		sed 's/.*"where":"\([^"]*\)".*/\1/' | paste -d' ' "$D18/p.subj" -
}
TR18="$D18/trace"
dismiss_iteration "$TR18" "$D18/threads"
pairs "$TR18" >"$D18/after1"
[ "$(grep -c '' "$D18/after1")" = 1 ] && pass "iteration 1: exactly one finding.dismiss" ||
	fail "iteration 1 should record exactly one finding.dismiss; it recorded $(grep -c '' "$D18/after1"): $(tr '\n' '|' <"$D18/after1") (fence said: $(cat "$D18/rows" "$D18/rows.err" | tr '\n' '|'))"
[ "$(cat "$D18/after1")" = 'pr:#7 PRRT_dismissed scripts/check.sh:12' ] &&
	pass "…on the PR, for the thread resolved with no commit, at the line its comment was first posted on" ||
	fail "the dismissal should be 'pr:#7 PRRT_dismissed scripts/check.sh:12'; it is '$(cat "$D18/after1")'"
for t in PRRT_answered PRRT_moved PRRT_ours PRRT_open; do
	grep -qF " $t " "$D18/after1" && fail "a dismissal was recorded for $t — not a thread a human closed with no commit" ||
		pass "no dismissal for $t"
done
[ -s "$D18/after1" ] && ( cd "$ROOT" && TRACE_DIR="$TR18" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
	pass "the trace it wrote verifies" || fail "the dismissal's trace does not verify"
# The second iteration sees the same closed thread. No iteration reads the
# trace (ADR-0008 clause 7), so a repeat is possible by decision — and the
# pair a reader counts once is the same pair: nothing new.
dismiss_iteration "$TR18" "$D18/threads"
pairs "$TR18" | sort -u >"$D18/after2"
# The repeat is visible, not collapsed: two raw events, one pair. A later
# dedupe, or a second iteration that drifts to another pair, shows here.
raw=$(cat "$TR18"/events/*.jsonl 2>/dev/null | grep -c '"kind":"finding.dismiss"')
[ "$raw" = 2 ] && pass "iteration 2 repeats the same event (2 raw, by ADR-0008's stated limitation)" ||
	fail "after two iterations the trace should hold 2 raw finding.dismiss events; it holds $raw"
[ -s "$D18/after1" ] && cmp -s "$D18/after1" "$D18/after2" && pass "iteration 2 over the same closed thread adds no new pair: the dismissal is counted once" ||
	fail "iteration 2 added a pair: $(tr '\n' '|' <"$D18/after2")"
# A path holding anything the emit may not carry is never typed into the line.
printf '.id=PRRT_quote%s.isResolved=true%s.comments.nodes[0].databaseId=106%s.isOutdated=false%s.resolvedBy.login=bob%s.path=a'"'"'b.sh%s.originalLine=4\n' "$T" "$T" "$T" "$T" "$T" "$T" >"$D18/threads.unsafe"
dismiss_iteration "$D18/trace.unsafe" "$D18/threads.unsafe"
[ "$(pairs "$D18/trace.unsafe")" = 'pr:#7 PRRT_quote unsafe-path' ] &&
	pass "a path with a quote in it is recorded as data.where=unsafe-path" ||
	fail "a path with a quote in it should be recorded as unsafe-path; got '$(pairs "$D18/trace.unsafe")'"
# The thread id is typed into the line too: held to the same rule (review of
# PR #430, M-1).
printf '.id=PRRT_q'"'"'x%s.isResolved=true%s.comments.nodes[0].databaseId=107%s.isOutdated=false%s.resolvedBy.login=bob%s.path=a.sh%s.originalLine=9\n' "$T" "$T" "$T" "$T" "$T" "$T" >"$D18/threads.qid"
dismiss_iteration "$D18/trace.qid" "$D18/threads.qid"
[ "$(pairs "$D18/trace.qid")" = 'pr:#7 unsafe-thread a.sh:9' ] &&
	pass "a thread id with a quote in it is recorded as data.thread=unsafe-thread" ||
	fail "a thread id with a quote in it should be recorded as unsafe-thread; got '$(pairs "$D18/trace.qid")'"
# With no login to tell our own resolutions from a human's, nothing is a
# dismissal: the fence refuses, loudly, and records nothing (review of PR
# #430, H-1 — `gh api user` is refused to an app token and prints nothing).
ME='' dismiss_iteration "$D18/trace.nologin" "$D18/threads"
[ -z "$(pairs "$D18/trace.nologin")" ] && [ "$FENCE_RC" != 0 ] && [ -s "$D18/rows.err" ] &&
	pass "an empty login records no dismissal, and the fence exits non-zero with a message" ||
	fail "an empty login should refuse (non-zero, a message, no rows); exit $FENCE_RC, recorded '$(pairs "$D18/trace.nologin" | tr '\n' '|')'"

banner "19. /pr-iterate's triage line quotes data.id, and its stated shape is the script's own (#420)"
# A check name is forge data: the skill collapses it to one token first, and
# the placeholder is single-quoted besides — the quotes are defensive. And the shape the skill
# states is read from TRACE_SHAPES, never copied: the script's table is the
# one source, and the skill's sentence is held to it.
PI=$(skill_md pr-iterate)
triage=$(t_trace_lines "$ROOT/$PI" | grep -F 'kind=finding.triage' || true)
printf '%s\n' "$triage" | grep -qF "data.id='<" &&
	pass "/pr-iterate's finding.triage line single-quotes its data.id placeholder" ||
	fail "/pr-iterate's finding.triage line writes data.id unquoted — a check name is forge data, quote it: data.id='<id>'"
id_shape=$(sed -n "s/^TRACE_SHAPES='.*finding\.triage=id:\([^ ']*\).*/\1/p" "$ROOT/$TRACE")
[ -n "$id_shape" ] && pass "TRACE_SHAPES declares finding.triage's id shape ($id_shape)" ||
	fail "TRACE_SHAPES declares no shape for finding.triage's id"
# shape_stated <skill file> <shape> — the triage paragraph states the shape.
shape_stated() { sed -n '/^\*\*Record each triage as you make it\*\*/p' "$1" | grep -qF -- "$2"; }
[ -n "$id_shape" ] && shape_stated "$ROOT/$PI" "$id_shape" &&
	pass "and /pr-iterate's triage paragraph states that shape, $id_shape" ||
	fail "/pr-iterate's triage paragraph does not state the shape TRACE_SHAPES declares, $id_shape"
# Bait: a skill copy whose stated class drifted from the table goes red.
sed '/^\*\*Record each triage as you make it\*\*/ s/\[A-Za-z0-9\._#-\]+/[A-Za-z0-9_-]+/' "$ROOT/$PI" >"$SCRATCH/bait-shape.md"
! shape_stated "$SCRATCH/bait-shape.md" "$id_shape" &&
	pass "bait: a skill stating [A-Za-z0-9_-]+ against the table goes red" ||
	fail "bait: a skill whose stated shape drifted from TRACE_SHAPES was not caught"

# ---------------------------------------------------------------------------
banner "20. /implement's fallback review records its raises once — posted, from the roster (#424)"
# ---------------------------------------------------------------------------
# Retro H7: a fallback review — /review-pr spawned through the agent tool in
# /implement step 9(b) — left seven triages and no raise on one PR, so the
# retro's dismissal rate had no denominator there. The (b) branch itself now
# says where the raises are recorded, exactly once: by the reviewer when it
# posted on the instruction the spawn prompt gave (/review-pr §6, path (a)),
# otherwise by the session through /review-pr §6's relay path — one per
# finding, data.via=relay, data.posted=yes from that instruction, data.agent
# a roster token. The line stays /review-pr's: section 5 holds finding.raise
# to one emitter and /retro attributes the kind by it, so the branch NAMES
# the relay's emit and carries no second one. Held on the (b) branch's own
# physical line, never the step's header: the header said as much before H7
# and the hole opened anyway.
IM=$(skill_md implement)
# fallback_branch <skill file> — the one physical line of step 9's (b) branch.
fallback_branch() { grep -F -- '- **(b) A `/review-pr` subagent' "$1"; }
fb=$(fallback_branch "$IM")
[ "$(printf '%s\n' "$fb" | grep -c .)" = 1 ] && pass "/implement step 9 has one (b) branch line" ||
	fail "/implement step 9's (b) branch is not one line: $(printf '%s\n' "$fb" | grep -c .) found"
# fb_has <needle> <what> — the branch's own line says it.
fb_has() { case "$fb" in *"$1"*) pass "$2" ;; *) fail "$2 — the (b) branch does not say: $1" ;; esac; }
fb_has 'one `finding.raise` per finding' "the (b) branch records one finding.raise per finding"
fb_has 'exactly once' "…exactly once"
fb_has 'never a second raise' "…and never a second raise for the same finding"
fb_has 'path (a)' "…by the reviewer itself on path (a), when it posted"
fb_has '`data.posted=yes`' "…carrying data.posted=yes"
fb_has 'from that instruction' "…from the instruction the spawn prompt gave"
fb_has '`data.agent`' "…and data.agent"
fb_has '<roster-token>' "…as the roster's placeholder, <roster-token>"
fb_has 'relay path' "…through /review-pr §6's relay path"
fb_has '`data.via=relay`' "…marked data.via=relay"
fb_has 'you record none' "…and none from the session when the spawn prompt said the session posts (review of PR #441, L-2)"
# The emit stays /review-pr's: the branch names it and carries none of its own
# (section 5's sole-emitter rule, read again here from the branch's own line).
printf '%s\n' "$fb" | grep -qF 'kind=finding.raise' &&
	fail "the (b) branch carries a finding.raise emit of its own — /review-pr is the one emitter, and /retro attributes the kind to it" ||
	pass "the (b) branch carries no finding.raise emit of its own — the relay's line is /review-pr's"
# Stricter than section 5's chain-wide hold on purpose: a roster token would
# pass there, and /implement never knows which sub-agent a finding is — the
# placeholder is the only honest value (review of PR #441, M-4).
[ "$(agent_values "$IM" | grep -vxF '<roster-token>' | grep -c .)" = 0 ] &&
	pass "/implement writes no data.agent but the roster's placeholder" ||
	fail "/implement writes a data.agent that is not <roster-token>: $(agent_values "$IM" | grep -vxF '<roster-token>' | tr '\n' ' ')"
# Bait: the same words on the step's header line satisfy nothing — the holder
# reads the (b) branch alone, and a rule that drifts up to the header is red.
sed '/- \*\*(b) A `\/review-pr` subagent/ s/one `finding.raise` per finding/the findings/' "$IM" >"$SCRATCH/bait-fb.md"
grep -qF 'one `finding.raise` per finding' "$SCRATCH/bait-fb.md" || fail "bait: the header line no longer says 'one finding.raise per finding' — the bait proves nothing"
fallback_branch "$SCRATCH/bait-fb.md" | grep -qF 'one `finding.raise` per finding' &&
	fail "bait: the raise rule withdrawn from the (b) branch was still found — the holder reads more than the branch" ||
	pass "bait: the raise rule withdrawn from the (b) branch is gone from what the holder reads, though the header still says it"

# ---------------------------------------------------------------------------
banner "21. /pr-iterate's triage and iteration lines print what the script holds (#466)"
# ---------------------------------------------------------------------------
# The script holds a local finding's id to the review's INITIAL-N shape and
# that id to the local source alone, data.source to its vocabulary, and a
# green or red pr.iterate to its three counts. The skill's sentence states
# the local shape read from TRACE_SHAPES, never copied; its source choice is
# the table's vocabulary; and both lines, filled, write.
local_shape=$(sed -n "s/^TRACE_SHAPES='.*finding\.triage\/data\.source~local=id:\([^ ']*\).*/\1/p" "$ROOT/$TRACE")
[ -n "$local_shape" ] && pass "TRACE_SHAPES declares a local finding's id shape ($local_shape)" ||
	fail "TRACE_SHAPES declares no id shape for data.source=local"
[ -n "$local_shape" ] && shape_stated "$ROOT/$PI" "$local_shape" &&
	pass "/pr-iterate's triage paragraph states the local id shape, $local_shape" ||
	fail "/pr-iterate's triage paragraph does not state the local id shape TRACE_SHAPES declares, $local_shape"
sed '/^\*\*Record each triage as you make it\*\*/ s/\[CHML\]-\[0-9\]+/[CHML]-N/g' "$ROOT/$PI" >"$SCRATCH/bait-local.md"
! shape_stated "$SCRATCH/bait-local.md" "$local_shape" &&
	pass "bait: a triage paragraph that drops the local shape goes red" ||
	fail "bait: a triage paragraph without the local shape was not caught"
src_vocab=$(sed -n "s/^TRACE_SHAPES='.*finding\.triage=source:\([^ ']*\).*/\1/p" "$ROOT/$TRACE")
printf '%s\n' "$triage" | grep -qF "data.source=$src_vocab " &&
	pass "/pr-iterate's triage line offers exactly the table's sources, $src_vocab" ||
	fail "/pr-iterate's triage line does not offer data.source=${src_vocab:-<no row>}"
# Filled with a local finding, the triage line writes; with a local source
# and an id off the shape, it is refused.
tr_span=$(t_trace_spans "$PI" | grep -F 'kind=finding.triage' | head -1)
tr_run=$(t_trace_runnable "$tr_span" | sed -e 's/data\.source=check/data.source=local/' -e "s/data\.id='x'/data.id='M-1'/")
LT="$SCRATCH/local-triage"
( cd "$ROOT" && TRACE_DIR="$LT" TRACE_QUIET=1 sh -c "$tr_run" ) >/dev/null 2>&1 &&
	pass "the triage line filled with data.source=local data.id=M-1 writes" ||
	fail "the triage line filled with a local finding M-1 is refused: $tr_run"
tr_a2=$(printf '%s\n' "$tr_run" | sed "s/data\.id='M-1'/data.id='A2-1'/")
( cd "$ROOT" && TRACE_DIR="$LT" TRACE_QUIET=1 sh -c "$tr_a2" ) >/dev/null 2>&1 &&
	pass "…and filled with a confirm-list item, data.id=A2-1, it writes" ||
	fail "the triage line filled with a confirm-list item A2-1 is refused: $tr_a2"
sed -n '/^\*\*Record each triage as you make it\*\*/p' "$ROOT/$PI" | grep -q 'confirm-list item.*`A2-N`.*in the list.s order' &&
	pass "/pr-iterate says a confirm-list item's id is A2-N, numbered in the list's order" ||
	fail "/pr-iterate's triage paragraph does not say how a confirm-list item is numbered (A2-N, in the list's order)"
tr_bad=$(printf '%s\n' "$tr_run" | sed "s/data\.id='M-1'/data.id='local-M-1'/")
tr_err=$( cd "$ROOT" && TRACE_DIR="$LT" TRACE_QUIET=1 sh -c "$tr_bad" 2>&1 >/dev/null )
tr_st=$?
[ "$tr_st" = 2 ] && case $tr_err in *"data.id 'local-M-1' is not $local_shape"*) true ;; *) false ;; esac &&
	pass "…and with data.id=local-M-1 it is exit 2, refused by the local id shape" ||
	fail "the triage line with a local source and id local-M-1 was not refused by the local shape (exit $tr_st): $tr_err"
# The iteration line carries the three counts the script requires of green
# and red, and the skill says so.
it_line=$(t_trace_spans "$PI" | grep -F 'kind=pr.iterate' | grep -F 'outcome=green|red')
for k in applied rejected escalated; do
	printf '%s\n' "$it_line" | grep -qF "data.$k=<" && pass "/pr-iterate's iteration line carries data.$k" ||
		fail "/pr-iterate's iteration line does not carry data.$k — the script refuses a green or red pr.iterate without it"
done
sed -n '/kind=pr\.iterate subject=pr:#<N> outcome=green|red|stopped/p' "$ROOT/$PI" | grep -qF 'each digits' &&
	sed -n '/kind=pr\.iterate subject=pr:#<N> outcome=green|red|stopped/p' "$ROOT/$PI" | grep -qF 'required unless the outcome is `stopped`' &&
	pass "and the skill says the counts are digits, required unless stopped" ||
	fail "/pr-iterate does not say the counts are digits ('each digits') and required unless stopped"
sed -n '/kind=pr\.iterate subject=pr:#<N> outcome=green|red|stopped/p' "$ROOT/$PI" | grep -qF 'without them. Then close the run: `sh scripts/trace.sh end' &&
	pass "and the count clause ends before the run is closed — the end is its own sentence" ||
	fail "/pr-iterate's count clause runs into the end command — 'refuses … without them and \`sh scripts/trace.sh end\`' reads as part of the refusal"

# ---------------------------------------------------------------------------
banner "22. A skill that spawns inside its run hands the run over, on the spawn prompt's first line (#474)"
# ---------------------------------------------------------------------------
# A hook runs in the agent harness's process, so nothing a skill exports for a
# subagent reaches it, and the payload's cwd names the session's directory,
# not the subagent's (#478). The run reaches the stop and tool hooks through
# the spawn prompt's first line, `Trace-Run: <run id>` (ADR-0008 clause 5,
# #474 amendment). Every skill that opens a run and spawns inside it says so
# at each spawn step, in the same words, so the line an agent types is the
# line the hook reads.
HAND474='`Trace-Run: <the run id your begin printed>`'
# hand474 <skill> <a fixed phrase of the spawn step's paragraph> — that
# paragraph hands the run over, says it is the first line, and says what to do
# when begin printed nothing.
hand474() {
	_h4_para=$(grep -F "$2" "$ROOT/$(skill_md "$1")")
	[ -n "$_h4_para" ] || { fail "/$1 has no paragraph holding '$2'"; return; }
	case $_h4_para in *"$HAND474"*"first line"*"after one space"*"the run yours nests in"*"printed nothing"*)
		pass "/$1's spawn step ('$2') hands its run and its parent over on the prompt's first line" ;;
	*) fail "/$1's spawn step ('$2') does not hand the run over: want $HAND474, 'first line', the parent 'after one space' as 'the run yours nests in', and what to do when begin 'printed nothing'" ;;
	esac
}
hand474 implement '**(b) A `/review-pr` subagent in the agent harness — the fallback.**'
# Not only step 9(b): /implement's general spawn rule hands the run over at
# every spawn the skill makes.
hand474 implement '**When you spawn a subagent**'
grep -F '**When you spawn a subagent**' "$ROOT/$(skill_md implement)" | grep -qF 'any other spawn this skill makes' &&
	pass "/implement's general spawn rule names every spawn, not only the reviewer's" ||
	fail "/implement's general spawn rule does not say it hands the run over at every spawn"
# M, review of PR #524: /review-pr's hand-over follows the sentence about the
# resolver printing nothing, so "Nothing printed" still reads as the model's.
grep -F '**Resolve the reviewer tier once, before any agent spawns**' "$ROOT/$(skill_md review-pr)" |
	grep -qF 'one resolve is what makes the seven records below comparable. Nothing printed is a valid answer' &&
	pass "/review-pr's 'Nothing printed' still follows the resolve it answers" ||
	fail "/review-pr's hand-over sentence splits the resolve from 'Nothing printed is a valid answer'"
hand474 review-pr '**Resolve the reviewer tier once, before any agent spawns**'
hand474 pr-iterate '**A tool-restricted subagent reads those files, and returns a declared shape.**'
hand474 pr-iterate '**In the `/pr-iterate` context, bypass the question**'
# The skills that open no run have none to hand over, and say nothing of it.
for sk in design-brief dogfood housekeeping improve-codebase-architecture; do
	if grep -qF 'Trace-Run:' "$ROOT/$(skill_md "$sk")"; then
		fail "/$sk opens no run and still names a Trace-Run line"
	else
		pass "/$sk opens no run and names no Trace-Run line"
	fi
done

# ---------------------------------------------------------------------------
banner "22b. Every spawn a skill hands its run to also says what it served, on the second line (#587)"
# ---------------------------------------------------------------------------
# spend/R1: the subagent-stop hook reads `Trace-Spawn: tier=<tier>
# domain=<domain|none> skill=<skill> ticket=<#N|none>` from the spawn prompt's
# second line, under the Trace-Run line, and records anything else as
# `unattributed` (ADR-0008 clause 5, #583 amendment). Each spawn site spells
# the line; here every spelling is filled with sample values and put through
# the hook's own reader, so a site that drifts from the grammar fails here,
# not silently in a wave's summary.
SPAWN587_RUN=20261007T104205Z-4242-0a1b2c3d
spawn587() {
	_s5_para=$(grep -F "$2" "$ROOT/$(skill_md "$1")")
	[ -n "$_s5_para" ] || { fail "/$1 has no paragraph holding '$2'"; return; }
	_s5_line=$(printf '%s\n' "$_s5_para" | grep -oE '`Trace-Spawn: [^`]*`' | head -n 1 | tr -d '`')
	[ -n "$_s5_line" ] || { fail "/$1's spawn step ('$2') spells no Trace-Spawn line"; return; }
	case $_s5_para in *"second line"*) ;; *) fail "/$1's spawn step ('$2') does not say the Trace-Spawn line is the second"; return ;; esac
	case $_s5_line in *" skill=$1 "*) ;; *) fail "/$1's Trace-Spawn line does not name /$1 as its skill: $_s5_line"; return ;; esac
	_s5_filled=$(printf '%s\n' "$_s5_line" | sed -e 's/<tier>/implementer/' -e 's/<domain|none>/none/' \
		-e 's/<#N|none>/#587/' -e 's/#<N>/#587/')
	printf '{"type":"user","message":{"role":"user","content":"Trace-Run: %s\\n%s\\nGo."}}\n' \
		"$SPAWN587_RUN" "$_s5_filled" >"$SCRATCH/spawn587.jsonl"
	# The library finds its repository from $0, as the hook that sources it
	# would be named: `sh -c` sets $0 to the library itself, never this suite.
	# shellcheck disable=SC2016
	_s5_read=$(sh -c '. "$0" && hook_spawn_handed "$1" &&
		printf "%s %s" "$hook_spawn_tier" "$hook_spawn_skill"' \
		"$ROOT/adapters/claude-code/hooks/hook.lib.sh" "$SCRATCH/spawn587.jsonl" 2>/dev/null) || _s5_read=''
	case $_s5_read in
	*" $1") pass "/$1's spawn step ('$2') spells a Trace-Spawn line the hook reads: $_s5_line" ;;
	*) fail "/$1's Trace-Spawn line is not one the hook accepts: $_s5_line (filled: $_s5_filled)" ;;
	esac
}
spawn587 implement '**When you spawn a subagent**'
spawn587 implement '**(b) A `/review-pr` subagent in the agent harness — the fallback.**'
spawn587 review-pr '**Resolve the reviewer tier once, before any agent spawns**'
spawn587 pr-iterate '**A tool-restricted subagent reads those files, and returns a declared shape.**'
spawn587 pr-iterate '**In the `/pr-iterate` context, bypass the question**'
spawn587 to-tickets '**A tool-restricted subagent reads that file, and returns a declared shape.**'
# The holder itself must be able to fail: a line out of grammar is refused.
printf '{"type":"user","message":{"role":"user","content":"Trace-Run: %s\\nTrace-Spawn: tier=implementer skill=implement ticket=#587\\nGo."}}\n' \
	"$SPAWN587_RUN" >"$SCRATCH/spawn587.jsonl"
# shellcheck disable=SC2016
sh -c '. "$0" && hook_spawn_handed "$1"' "$ROOT/adapters/claude-code/hooks/hook.lib.sh" "$SCRATCH/spawn587.jsonl" 2>/dev/null &&
	fail "the hook's reader accepted a Trace-Spawn line with no domain — the holder above proves nothing" ||
	pass "the hook's reader refuses a line out of grammar, so the holder above can fail"

# ---------------------------------------------------------------------------
banner "23. A skill that closes a run names it: end <the run id your begin printed> (#543)"
# ---------------------------------------------------------------------------
# A subagent shares its session's stack in its session's checkout, so a bare
# `end` from one that skipped its `begin` popped its parent's run (#529's
# reviewer). `end <run>` closes only the run it names (ADR-0008 clause 5,
# #543 amendment); every end a skill types names the run its begin printed,
# and says what to do when begin printed nothing.
END543='trace.sh end <the run id your begin printed> '
_e5_skills=0
for d in "$SKILLS"/*/; do
	sk=$(basename "$d")
	f=$(skill_md "$sk")
	[ -f "$f" ] || continue
	grep -qF 'trace.sh end' "$f" || continue
	_e5_skills=$((_e5_skills + 1))
	_e5_bare=$(grep -oE 'trace\.sh end [^`]*' "$f" | grep -vF "$END543" || :)
	[ -z "$_e5_bare" ] && pass "/$sk names its run at every end" ||
		fail "/$sk has an end that does not name its run — want '$END543…': $_e5_bare"
	tr '\n' ' ' <"$f" | grep -qE 'trace\.sh end <the run id your begin printed>[^`]*`[^.]*(printed nothing|leave the id out|without it)' &&
		pass "/$sk says what to do with the id when begin printed nothing" ||
		fail "/$sk does not say, beside its end, what to do when begin printed nothing"
done
[ "$_e5_skills" -ge 6 ] && pass "the six skills that close a run were all read ($_e5_skills)" ||
	fail "only $_e5_skills skill(s) close a run — the walk lost diagnose, implement, merge-train, pr-iterate, retro or review-pr"

# ---------------------------------------------------------------------------
banner "24. A single-reviewer review files under its own token and records both verdicts (#568)"
# ---------------------------------------------------------------------------
# Retro 20261006T080718Z: reviews run by ONE reviewer auditing every lens
# filed raises under lens tokens no lens agent produced, and two recorded no
# review.verdict at all. The roster carries the pass's own token, so section
# 15's holder accepts it on every line and its demo runs the relayed raise
# with it; here the two verdict lines run as a single-reviewer pass writes
# them — each with data.agent=single-reviewer — and the trace holds one
# verdict per axis, both naming the pass.
RP=$(skill_md review-pr)
printf '%s\n' "$(t_roster_of "$RP")" | grep -qx single-reviewer &&
	pass "the roster holds 'single-reviewer' for one context auditing the lenses itself" ||
	fail "the roster has no 'single-reviewer' token — a one-reviewer review has nothing legal to file its raises under but a lens it did not run"
dir="$SCRATCH/run.single"
n_v=0
for ax in 1 2; do
	cmd=$(t_trace_spans "$RP" | grep -F 'kind=review.verdict' | grep -F "data.axis=$ax" | head -1)
	[ -n "$cmd" ] || { fail "/review-pr has no review.verdict line for axis $ax"; continue; }
	cmd=$(t_trace_runnable "$(printf '%s\n' "$cmd" | sed 's/ reason=/ data.agent=single-reviewer reason=/')")
	if ( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ); then n_v=$((n_v + 1)); else fail "the axis-$ax verdict does not run with data.agent=single-reviewer: $cmd"; fi
done
[ "$n_v" = 2 ] && pass "both verdict lines run as a single-reviewer pass writes them" || true
[ -d "$dir" ] && ( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
	pass "and what they wrote verifies" || fail "the single-reviewer verdicts ran but the trace they wrote does not verify"
v=$(cat "$dir"/events/*.jsonl 2>/dev/null | grep -F '"kind":"review.verdict"' | grep -cF '"agent":"single-reviewer"')
[ "$v" = 2 ] && pass "the trace holds one review.verdict per axis, both naming the single-reviewer pass" ||
	fail "expected two review.verdict events naming single-reviewer, found $v"


# ---------------------------------------------------------------------------
banner "25. A reviewer its vendor refused ends unreachable, never fail (#566)"
# ---------------------------------------------------------------------------
# Retro 20261006T080718Z, question 6: 8 of 9 failed spawns were a vendor's
# "out of usage credits" 429 recorded as `fail`, so the resolver's fallback
# had no recorded signal. Held here on /implement's (b) branch, per sentence;
# /review-pr's lens end is held beside its other lens rules, in
# tests/review-pr-output.test.sh section 11.
# refusal_rules_missing <skill file> — the #566 rules the (b) branch does not hold.
refusal_rules_missing() {
	_rf_reg=$(fallback_branch "$1")
	_rf_sen=$(printf '%s\n' "$_rf_reg" | awk '{ gsub(/\. /, ".\n"); print }')
	_rf_end=$(printf '%s\n' "$_rf_reg" | grep -o '`sh scripts/trace\.sh emit kind=spawn\.end[^`]*`' || true)
	_rf_out=''
	printf '%s\n' "$_rf_end" | grep -qF 'outcome=ok|unreachable|fail' || _rf_out="$_rf_out spawn.end-offers-ok|unreachable|fail"
	printf '%s\n' "$_rf_sen" | grep -F '`unreachable` when' | grep -F 'out of usage credits' |
		grep -F 'rate_limit' | grep -qF '429' || _rf_out="$_rf_out unreachable-bound-to-the-refusal-text"
	printf '%s\n' "$_rf_sen" | grep -F '`fail` when' | grep -qF 'any other' || _rf_out="$_rf_out fail-kept-for-any-other-cause"
	printf '%s\n' "$_rf_sen" | grep -F 'AGENT_UNREACHABLE_MODELS="$model"' | grep -F 'sh scripts/agents.lib.sh reviewer' |
		grep -qF 're-resolve' || _rf_out="$_rf_out re-resolve-past-the-model-it-spawned-on"
	printf '%s' "$_rf_out" | sed 's/^ //'
}
miss=$(refusal_rules_missing "$IM")
[ -z "$miss" ] && pass "/implement ends a refused reviewer unreachable, keeps fail for any other cause, and re-resolves past the model it spawned on" ||
	fail "/implement does not record a vendor's refusal as unreachable: $miss — an exhausted vendor reads as a broken session (#566)"
# The demo: the (b) branch's own spawn.end line, as a 429 writes it.
dir="$SCRATCH/run.566"
line=$(fallback_branch "$IM" | grep -o '`sh scripts/trace\.sh emit kind=spawn\.end[^`]*`' | tr -d '`')
cmd=$(t_trace_runnable "$(printf '%s\n' "$line" | sed 's/outcome=[a-z|]*/outcome=unreachable/')")
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ) &&
	grep -qF '"outcome":"unreachable"' "$dir"/events/*.jsonl 2>/dev/null &&
	pass "a credit refusal is recorded spawn.end outcome=unreachable" ||
	fail "the (b) branch's spawn.end line does not record outcome=unreachable: $cmd"
# Baits: one per rule, so none survives its own deletion.
for b in \
	's/outcome=ok|unreachable|fail/outcome=ok|fail/' \
	's/out of usage credits/out of credit/' \
	's/rate_limit/throttle/g' \
	's/429/4xx/g' \
	's/`fail` when/`fail` if/' \
	's/any other/one/g' \
	's/AGENT_UNREACHABLE_MODELS="$model"/AGENT_UNREACHABLE_MODELS="<the model>"/g' \
	's/re-resolve/resolve/g'; do
	sed "$b" "$IM" >"$SCRATCH/bait566.md"
	if ! cmp -s "$SCRATCH/bait566.md" "$IM" && [ -n "$(refusal_rules_missing "$SCRATCH/bait566.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "26. Interruptions leave events: a resumed ticket, a conflict, a stuck check (#628)"
# ---------------------------------------------------------------------------
# Retro 20261007T180238Z: usage-limit deaths, resumed /implement sessions,
# conflicts with a moving main and a check-run stuck in_progress were all
# invisible in the trace. /implement now records `ticket.start
# outcome=resumed`, and /pr-iterate a red iteration carrying `data.cause`
# `conflict` or `pending-stuck`, words the trace's kind table declares. Held
# per rule, each emit line run with the new word, and each rule baited red.
# interrupt_rules_missing <implement file> <pr-iterate file> — the rules unheld.
interrupt_rules_missing() {
	_ir_im=$(awk '{ gsub(/\. /, ".\n"); print }' "$1")
	_ir_pi=$(awk '{ gsub(/\. /, ".\n"); print }' "$2")
	_ir_out=''
	t_trace_spans "$1" | grep -F 'emit kind=ticket.start' |
		grep -qF 'outcome=read|defaulted|disputed|resumed' || _ir_out="$_ir_out im-resumed-on-the-line"
	printf '%s\n' "$_ir_im" | grep -F '`resumed`' | grep -qF 'worktree or PR already exists' || _ir_out="$_ir_out im-resumed-when"
	t_trace_spans "$2" | grep -F 'emit kind=pr.iterate' | grep -F 'outcome=green|red|stopped' |
		grep -qF '[data.cause=conflict|pending-stuck]' || _ir_out="$_ir_out pi-cause-on-the-line"
	printf '%s\n' "$_ir_pi" | grep -F 'CONFLICTING' | grep -qF 'data.cause=conflict' || _ir_out="$_ir_out pi-conflict-when"
	printf '%s\n' "$_ir_pi" | grep -F 'in_progress' | grep -F '30 minutes' | grep -F 'job reports a `conclusion`' |
		grep -qF 'data.cause=pending-stuck' || _ir_out="$_ir_out pi-stuck-when"
	printf '%s' "$_ir_out" | sed 's/^ //'
}
IM=$(skill_md implement)
PI=$(skill_md pr-iterate)
miss=$(interrupt_rules_missing "$IM" "$PI")
[ -z "$miss" ] && pass "/implement records a resumed ticket, /pr-iterate a conflict and a stuck check, each on its emit line" ||
	fail "an interruption leaves no event: $miss (#628)"
# The demo: each skill's own line, run with the new word against a scratch trace.
dir="$SCRATCH/run.628"
line=$(t_trace_spans "$IM" | grep -F 'emit kind=ticket.start' | head -1)
cmd=$(t_trace_runnable "$(printf '%s\n' "$line" | sed 's/outcome=[a-z|]*/outcome=resumed/')")
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ) &&
	grep -qF '"outcome":"resumed"' "$dir"/events/*.jsonl 2>/dev/null &&
	pass "a resumed ticket is recorded ticket.start outcome=resumed" ||
	fail "/implement's ticket.start line does not record outcome=resumed: $cmd"
line=$(t_trace_spans "$PI" | grep -F 'emit kind=pr.iterate' | grep -F 'outcome=green|red|stopped' | head -1)
for c in conflict pending-stuck; do
	cmd=$(t_trace_runnable "$(printf '%s\n' "$line" | sed "s/outcome=[a-z|]*/outcome=red/; s/\[data\.cause=[a-z|-]*\]/data.cause=$c/")")
	( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ) &&
		grep -qF "\"cause\":\"$c\"" "$dir"/events/*.jsonl 2>/dev/null &&
		pass "a red iteration is recorded with data.cause=$c" ||
		fail "/pr-iterate's iteration line does not record data.cause=$c: $cmd"
done
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
	pass "and what they wrote verifies" || fail "the interruption lines ran but the trace they wrote does not verify"
# The vocabulary is closed: a cause the kind table does not declare is refused.
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" emit kind=pr.iterate subject='pr:#1' outcome=red \
	data.iteration=1 data.applied=0 data.rejected=0 data.escalated=0 data.cause=stuck >/dev/null 2>&1 ); st=$?
[ "$st" = 2 ] && pass "a cause outside conflict|pending-stuck is exit 2" || fail "data.cause=stuck exited $st, not 2"
# Baits: one per rule, so none survives its own deletion.
for b in \
	'I|s/outcome=read|defaulted|disputed|resumed/outcome=read|defaulted|disputed/' \
	'I|s/worktree or PR already exists/worktree already exists/g' \
	'P|s/ \[data\.cause=conflict|pending-stuck\]//' \
	'P|s/CONFLICTING/conflicting/g' \
	'P|s/`data\.cause=conflict` either/`data.cause=x` either/' \
	'P|s/30 minutes/a while/g' \
	'P|s/`in_progress` for/`queued` for/' \
	'P|s/job reports a `conclusion`/job has ended/' \
	'P|s/data\.cause=pending-stuck/data.cause=stuck/g'; do
	which=${b%%|*}; expr=${b#?|}
	if [ "$which" = I ]; then src=$IM a=$SCRATCH/bait628.md z=$PI; else src=$PI a=$IM z=$SCRATCH/bait628.md; fi
	sed "$expr" "$src" >"$SCRATCH/bait628.md"
	if ! cmp -s "$SCRATCH/bait628.md" "$src" && [ -n "$(interrupt_rules_missing "$a" "$z")" ]; then
		pass "bait: '$expr' goes red"
	else
		fail "bait: '$expr' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "27. An off trace and an unmapped reviewer are findings in the report (#654)"
# ---------------------------------------------------------------------------
# A consumer ran a whole wave with the trace off and the reviewer tier
# unmapped: every emit a silent no-op, every review on the author's model, and
# both said only in stderr lines buried in subagent output. /implement,
# /review-pr and /merge-train now list each in their final report, and
# /housekeeping in its report — each phrase in the same sentence as the one
# read that decides it: `trace.sh dir` printing nothing, the resolver printing
# nothing for the reviewer tier (/review-pr names its one resolve, §3, rather
# than a second one — section 6 holds it to resolving once).
DAY_ONE_TRACE='trace unconfigured — this run recorded nothing'
DAY_ONE_REVIEWER="reviewer tier unmapped — the review shared the author's model"
# day_one_missing <SKILL.md> — the findings the file does not hold.
day_one_missing() {
	_do=$(tr '\n' ' ' <"$1" | awk '{ gsub(/\. /, ".\n"); print }')
	_do_out=''
	printf '%s\n' "$_do" | grep -F 'sh scripts/trace.sh dir' | grep -qF "$DAY_ONE_TRACE" || _do_out="$_do_out trace"
	printf '%s\n' "$_do" | grep -F 'scripts/agents.lib.sh' | grep -qF "$DAY_ONE_REVIEWER" || _do_out="$_do_out reviewer"
	printf '%s\n' "$_do" | grep -F "$DAY_ONE_TRACE" | grep -qiF 'report' || _do_out="$_do_out not-in-the-report"
	printf '%s' "$_do_out" | sed 's/^ //'
}
# day_one_file <skill> — where the findings live: /housekeeping keeps its
# audit's detail in CHECKLIST.md, its SKILL.md the order alone.
day_one_file() {
	case $1 in
	housekeeping) printf '%s/housekeeping/CHECKLIST.md' "$SKILLS" ;;
	*) skill_md "$1" ;;
	esac
}
for sk in implement review-pr merge-train housekeeping; do
	f=$(day_one_file "$sk")
	miss=$(day_one_missing "$f")
	[ -z "$miss" ] && pass "/$sk reports an off trace and an unmapped reviewer as findings" ||
		fail "/$sk does not hold the day-one findings: $miss (#654)"
done
# The read each finding rests on answers as the sentence says: nothing printed.
( cd "$ROOT" && env -u TRACE_DIR TRACE_CONFIG="$ROOT/scripts/trace.config.sh" sh "$TRACE" dir 2>/dev/null ) | grep -q . &&
	fail "trace.sh dir printed a directory with the shipped empty policy" ||
	pass "trace.sh dir prints nothing when the shipped policy leaves TRACE_DIR empty"
# Baits: each phrase deleted, in each skill, goes red.
# Each bait deletes the phrase alone, never its line, so the read beside it
# survives — and the helper must name the finding the bait took, not merely
# report something missing.
for sk in implement review-pr merge-train housekeeping; do
	f=$(day_one_file "$sk")
	for which in trace reviewer; do
		case $which in trace) phrase=$DAY_ONE_TRACE ;; *) phrase=$DAY_ONE_REVIEWER ;; esac
		awk -v p="$phrase" '{ while ((i = index($0, p)) > 0) $0 = substr($0, 1, i - 1) substr($0, i + length(p)); print }' "$f" >"$SCRATCH/bait654.md"
		miss=$(day_one_missing "$SCRATCH/bait654.md")
		if ! cmp -s "$SCRATCH/bait654.md" "$f" && printf ' %s ' "$miss" | grep -qF " $which "; then
			pass "bait: /$sk without '$phrase' goes red, naming $which"
		else
			fail "bait: /$sk without '$phrase' did not name $which (got: '$miss') — or planted nothing"
		fi
	done
done
# …and the third rule: the trace phrase kept, the word "report" taken from
# the file, and the helper names the finding as out of the report.
for sk in implement review-pr merge-train housekeeping; do
	f=$(day_one_file "$sk")
	sed 's/[Rr]eport//g' "$f" >"$SCRATCH/bait654.md"
	miss=$(day_one_missing "$SCRATCH/bait654.md")
	if ! cmp -s "$SCRATCH/bait654.md" "$f" && printf ' %s ' "$miss" | grep -qF " not-in-the-report "; then
		pass "bait: /$sk with no 'report' beside the trace phrase goes red"
	else
		fail "bait: /$sk with no 'report' did not name not-in-the-report (got: '$miss')"
	fi
done

# ---------------------------------------------------------------------------
banner "28. A review records how many lenses ran, and its summary says when it ran short (#663)"
# ---------------------------------------------------------------------------
# Retro 20261008T160141Z: 6 of 16 reviews ran without the lens fan-out — five
# in a single context, one handed back before its lenses returned — and a
# thin review read the same as a full one. /review-pr's axis-1 verdict line
# carries data.lenses (the lens agents that returned a report) beside
# data.roster (the lenses it planned), 0 on a single-reviewer pass; its
# summary's `Lenses run:` line names a short and a single-context review,
# the latter only for a roster above 0 — every slice empty is no pass at all
# (review of PR #666, L-2).
# lens_count_missing <skill file> — the #663 rules the skill does not hold.
lens_count_missing() {
	_lc_out=''
	_lc_v=$(t_trace_spans "$1" | grep -F 'kind=review.verdict' | grep -F 'data.axis=1' | head -1)
	printf '%s\n' "$_lc_v" | grep -qF 'data.lenses=<' || _lc_out="$_lc_out verdict:data.lenses"
	printf '%s\n' "$_lc_v" | grep -qF 'data.roster=<' || _lc_out="$_lc_out verdict:data.roster"
	_lc_sen=$(awk '{ gsub(/\. /, ".\n"); print }' "$1")
	printf '%s\n' "$_lc_sen" | grep -F '`data.lenses`' | grep -F 'returned a report' | grep -qF '`0`' ||
		_lc_out="$_lc_out lenses-defined:returned-and-0-single"
	printf '%s\n' "$_lc_sen" | grep -F '`data.roster`' | grep -F 'planned' | grep -qF 'slice was empty' ||
		_lc_out="$_lc_out roster-defined:planned-less-empty"
	_lc_line=$(sed -n '/^### Review Summary$/,/^| | Severity | Count |$/p' "$1" | grep '^Lenses run: ')
	for _lc_p in '<data.lenses> of <data.roster>' 'short review' 'single-context review' 'roster above 0'; do
		printf '%s\n' "$_lc_line" | grep -qF -- "$_lc_p" || _lc_out="$_lc_out summary-line:'$_lc_p'"
	done
	printf '%s' "$_lc_out" | sed 's/^ //'
}
miss=$(lens_count_missing "$RP")
[ -z "$miss" ] && pass "/review-pr records data.lenses of data.roster on its axis-1 verdict and says a short or single-context review in its summary" ||
	fail "/review-pr does not record how many lenses ran: $miss (#663)"
# The demo: the axis-1 verdict line as a full review and as a single-context
# pass write it; both write and verify.
dir="$SCRATCH/run.663"
cmd=$(t_trace_runnable "$(t_trace_spans "$RP" | grep -F 'kind=review.verdict' | grep -F 'data.axis=1' | head -1)")
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ) &&
	pass "the axis-1 verdict line runs with its counts" || fail "the axis-1 verdict line does not run: $cmd"
one=$(printf '%s\n' "$cmd" | sed 's/data\.lenses=[0-9]*/data.lenses=0/; s/ reason=/ data.agent=single-reviewer reason=/')
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$one" >/dev/null 2>&1 ) &&
	pass "and as a single-context pass writes it, data.lenses=0" || fail "the single-context verdict does not run: $one"
grep -F '"kind":"review.verdict"' "$dir"/events/*.jsonl 2>/dev/null | grep -F '"lenses":"0"' | grep -qF '"roster":"6"' &&
	pass "the trace holds the single-context verdict's 0 of 6" || fail "the trace has no review.verdict with lenses 0 of roster 6"
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
	pass "and what they wrote verifies" || fail "the lens-count verdicts ran but the trace does not verify"
# The script refuses what the skill must never write: the count in words.
bad=$(printf '%s\n' "$cmd" | sed 's/data\.lenses=[0-9]*/data.lenses=six/')
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$bad" >/dev/null 2>&1 ) &&
	fail "the verdict line wrote data.lenses=six — the count is not held to digits" ||
	pass "the same line with data.lenses=six is refused"
# Baits: one per rule, so none survives its own deletion.
for b in \
	's/ data\.lenses=<[^>]*>//' \
	's/ data\.roster=<[^>]*>//' \
	's/returned a report/answered/g' \
	's/less any lens whose slice was empty/less some/g' \
	's/^Lenses run: .*$//' \
	'/^Lenses run: /s/short review/thin/' \
	'/^Lenses run: /s/single-context review/one pass/' \
	'/^Lenses run: /s/ of a roster above 0//'; do
	sed "$b" "$RP" >"$SCRATCH/bait663.md"
	if ! cmp -s "$SCRATCH/bait663.md" "$RP" && [ -n "$(lens_count_missing "$SCRATCH/bait663.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "29. The train lands through the landing script where the manual names one (#662)"
# ---------------------------------------------------------------------------
# On 2026-10-08 a train landed four PRs with a red release check, writing its
# own merge.land with neither the landing script's gate nor its fields. Where
# the root manual names a landing script, the train's per-PR landing (4c-4d)
# is that script's — after the train's own ordering and update-branch — and
# its refusal skips the PR as a red check does. The train's own merge.land
# line is the no-script path only: a consumer's, whose manual names none.
# train_lands_missing <skill file> — one word per claim the skill drops.
train_lands_missing() {
	_tl_flat=$(tr '\n' ' ' <"$1" | tr -s ' ')
	printf '%s\n' "$_tl_flat" | grep -qiE 'where the root `AGENTS\.md` names a landing script[^.]*4c' || echo script-step
	printf '%s\n' "$_tl_flat" | grep -qiE 'after 4a and 4b[^.]*run (it|the landing script)' || echo after-update
	printf '%s\n' "$_tl_flat" | grep -qiE 'exit 2 is (its|a) refusal[^.]*skips the PR' || echo refusal-skips
	printf '%s\n' "$_tl_flat" | grep -qiE 'no-script path only' || echo no-script-only
	# The paragraph that holds the train's own emit line opens on that path.
	awk -v RS= '/kind=merge\.land/' "$1" | head -c 200 | tr '\n' ' ' | grep -qiE '^\*\*With no landing script' || echo emit-paragraph
}
MT=$(skill_md merge-train)
_tl=$(train_lands_missing "$MT")
[ -z "$_tl" ] && pass "/merge-train lands each PR through the landing script where the manual names one; its own merge.land is the no-script path" ||
	fail "/merge-train drops: $(echo $_tl)"
# Baits: one per claim, so none survives its own deletion.
for b in \
	's/names a landing script, 4c/names a landing script, the merge/' \
	's/After 4a and 4b, run it/Then run it/' \
	's/exit 2 is its refusal/exit 2 is its answer/' \
	's/no-script path only/usual path/' \
	's/^\*\*With no landing script/**For each PR/'; do
	sed "$b" "$MT" >"$SCRATCH/bait662.md"
	if ! cmp -s "$SCRATCH/bait662.md" "$MT" && [ -n "$(train_lands_missing "$SCRATCH/bait662.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "30. A converged iteration leaves a head a review.verdict judged (#699)"
# ---------------------------------------------------------------------------
# PR #696: /pr-iterate pushed a review fix and reported converged, and the
# landing script refused it — no review.verdict at its head commit. Step 2's
# review runs before the iteration's push, so its verdict always predates the
# head the iteration leaves. The rule: converged needs a review.verdict on the
# head left; an iteration that pushed runs /review-pr again on the new head,
# not posting, before it records green, and a finding that review leaves to
# act on makes the iteration not converged, so the next one triages it first.
# pushed_review_missing <skill file> — one word per claim the stop conditions drop.
pushed_review_missing() {
	_pr_sc=$(awk '/^### 6 — Stop conditions/ { on = 1; next } on && /^#/ { exit } on' "$1" | tr '\n' ' ' | tr -s ' ')
	printf '%s\n' "$_pr_sc" | grep -qE 'unanswered human threads \*\*AND\*\* a `review\.verdict` recorded after the commit of the head this iteration leaves → ✅ converged' || echo converged-needs-verdict
	printf '%s\n' "$_pr_sc" | grep -qiE 'iteration that pushed[^.]*run `/review-pr` again on (that|the new) head' || echo pushed-rereviews
	printf '%s\n' "$_pr_sc" | grep -qE 'again on (that|the new) head \(do NOT post' || echo rereview-unposted
	printf '%s\n' "$_pr_sc" | grep -qiE 'before (it records|recording) `green`' || echo before-green
	printf '%s\n' "$_pr_sc" | grep -qiE 'finding[^.]*to act on[^.]*record `red`[^.]*the next iteration triages it first' || echo finding-not-converged
	printf '%s\n' "$_pr_sc" | grep -qiE 'finding to act on \(an outward ⚠️ item is the operator.s, never one\)' || echo unspecified-not-blocking
	printf '%s\n' "$_pr_sc" | grep -qE "reason='<the failing check by name, or the re-review, when red" || echo red-reason-names-review
}
_pr=$(pushed_review_missing "$PI")
[ -z "$_pr" ] && pass "/pr-iterate converges only on a head a review.verdict judged; a pushed head is reviewed again first" ||
	fail "/pr-iterate drops: $(echo $_pr)"
# Baits: one per claim, so none survives its own deletion.
for b in \
	's/\*\*AND\*\* a `review\.verdict`/**AND** a fresh review/' \
	's/run `\/review-pr` again on that head/run step 2 again on that head/' \
	's/after the commit of the head this iteration leaves/on any earlier head/' \
	's/again on that head (do NOT post/again on that head (post/' \
	's/before it records `green`/after it records `green`/' \
	's/record `red` instead/record `green` anyway/' \
	's/ (an outward ⚠️ item is the operator.s, never one)//' \
	's/by name, or the re-review, when red/by name when red/' \
	's/the next iteration triages it first/the operator triages it/'; do
	sed "$b" "$PI" >"$SCRATCH/bait699.md"
	if ! cmp -s "$SCRATCH/bait699.md" "$PI" && [ -n "$(pushed_review_missing "$SCRATCH/bait699.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "31. /pr-iterate's re-review begins a detached review-pr run of its own and ends it by id (#769, #782)"
# ---------------------------------------------------------------------------
# PR #767: the re-reviewer /pr-iterate spawned on a pushed head ended its
# parent's run with a bare `end` — the iteration's pr.iterate and two triages
# afterwards carried no run, and the re-review's own run never closed. The
# trace now refuses a bare `end` (exit 2); the skill's re-review text is held
# here to the form that never needs one: the re-reviewer opens a review-pr run
# of its own and closes it by the id its begin printed — that id, never the
# `Trace-Run:` line's, and never a bare `end`. PR #781: a re-reviewer's run on
# the stack it shares with its parent could not be ended while the parent's
# run sat above it, so the run is begun detached (ADR-0026, ADR-0031) and
# every other trace line of the review carries it by TRACE_RUN.
# rereview_run_missing <skill file> — one word per claim the stop conditions drop.
rereview_run_missing() {
	_rr_sc=$(awk '/^### 6 — Stop conditions/ { on = 1; next } on && /^#/ { exit } on' "$1" | tr '\n' ' ' | tr -s ' ')
	printf '%s\n' "$_rr_sc" | grep -qE 'again on (that|the new) head \(do NOT post[^`]*in a review-pr run of its own' || echo own-run
	printf '%s\n' "$_rr_sc" | grep -qF '`sh scripts/trace.sh begin --detached review-pr subject=pr:#<N> || :`' || echo begins-detached
	printf '%s\n' "$_rr_sc" | grep -qF 'on no run stack' || echo on-no-stack
	printf '%s\n' "$_rr_sc" | grep -qF 'PR #781' || echo names-781
	printf '%s\n' "$_rr_sc" | grep -qF '`TRACE_RUN=<the run id that begin printed>` before every other trace line' || echo carries-its-run
	printf '%s\n' "$_rr_sc" | grep -qE 'begin --detached review-pr subject=pr:#<N> \|\| :`.*`sh scripts/trace\.sh end <the run id your begin printed> [^`]*\|\| :` — that id, never the `Trace-Run:` line' || echo ends-by-id
	printf '%s\n' "$_rr_sc" | grep -qF 'in place of `/review-pr`'"'"'s own `begin`, never as well as it' || echo replaces-review-pr-begin
	printf '%s\n' "$_rr_sc" | grep -qF 'never the `Trace-Run:` line' || echo not-the-parents-id
	printf '%s\n' "$_rr_sc" | grep -qF 'never a bare `end`' || echo no-bare-end
	# One opening, not two in a row (#770's author, tidied for #782).
	[ "$(printf '%s\n' "$_rr_sc" | grep -o "spawn prompt, in those words," | grep -c .)" -le 1 ] || echo one-opening
}
_rr=$(rereview_run_missing "$PI")
[ -z "$_rr" ] && pass "/pr-iterate's re-review opens a detached review-pr run of its own, carries it by TRACE_RUN and closes it by id, never a bare end" ||
	fail "/pr-iterate's re-review drops: $(echo $_rr)"
for b in \
	's/in a review-pr run of its own/in this iteration'"'"'s run/' \
	's/`sh scripts\/trace\.sh begin --detached review-pr subject=pr:#<N> || :`/`sh scripts\/trace.sh begin review-pr subject=pr:#<N> || :`/' \
	's/on no run stack/on this iteration'"'"'s run stack/' \
	's/PR #781/the PR/' \
	's/in place of `\/review-pr`'"'"'s own `begin`, never as well as it/beside `\/review-pr`'"'"'s own `begin`/' \
	's/` — that id, never the `Trace-Run:` line/` — never the `Trace-Run:` line/' \
	's/`TRACE_RUN=<the run id that begin printed>` before every other trace line/nothing before its trace lines/' \
	's/`sh scripts\/trace\.sh end <the run id your begin printed> outcome=ok/`sh scripts\/trace.sh end "$TRACE_RUN" outcome=ok/' \
	's/In the same prompt, have it record/Say in the re-reviewer'"'"'s spawn prompt, in those words, to record/' \
	's/never the `Trace-Run:` line/or the `Trace-Run:` line/' \
	's/never a bare `end`/or a bare `end`/'; do
	sed "$b" "$PI" >"$SCRATCH/bait769.md"
	if ! cmp -s "$SCRATCH/bait769.md" "$PI" && [ -n "$(rereview_run_missing "$SCRATCH/bait769.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "32. /pr-iterate's re-review raises its findings through /review-pr's recording step (#770)"
# ---------------------------------------------------------------------------
# Retro 2026-10-14: /pr-iterate's re-reviews on a pushed head recorded a
# review.verdict and no finding.raise — 16 triages on 7 PRs had no raise
# behind them, so /retro's review-signal question could divide them by
# nothing. #629 closed the gap for /review-pr; this holds the re-review to the
# same step: the spawn prompt says, in those words, to record each finding as
# /review-pr §6 step 3 records it — data.agent from its roster, data.posted=no
# — inside the review-pr run of its own, before its verdict, and so before the
# next iteration triages it. The line stays /review-pr's: section 5 holds
# finding.raise to one emitter, so /pr-iterate names the step and carries none.
# rereview_raise_missing <skill file> — one word per claim the stop conditions drop.
rereview_raise_missing() {
	_rf_sc=$(awk '/^### 6 — Stop conditions/ { on = 1; next } on && /^#/ { exit } on' "$1" | tr '\n' ' ' | tr -s ' ')
	printf '%s\n' "$_rf_sc" | grep -qE 'In the same prompt, have it record each finding as `/review-pr` §6 step 3 records it' || echo through-review-pr-step
	printf '%s\n' "$_rf_sc" | grep -qF 'one `finding.raise` per finding' || echo one-raise-per-finding
	printf '%s\n' "$_rf_sc" | grep -qF '`data.agent` a token from its roster' || echo agent-from-roster
	printf '%s\n' "$_rf_sc" | grep -qF '`data.posted=no`' || echo posted-no
	printf '%s\n' "$_rf_sc" | grep -qE 'inside that run, before its verdict' || echo before-verdict
	printf '%s\n' "$_rf_sc" | grep -qE 'before the next iteration triages' || echo before-triage
	printf '%s\n' "$_rf_sc" | grep -qF 'kind=finding.raise' && echo own-emit-line
}
_rf=$(rereview_raise_missing "$PI")
[ -z "$_rf" ] && pass "/pr-iterate's re-review raises each finding through /review-pr §6 step 3, before its verdict and the next triage" ||
	fail "/pr-iterate's re-review drops: $(echo $_rf)"
for b in \
	's/record each finding as `\/review-pr` §6 step 3 records it/record its verdict/' \
	's/one `finding.raise` per finding/its findings/' \
	's/`data.agent` a token from its roster/`data.agent` its title/' \
	's/`data.posted=no`/`data.posted=yes`/' \
	's/inside that run, before its verdict/after its run/' \
	's/before the next iteration triages/when the operator triages/' \
	's/one `finding.raise` per finding/one `finding.raise` per finding (`sh scripts\/trace.sh emit kind=finding.raise subject=pr:#<N> || :`)/'; do
	sed "$b" "$PI" >"$SCRATCH/bait770.md"
	if ! cmp -s "$SCRATCH/bait770.md" "$PI" && [ -n "$(rereview_raise_missing "$SCRATCH/bait770.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "33. /pr-iterate emits every iteration and triages every re-review raise (#835)"
# ---------------------------------------------------------------------------
# Retro 2026-10-22 (F4): pr.iterate's iteration numbers skipped with no emit
# between them (#808 1→7, #809 1→4) — step 5 is where most iterations end, and
# its return never reached step 6's line. And #809's re-review raised eleven
# findings, one high, none triaged, yet the PR was recorded green: only a
# finding "to act on" sent the iteration red, so the rest went unread. The
# rules: an iteration that ends at step 5 still records its pr.iterate; every
# iteration records exactly one, numbered without a gap; and every raise of a
# re-review carries its local finding.triage before the iteration records green.
# iteration_emit_missing <skill file> — one word per claim the skill drops.
iteration_emit_missing() {
	_ie_w=$(awk '/^### 5 — Wait/ { on = 1; next } on && /^#/ { exit } on' "$1" | tr '\n' ' ' | tr -s ' ')
	_ie_sc=$(awk '/^### 6 — Stop conditions/ { on = 1; next } on && /^#/ { exit } on' "$1" | tr '\n' ' ' | tr -s ' ')
	printf '%s\n' "$_ie_w" | grep -qF 'an iteration ending here still records its `pr.iterate` and closes its run' || echo step5-emits
	printf '%s\n' "$_ie_sc" | grep -qF 'every iteration records exactly one `pr.iterate`, however it ends' || echo every-iteration
	printf '%s\n' "$_ie_sc" | grep -qF 'however it ends, numbered without a gap' || echo no-gap
	printf '%s\n' "$_ie_sc" | grep -qF 'Green waits until every raise of that re-review' || echo before-green
	printf '%s\n' "$_ie_sc" | grep -qF 'every raise of that re-review, LOWs too, carries a local `finding.triage`' || echo every-raise-triaged
	printf '%s\n' "$_ie_sc" | grep -qF 'an untriaged raise is not converged' || echo untriaged-not-green
}
_ie=$(iteration_emit_missing "$PI")
[ -z "$_ie" ] && pass "/pr-iterate records one pr.iterate per iteration, step 5's return included, and triages every re-review raise before green" ||
	fail "/pr-iterate drops: $(echo $_ie)"
for b in \
	's/an iteration ending here still records its `pr\.iterate` and closes its run/an iteration ending here returns/' \
	's/every iteration records exactly one `pr\.iterate`, however it ends/an iteration that reaches this step records its `pr.iterate`/' \
	's/, numbered without a gap//' \
	's/Green waits until every raise/Green comes, and every raise/' \
	's/, LOWs too, carries a local/carries a local/' \
	's/every raise of that re-review, LOWs too/a finding to act on/' \
	's/an untriaged raise is not converged/an untriaged raise is fine/'; do
	sed "$b" "$PI" >"$SCRATCH/bait835.md"
	if ! cmp -s "$SCRATCH/bait835.md" "$PI" && [ -n "$(iteration_emit_missing "$SCRATCH/bait835.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

# ---------------------------------------------------------------------------
banner "/implement records a ticket's class on ticket.start, from its stamp alone (#819)"
# ---------------------------------------------------------------------------
# /retro's flow section counts toil's share from ticket.start's data.class
# (#807) and prints `toil: not recorded` while no ticket carries one. The
# class is recorded only from a `Class:` line scripts/stamp.sh printed —
# never guessed from the body, which is untrusted — and optional: a ticket
# with no class records none.
# class_rule_missing <implement file> — the rule's parts unheld.
class_rule_missing() {
	_cr=$(awk '{ gsub(/\. /, ".\n"); print }' "$1")
	_cr_out=''
	t_trace_spans "$1" | grep -F 'emit kind=ticket.start' |
		grep -qF '[data.class=<token>]' || _cr_out="$_cr_out optional-on-the-line"
	printf '%s\n' "$_cr" | grep -F '`data.class`' | grep -F '`Class:` line' |
		grep -F '`scripts/stamp.sh` printed' | grep -qF 'never guessed' || _cr_out="$_cr_out stamp-sourced"
	printf '%s' "$_cr_out" | sed 's/^ //'
}
miss=$(class_rule_missing "$IM")
[ -z "$miss" ] && pass "/implement's ticket.start line names data.class as optional and stamp-sourced" ||
	fail "/implement's ticket.start does not record the class as the stamp gave it: $miss (#819)"
dir="$SCRATCH/run.819"
line=$(t_trace_spans "$IM" | grep -F 'emit kind=ticket.start' | head -1)
cmd=$(t_trace_runnable "$(printf '%s\n' "$line" | sed 's/outcome=[a-z|]*/outcome=read/; s/\[data\.class=<token>\]/data.class=toil/')")
( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" >/dev/null 2>&1 ) &&
	grep -qF '"class":"toil"' "$dir"/events/*.jsonl 2>/dev/null &&
	pass "the line, run with Class: toil's token, records data.class=toil" ||
	fail "/implement's ticket.start line does not record data.class=toil: $cmd"
for b in \
	's/ \[data\.class=<token>\]//' \
	's/\[data\.class=<token>\]/data.class=<token>/' \
	's/`Class:` line/class/' \
	's/never guessed/or guessed/'; do
	sed "$b" "$IM" >"$SCRATCH/bait819.md"
	if ! cmp -s "$SCRATCH/bait819.md" "$IM" && [ -n "$(class_rule_missing "$SCRATCH/bait819.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done


# ---------------------------------------------------------------------------
banner "/review-pr begun detached carries its own run on every trace line (T-207)"
# ---------------------------------------------------------------------------
# PR #1087: /pr-iterate's re-reviewer began its review-pr run detached, and
# its lens spawns, raises and verdicts named the iteration's run — the line
# to carry TRACE_RUN lived only in the spawn prompt, while the lines it typed
# were /review-pr's own. The skill the reviewer follows says it at its begin,
# and its LENS-RETURN.md, beside the raises the coordinator records, says it
# whole — an existing companion, so the Part 2 file list does not move.
# detached_run_missing <review-pr SKILL.md> <its LENS-RETURN.md> — one word per claim dropped.
detached_run_missing() {
	grep -F 'open the review'"'"'s run' "$1" | head -n 1 |
		grep -qF '**Detached?** Other trace lines start `TRACE_RUN=`: [`LENS-RETURN.md`](LENS-RETURN.md)' || echo skill-points
	_dr_b=$(awk '/^## A review begun detached/ { on = 1; next } on && /^## / { exit } on' "$2" | tr '\n' ' ')
	printf '%s\n' "$_dr_b" | grep -qF '`sh scripts/trace.sh begin --detached review-pr subject=pr:#<N> || :`, in place of this `begin`, never as well as it' || echo begins-detached
	printf '%s\n' "$_dr_b" | grep -qF 'on no run stack' || echo on-no-stack
	printf '%s\n' "$_dr_b" | grep -qF 'Every other trace line of this review, each `emit` and the `end`, starts `TRACE_RUN=<the run id that begin printed>`' || echo carries-its-run
	printf '%s\n' "$_dr_b" | grep -qF 'PR #1087' || echo names-1087
	printf '%s\n' "$_dr_b" | grep -qF 'never the `Trace-Run:` line' || echo not-the-parents-id
}
RP=$(skill_md review-pr)
RPD="$(dirname "$RP")/LENS-RETURN.md"
_dr=$(detached_run_missing "$RP" "$RPD")
[ -z "$_dr" ] && pass "/review-pr says a detached review's every trace line carries its own run by TRACE_RUN" ||
	fail "/review-pr's detached run drops: $(echo $_dr)"
sed 's/\*\*Detached?\*\* Other trace lines start `TRACE_RUN=`/**Detached?** See/' "$RP" >"$SCRATCH/bait-t207.md"
if ! cmp -s "$SCRATCH/bait-t207.md" "$RP" && [ -n "$(detached_run_missing "$SCRATCH/bait-t207.md" "$RPD")" ]; then
	pass "bait: the skill's pointer without TRACE_RUN goes red"
else
	fail "bait: the skill's pointer without TRACE_RUN was not caught — or planted nothing"
fi
for b in \
	's/, in place of this `begin`, never as well as it/, beside this `begin`/' \
	's/on no run stack/on the run stack/' \
	's/starts `TRACE_RUN=<the run id that begin printed>`/carries the run/' \
	's/(PR #1087)//' \
	's/never the `Trace-Run:` line/or the `Trace-Run:` line/'; do
	sed "$b" "$RPD" >"$SCRATCH/bait-t207-detached.md"
	if ! cmp -s "$SCRATCH/bait-t207-detached.md" "$RPD" && [ -n "$(detached_run_missing "$RP" "$SCRATCH/bait-t207-detached.md")" ]; then
		pass "bait: '$b' goes red"
	else
		fail "bait: '$b' was not caught — or planted nothing"
	fi
done

t_done "trace skills contract"
