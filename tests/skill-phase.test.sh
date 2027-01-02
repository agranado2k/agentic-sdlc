#!/bin/sh
# tests/skill-phase.test.sh — every skill declares the PHASE of work it is,
# and one command runs a skill on the model that phase maps to.
#
# The tier on a ticket says how much judgement that ticket is worth. It says
# nothing about the skill doing the work, so a session running `/review-pr`
# and one running `/to-tickets` resolved the same model even though the two
# are opposite kinds of work. A phase is that missing fact, and it belongs to
# the SKILL rather than to this repo: it is a claim about the work, not about
# a vendor's roster, so it ships in the skill's own frontmatter (a `metadata`
# key the Agent Skills specification already defines) and every consumer maps
# it onto their own models.
#
# What is asserted here: every shipped skill declares a phase; the vocabulary
# is closed and each phase resolves to a tier the resolver accepts (with
# `tester` the one that carries a domain, because the tier vocabulary is
# closed and a tester is implementer work on a different medium); and
# scripts/skill-dispatch.kit.sh turns a skill name into the right resolve.
#
# NOT simulable here: actually running another vendor's CLI. --dry-run is the
# seam, the same one tests/agent-dispatch.test.sh uses.
#
# Usage: sh tests/skill-phase.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

cd "$ROOT" || exit 2

DISPATCH="$ROOT/scripts/skill-dispatch.kit.sh"

# phase_of <skill dir> — the metadata.phase value, or empty.
phase_of() {
	awk '
		NR == 1 && /^---/ { fm = 1; next }
		fm && /^---/ { exit }
		fm && /^metadata:/ { in_meta = 1; next }
		in_meta && /^[A-Za-z]/ { in_meta = 0 }
		in_meta && /^[ \t]+phase:/ { sub(/^[ \t]+phase:[ \t]*/, ""); print; exit }
	' "$1/SKILL.md"
}

# ---------------------------------------------------------------------------
banner "1. Every shipped skill declares a phase, from a closed vocabulary"
# ---------------------------------------------------------------------------
# The five words are the four tiers plus `tester`. `tester` is not a fifth
# tier — the tier vocabulary is closed and widening it is a resolver change,
# a manual change and a release — it is implementer work whose medium is a
# test, which is what the domain axis is for.
PHASES="planner implementer tester mechanical reviewer"
declared=0
for d in .agents/skills/*/; do
	[ -f "$d/SKILL.md" ] || continue
	s=$(basename "$d")
	p=$(phase_of "$d")
	if [ -z "$p" ]; then
		fail "$s declares no metadata.phase — a session running it cannot resolve the model its work deserves"
		continue
	fi
	case " $PHASES " in
	*" $p "*)
		declared=$((declared + 1))
		pass "$s is $p work"
		;;
	*) fail "$s declares phase '$p', which is not one of: $PHASES" ;;
	esac
done
[ "$declared" -ge 17 ] && pass "$declared skills carry a phase" ||
	fail "only $declared skills carry a phase — the roster has more than that"

# A vocabulary nothing spans is a vocabulary nobody thought about: the kit's
# own chain runs every phase, so every phase must appear at least once.
for p in $PHASES; do
	n=0
	for d in .agents/skills/*/; do
		[ "$(phase_of "$d")" = "$p" ] && n=$((n + 1))
	done
	[ "$n" -gt 0 ] && pass "some skill is $p work ($n)" ||
		fail "no skill declares phase '$p' — either the word is dead or a skill is mislabelled"
done

# ---------------------------------------------------------------------------
banner "2. The frontmatter stays what the specification allows"
# ---------------------------------------------------------------------------
# metadata is one of the specification's own keys, so declaring a phase costs
# no vendor lock-in — but a typo in the block would silently read as no phase
# at all, so the helper that guards the key set runs over every skill here.
for d in .agents/skills/*/; do
	[ -f "$d/SKILL.md" ] || continue
	t_assert_skill_frontmatter "$d" >/dev/null 2>&1 || fail "$(basename "$d"): frontmatter is not specification-clean"
done
pass "every skill's frontmatter uses only the specification's keys"

# ---------------------------------------------------------------------------
banner "3. A phase resolves to a tier the resolver accepts"
# ---------------------------------------------------------------------------
[ -f "$DISPATCH" ] && pass "scripts/skill-dispatch.kit.sh exists" || {
	fail "scripts/skill-dispatch.kit.sh is missing — the phase is declared and nothing reads it"
	t_done "skill phases"
}
for p in $PHASES; do
	t_exec sh "$DISPATCH" --phase-tier "$p"
	case "$p" in
	tester) want="implementer tests" ;;
	*) want="$p" ;;
	esac
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$want" ] &&
		pass "phase '$p' resolves to tier '$want'" ||
		fail "phase '$p' resolved '$T_OUT' (status $T_STATUS), expected '$want'"
done
t_exec sh "$DISPATCH" --phase-tier not-a-phase
[ "$T_STATUS" = 2 ] && pass "an unknown phase is a usage error, not a guess" ||
	fail "an unknown phase exited $T_STATUS, expected 2"

# ---------------------------------------------------------------------------
banner "4. A skill name resolves to its own phase's model"
# ---------------------------------------------------------------------------
# The whole point: one command, and the session need not know which tier a
# skill is. --dry-run is the seam; nothing else here runs another vendor's CLI.
t_exec sh "$DISPATCH" --tier-of /review-pr
[ "$T_OUT" = reviewer ] && pass "/review-pr is reviewer work, by its own declaration" ||
	fail "/review-pr resolved tier '$T_OUT'"
t_exec sh "$DISPATCH" --tier-of /tdd
[ "$T_OUT" = "implementer tests" ] && pass "/tdd is tester work, carried as the tests domain" ||
	fail "/tdd resolved tier '$T_OUT'"
t_exec sh "$DISPATCH" --tier-of to-tickets
[ "$T_OUT" = planner ] && pass "the leading slash is optional — 'to-tickets' resolves too" ||
	fail "'to-tickets' resolved tier '$T_OUT'"
t_exec sh "$DISPATCH" --tier-of /no-such-skill
[ "$T_STATUS" = 2 ] && pass "a skill that does not exist is a usage error" ||
	fail "an unknown skill exited $T_STATUS, expected 2"

# The dispatch itself needs the OTHER vendor's CLI on PATH, and the dispatcher
# checks that before it prints anything — even for a dry run, deliberately, so
# an uninstalled agent harness reports itself rather than surfacing as a shell
# "not found" mixed into a worker's output. CI has neither vendor's CLI, and a
# suite that made the kit's own tests depend on a third party being installed
# would be asserting the host, not the kit — and a check that is skipped where
# it is meant to run is a claim (hard rule 9). So the dispatch runs against a
# STUB agent harness, the way tests/agent-dispatch.test.sh already does: the
# whole path executes with nothing third-party installed, and the stub echoes
# what it was handed so the prompt can be asserted rather than inferred.
#
# The seam is the wrapper's own policy selection: $AGENT_HARNESS_SELF picks
# `scripts/agents.kit.<self>.config.sh`, resolved relative to the directory it
# runs in, so a scratch tree carrying that name IS the override. Nothing here
# touches the repo's policy files.
STUBTREE="$SCRATCH/stubtree"
mkdir -p "$STUBTREE/scripts"
cp "$ROOT/scripts/agents.kit.sh" "$ROOT/scripts/agents.lib.sh" "$ROOT/scripts/budget.lib.sh" \
	"$ROOT/scripts/agent-dispatch.sh" "$ROOT/scripts/skill-dispatch.kit.sh" "$ROOT/scripts/trace.sh" "$STUBTREE/scripts/"
cp -R "$ROOT/.agents" "$STUBTREE/.agents"
# The trace script rides along, as it does in the kit: the dispatcher checks a
# run id with its `id --check` (#746). Its twin names no directory, so nothing
# is recorded unless a leg points it at one, and puts this line back after.
TRACE_OFF="TRACE_DIR=''"
printf '%s\n' "$TRACE_OFF" >"$STUBTREE/scripts/trace.kit.config.sh"
STUB="$SCRATCH/stub-agent-harness"
cat >"$STUB" <<'STUB_EOF'
#!/bin/sh
echo "ARGV: $*"
echo "STDIN-BEGIN"
cat
echo "STDIN-END"
STUB_EOF
chmod +x "$STUB"
cat >"$STUBTREE/scripts/agents.kit.stub.config.sh" <<STUB_CFG
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$STUB --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_PLANNER='stub:model-for-planning'
AGENT_TIER_IMPLEMENTER='stub:model-for-building'
AGENT_TIER_IMPLEMENTER_TESTS='stub:model-for-testing'
AGENT_TIER_MECHANICAL='stub:model-for-mechanics'
AGENT_TIER_REVIEWER='stub:model-for-reviewing'
STUB_CFG
stub_dispatch() { t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$STUBTREE" AGENT_HARNESS_SELF=stub sh scripts/skill-dispatch.kit.sh "$@"; }

# staged_prompt — what the stub read on stdin, which is the prompt the worker
# would have received: the dispatcher's own stdout is the worker's.
staged_prompt() { printf '%s\n' "$T_OUT" | sed -n '/^STDIN-BEGIN$/,/^STDIN-END$/p'; }

# A reviewer-phase skill reaches the reviewer's model — and what arrives is
# NOT "Run /review-pr." (#266, PRD #261). That skill needs a `git fetch`, a
# forge call and a human at its last prompt, and a headless worker in another
# agent harness's default sandbox has none of the three: told to run it, every
# dispatched review came back with the same "no network" line and the session
# relayed the findings by hand. So for this one skill the dispatcher stages the
# worker contract, .agents/prompts/review-worker.md, with the caller's --prompt
# filling its %%SPEC%% slot — and that contract opens by telling the worker it
# is offline, so the budget goes on the diff rather than on discovering the
# sandbox.
stub_dispatch /review-pr --prompt 'review the branch'
if [ "$T_STATUS" = 0 ]; then
	pass "a dispatch of /review-pr runs end to end against a stub agent harness"
	printf '%s\n' "$T_OUT" | grep -q 'model-for-reviewing' &&
		pass "…on the model its reviewer phase resolves to" ||
		fail "…but not on the reviewer's model: $T_OUT"
	staged=$(staged_prompt)
	printf '%s\n' "$staged" | grep -q 'Run /review-pr\.' &&
		fail "…but the worker was told to run /review-pr, which needs a fetch, a forge and a human it does not have" ||
		pass "…and the prompt never tells the worker to run /review-pr itself"
	# The OPENING line, not a mention somewhere below: a worker that reads
	# "no network" after it has already tried three fetches got the fact late.
	first=$(printf '%s\n' "$staged" | sed '1d;$d' | grep -m1 .)
	case "$first" in
	*"no network"*) pass "…the staged prompt is the worker contract, and its first line says the worker has no network" ;;
	*) fail "…the staged prompt does not open by saying the worker is offline; it opens: '$first'" ;;
	esac
	printf '%s\n' "$staged" | grep -q 'no credentials' &&
		pass "…and that it has no credentials" ||
		fail "…and it never says the worker has no credentials"
	printf '%s\n' "$staged" | grep -q '^ *REVIEWED: ' &&
		pass "…and requires the REVIEWED line that names the commit it diffed" ||
		fail "…but the contract has no REVIEWED line — the session cannot tell a moved head from a missed commit"
	printf '%s\n' "$staged" | grep -q 'review the branch' &&
		pass "…with the caller's own prompt filling the contract's spec slot" ||
		fail "…and the caller's prompt was lost: $T_OUT"
else
	fail "a stub dispatch of /review-pr exited $T_STATUS"
	printf '%s\n' "$T_ERR" | sed 's/^/        | /'
fi

# The contract's other markers are the shared dispatcher's own --set path,
# untouched: the branch and its base arrive filled when the caller names them,
# and the "unfilled marker" note is the dispatcher's, not a silent blank.
stub_dispatch /review-pr --prompt 'x' --set BRANCH=feat/under-review --set BASE=main
staged=$(staged_prompt)
printf '%s\n' "$staged" | grep -q 'feat/under-review' &&
	pass "--set BRANCH=… reaches the contract's %%BRANCH%% through the dispatcher's own substitution" ||
	fail "the BRANCH marker was not filled from --set: $T_OUT"
case "$T_ERR" in
*"unfilled marker"*) fail "every marker was set and the dispatcher still reports one unfilled: $T_ERR" ;;
*) pass "…and with BRANCH, BASE and SPEC all set, nothing is reported unfilled" ;;
esac

# A spec too large for argv comes through --set-file, and then there is no
# --prompt to give: for /review-pr the contract IS the prompt, so the
# dispatcher does not demand one. Every other skill still does, below.
printf 'the whole ticket body\n' >"$SCRATCH/spec.md"
stub_dispatch /review-pr --set-file "SPEC=$SCRATCH/spec.md" --set BRANCH=b --set BASE=main
[ "$T_STATUS" = 0 ] && pass "/review-pr dispatches with no --prompt at all — the contract is the prompt" ||
	fail "/review-pr with --set-file SPEC and no --prompt exited $T_STATUS: $T_ERR"
staged_prompt | grep -q 'the whole ticket body' &&
	pass "…and the --set-file spec reaches the worker" ||
	fail "…but the --set-file spec did not arrive: $T_OUT"
stub_dispatch /tdd --set BRANCH=b
[ "$T_STATUS" = 2 ] && pass "any other skill with no --prompt is still refused — there is nothing to send" ||
	fail "/tdd with no prompt exited $T_STATUS, expected 2"

# The tester phase carries its domain across the hop — the one phase that is
# not a tier, so the one whose resolution a wrapper could silently drop. And
# its prompt keeps today's shape: the skill-name prefix is what every skill
# but /review-pr still receives.
stub_dispatch /tdd --prompt 'write the failing test'
printf '%s\n' "$T_OUT" | grep -q 'model-for-testing' &&
	pass "/tdd reaches the tests domain's model, not the plain implementer's" ||
	fail "/tdd reached '$T_OUT'"
staged_prompt | grep -q 'Run /tdd\. write the failing test' &&
	pass "…and its prompt still opens with 'Run /tdd.' — the contract swap is /review-pr's alone" ||
	fail "…but /tdd's prompt lost its skill-name prefix: $T_OUT"

# A --prompt-file is the caller's own document: passed through unrewritten,
# because rewriting a file someone wrote is a surprise. This pair is a
# REGRESSION guard rather than a pinned rule: the wrapper cannot rewrite a
# file today even if its text branch ran, because the prefix is only ever
# applied to a --prompt value it has in hand. The assertion is here for the
# day someone teaches it to read the file.
echo 'the file the caller wrote' >"$SCRATCH/caller-prompt.md"
stub_dispatch /review-pr --prompt-file "$SCRATCH/caller-prompt.md"
printf '%s\n' "$T_OUT" | grep -q 'the file the caller wrote' &&
	pass "a --prompt-file reaches the other session verbatim" ||
	fail "the prompt file did not arrive: $T_OUT"
printf '%s\n' "$T_OUT" | grep -q 'Run /review-pr\.' &&
	fail "the prompt file was rewritten — a file the caller wrote is not ours to edit" ||
	pass "…and was not rewritten on the way"
staged_prompt | grep -q 'no network' &&
	fail "the caller's own prompt file was replaced by the worker contract — a file the caller wrote is what they meant to send" ||
	pass "…nor replaced by the worker contract: the swap applies to --prompt, never to a caller's file"

# An argument whose value carries a space survives the exec as ONE argument;
# split, it would arrive as a stray positional the dispatcher reads as a task
# domain, and the work would silently resolve somewhere else.
stub_dispatch /review-pr --prompt 'x' --set 'TITLE=two words'
printf '%s\n' "$T_OUT$T_ERR" | grep -q 'domain' &&
	fail "a --set value with a space was split into a task domain: $T_ERR" ||
	pass "a --set value with a space survives the hop as one argument"

# ---------------------------------------------------------------------------
banner "4b. A ticket's stamp beats the skill's phase (#229)"
# ---------------------------------------------------------------------------
# Two sizings now exist and they answer different questions. A skill's phase
# says what KIND of work that skill is, and it is all you have when there is
# no ticket — running /review-pr by hand. A ticket's `Tier:` is decided when
# the ticket is written, by the only actor with a view of the whole wave, and
# the root manual is explicit that the call is not the spawning agent's. So
# the phase is the DEFAULT and the stamp OVERRIDES it; without that rule the
# dispatcher silently replaces a decomposer's decision with a skill author's.
stub_dispatch /review-pr --tier mechanical --prompt 'x'
printf '%s\n' "$T_OUT" | grep -q 'model-for-mechanics' &&
	pass "an explicit --tier beats the skill's own phase" ||
	fail "--tier mechanical on /review-pr reached '$T_OUT'"
stub_dispatch /review-pr --tier implementer --domain tests --prompt 'x'
printf '%s\n' "$T_OUT" | grep -q 'model-for-testing' &&
	pass "--tier with --domain resolves the pair, not the tier alone" ||
	fail "--tier implementer --domain tests reached '$T_OUT'"
stub_dispatch /review-pr --prompt 'x'
printf '%s\n' "$T_OUT" | grep -q 'model-for-reviewing' &&
	pass "with no override the phase still answers — the default is unchanged" ||
	fail "an un-overridden dispatch reached '$T_OUT'"
# The override is held to the same closed vocabulary as every other tier.
stub_dispatch /review-pr --tier janitor --prompt 'x'
[ "$T_STATUS" = 2 ] && pass "an override outside the four tiers is exit 2, like every other unknown tier" ||
	fail "--tier janitor exited $T_STATUS"
# A trailing `--tier` has nothing after it to take, which is the shape the
# guard exists for. `--tier --prompt x` is NOT that shape — it swallows the
# next word and dies on the unknown tier `--prompt`, loudly but for another
# reason, so asserting only the status let the guard be deleted.
stub_dispatch /review-pr --prompt 'x' --tier
[ "$T_STATUS" = 2 ] && pass "a trailing --tier with nothing after it is a usage error" ||
	fail "a trailing --tier exited $T_STATUS"
case "$T_ERR" in
*"--tier needs one of"*) pass "…and says what it needed" ;;
*) fail "…without saying what it needed: '$T_ERR'" ;;
esac
stub_dispatch /review-pr --tier --prompt 'x'
[ "$T_STATUS" = 2 ] && pass "--tier followed by another flag dies on the tier it read, not silently" ||
	fail "--tier --prompt exited $T_STATUS"
case "$T_ERR" in
*"unknown tier '--prompt'"*) pass "…naming the word it took, so the cause is legible" ;;
*) fail "…without naming what it read: '$T_ERR'" ;;
esac
# A domain is the second half of a ticket's stamp, never a sizing of its own.
stub_dispatch /review-pr --domain tests --prompt 'x'
[ "$T_STATUS" = 2 ] && pass "--domain without --tier is refused" || fail "--domain alone exited $T_STATUS"
case "$T_ERR" in
*"not a sizing of its own"*) pass "…and says why" ;;
*) fail "…without saying why: '$T_ERR'" ;;
esac
# A dry run says WHICH of the two answered, so an operator reading it can tell
# a ticket's decision from a skill's default.
stub_dispatch /review-pr --tier mechanical --prompt 'x' --dry-run
printf '%s\n' "$T_ERR$T_OUT" | grep -qi "ticket" &&
	pass "a dry run names the ticket as the source when it overrode the phase" ||
	fail "the dry run does not say where the tier came from: $T_ERR"
stub_dispatch /review-pr --prompt 'x' --dry-run
printf '%s\n' "$T_ERR$T_OUT" | grep -qi "phase" &&
	pass "…and names the phase when the phase answered" ||
	fail "the dry run does not name the phase as the source: $T_ERR"

# ---------------------------------------------------------------------------
banner "4c. The kit's own dispatches are traced (owed since #249's review)"
# ---------------------------------------------------------------------------
# The dispatcher records every spawn through scripts/trace.sh, which reads the
# SHIPPED policy file unless TRACE_CONFIG names another — and the shipped one
# is empty by principle, so a kit dispatch that did not name the kit's twin
# wrote nothing at all. The wrapper names it, $ROOT-anchored like
# AGENTS_CONFIG. The stub tree carries a twin pointing at scratch, and no
# shipped policy file, so only the wrapper's choice can make the line appear.
printf "TRACE_DIR='%s'\n" "$SCRATCH/kit-trace" >"$STUBTREE/scripts/trace.kit.config.sh"
stub_dispatch /review-pr --prompt 'traced review'
if grep -rqs '"kind":"spawn"' "$SCRATCH/kit-trace"; then
	pass "a kit dispatch writes its spawn record to the kit's own trace"
else
	fail "a kit dispatch wrote no spawn record — the wrapper does not name scripts/trace.kit.config.sh (exit $T_STATUS)"
fi
printf '%s\n' "$TRACE_OFF" >"$STUBTREE/scripts/trace.kit.config.sh"

# ---------------------------------------------------------------------------
banner "4d. A dispatched worker's prompt opens with the run and what the spawn served (#587)"
# ---------------------------------------------------------------------------
# spend/R1: every spawn the chain makes says what it served, so a wave's stops
# come out attributed without anyone tagging them by hand. The channel is the
# spawn prompt's first two lines — `Trace-Run: <run> [<parent>]`, then
# `Trace-Spawn: tier=<tier> domain=<domain|none> skill=<skill> ticket=<#N|none>`
# — exactly as the adapter's subagent-stop hook reads them (ADR-0008 clause 5,
# #583 amendment). The dispatcher writes both, from the run it is dispatched
# under and the stamp it resolved; --ticket names the ticket. With no run there
# is nothing for the second line to sit under, and neither is written.
RUN587=20261007T104205Z-4242-0a1b2c3d
PARENT587=20261007T090000Z-17-deadbeef
spawn_dispatch() { t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$STUBTREE" AGENT_HARNESS_SELF=stub "$@"; }
# dry_prompt — the prompt a dry run shows, between its two rules.
dry_prompt() { printf '%s\n' "$T_OUT" | sed -n '/^--- prompt (/,/^--- end prompt ---$/p' | sed '1d;$d'; }

spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /tdd --tier implementer --ticket 587 --prompt 'build it' --dry-run
p=$(dry_prompt)
[ "$T_STATUS" = 0 ] || fail "a dry run with --ticket exited $T_STATUS: $T_ERR"
[ "$(printf '%s\n' "$p" | sed -n 1p)" = "Trace-Run: $RUN587" ] &&
	pass "a dry run's prompt opens with the run it was dispatched under" ||
	fail "the prompt's first line is not 'Trace-Run: $RUN587': $(printf '%s\n' "$p" | sed -n 1p)"
[ "$(printf '%s\n' "$p" | sed -n 2p)" = "Trace-Spawn: tier=implementer domain=none skill=tdd ticket=#587" ] &&
	pass "…then the Trace-Spawn line: the stamp's tier, no domain, the skill, the ticket" ||
	fail "the prompt's second line is not the Trace-Spawn line: $(printf '%s\n' "$p" | sed -n 2p)"
[ "$(printf '%s\n' "$p" | sed -n 3p)" = "Run /tdd. build it" ] &&
	pass "…and the instruction follows them" ||
	fail "the instruction does not follow the two lines: $(printf '%s\n' "$p" | sed -n 3p)"

spawn_dispatch TRACE_RUN=$RUN587 TRACE_PARENT=$PARENT587 sh scripts/skill-dispatch.kit.sh /tdd --tier implementer --domain tests --prompt 'build it' --dry-run
p=$(dry_prompt)
[ "$(printf '%s\n' "$p" | sed -n 1p)" = "Trace-Run: $RUN587 $PARENT587" ] &&
	pass "a run that nests in another carries its parent after one space" ||
	fail "the parent is not on the first line: $(printf '%s\n' "$p" | sed -n 1p)"
[ "$(printf '%s\n' "$p" | sed -n 2p)" = "Trace-Spawn: tier=implementer domain=tests skill=tdd ticket=none" ] &&
	pass "with no --ticket the line says ticket=none, and the stamp's domain rides along" ||
	fail "the no-ticket Trace-Spawn line is wrong: $(printf '%s\n' "$p" | sed -n 2p)"

spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /review-pr --ticket '#587' --prompt 'the spec' --set BRANCH=b --set BASE=main --dry-run
p=$(dry_prompt)
[ "$(printf '%s\n' "$p" | sed -n 1p)" = "Trace-Run: $RUN587" ] &&
	[ "$(printf '%s\n' "$p" | sed -n 2p)" = "Trace-Spawn: tier=reviewer domain=none skill=review-pr ticket=#587" ] &&
	pass "the review worker's contract opens with both lines too, the phase's tier on the second" ||
	fail "the review contract does not open with both lines: $(printf '%s\n' "$p" | sed -n 1,2p)"
case "$(printf '%s\n' "$p" | sed -n 3,4p)" in
*"no network"*) pass "…and the contract's offline line follows them at once" ;;
*) fail "the contract's opening line does not follow the two lines: $(printf '%s\n' "$p" | sed -n 3,4p)" ;;
esac
case "$p" in *'<!--'*) fail "…but the contract's editor header was sent with them" ;;
*) pass "…and the contract's editor header is still stripped" ;; esac
# The spawn guard admits what the dispatcher hands out (#834, review of #844):
# the review worker's two lines, spawned on the agent type the dry run names,
# pass the kit's own wired guard — and the same lines on a wider type are
# refused, so the pass is the reviewer type's, not a guard that read nothing.
_sg834_type=$(printf '%s\n' "$T_ERR" | sed -n "s/^skill-dispatch: agent type '\([a-z-]*\)'.*/\1/p")
_sg834_lines=$(printf '%s\n' "$p" | sed -n 1,2p | awk '{ printf "%s\\n", $0 }')
for _sg834 in "$_sg834_type:0" general-purpose:2; do
	printf '{"session_id":"s-834","transcript_path":"/nowhere.jsonl","cwd":"/tmp/x","hook_event_name":"PreToolUse","tool_name":"Agent","tool_input":{"description":"d","prompt":"%sReview it.","subagent_type":"%s"},"tool_use_id":"u-834"}' \
		"$_sg834_lines" "${_sg834%:*}" >"$SCRATCH/sg-834.json"
	rm -rf "$SCRATCH/sg-834-trace"
	t_exec env TRACE_DIR="$SCRATCH/sg-834-trace" sh "$ROOT/adapters/claude-code/hooks/spawn-guard.sh" <"$SCRATCH/sg-834.json"
	[ -n "$_sg834_type" ] && [ "$T_STATUS" = "${_sg834#*:}" ] &&
		pass "the review worker's lines on the '${_sg834%:*}' agent type: the wired spawn guard exits ${_sg834#*:}" ||
		fail "the review worker's lines on the '${_sg834%:*}' agent type (dry run named '$_sg834_type'): the spawn guard exited $T_STATUS: $T_ERR"
done

spawn_dispatch TRACE_RUN= sh scripts/skill-dispatch.kit.sh /tdd --ticket 587 --prompt 'build it' --dry-run
p=$(dry_prompt)
[ "$(printf '%s\n' "$p" | sed -n 1p)" = "Run /tdd. build it" ] &&
	pass "with no run, neither line is written — a Trace-Spawn line under no run is no line" ||
	fail "a dispatch under no run still opened with: $(printf '%s\n' "$p" | sed -n 1p)"

for bad in 0587 abc '#' 1234567 '587 x'; do
	spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /tdd --ticket "$bad" --prompt 'x' --dry-run
	[ "$T_STATUS" = 2 ] && pass "--ticket '$bad' is refused (exit 2)" ||
		fail "--ticket '$bad' exited $T_STATUS"
done

# A factory ticket id is a ticket too (runtime/R237, R238, #964): the
# canonical id — `T-`, 2 to 6 digits, a leading zero only in the two-digit
# form — rides the Trace-Spawn line as it was given; any other spelling is
# refused, exit 2, before anything is staged.
spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /tdd --tier implementer --ticket T-07 --prompt 'build it' --dry-run
p=$(dry_prompt)
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$p" | sed -n 2p)" = "Trace-Spawn: tier=implementer domain=none skill=tdd ticket=T-07" ] &&
	pass "--ticket T-07 writes ticket=T-07 on the Trace-Spawn line" ||
	fail "--ticket T-07: exit $T_STATUS, line 2 '$(printf '%s\n' "$p" | sed -n 2p)': $T_ERR"
spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /tdd --tier implementer --ticket T-123456 --prompt 'build it' --dry-run
[ "$T_STATUS" = 0 ] && [ "$(dry_prompt | sed -n 2p)" = "Trace-Spawn: tier=implementer domain=none skill=tdd ticket=T-123456" ] &&
	pass "--ticket T-123456, six digits, is a factory id too" ||
	fail "--ticket T-123456: exit $T_STATUS: $T_ERR"
for bad in T-7 07 T-07x T-007 T-1234567 t-07 '#T-07' T-; do
	spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /tdd --ticket "$bad" --prompt 'x' --dry-run
	[ "$T_STATUS" = 2 ] && pass "--ticket '$bad' is refused (exit 2): not an issue number nor a canonical factory id" ||
		fail "--ticket '$bad' exited $T_STATUS"
done
# Before anything is staged: a review dispatch that would hand back (exit 3)
# and stage its prompt refuses the bad id with no staged review.
_st964="$(git -C "$STUBTREE" rev-parse --absolute-git-dir 2>/dev/null)/skill-review"
[ "$_st964" = /skill-review ] && _st964="$STUBTREE/.no-git-dir"
rm -rf "$_st964"
spawn_dispatch TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh review-pr --tier reviewer --ticket T-7 --set BRANCH=HEAD --set BASE=HEAD --prompt 'spec'
[ "$T_STATUS" = 2 ] && [ ! -e "$_st964" ] &&
	pass "a review dispatch with --ticket T-7 exits 2 and stages nothing" ||
	fail "a review dispatch with --ticket T-7 exited $T_STATUS, staged: $(ls "$_st964" 2>/dev/null)"

# runtime/R2.
# INSIDE A DISPATCHED WORKER (#743). scripts/agent-dispatch.sh opens the
# worker's run with the trace's `begin --detached` (#746) and hands it down
# as TRACE_RUN, the dispatching run as TRACE_PARENT; a skill dispatch the
# worker runs reads both back through the trace script and checks each
# against the trace's id shape. A worker run in any other shape is dropped
# there, and the two lines with it — so this leg runs the real crossing, a
# stub worker that dispatches a skill, and reads the prompt that worker's
# skill dispatch staged.
NEST743="$SCRATCH/nesting-worker"
cat >"$NEST743" <<NEST_EOF
#!/bin/sh
cat >/dev/null
echo "worker TRACE_RUN=\${TRACE_RUN-unset}"
cd "$STUBTREE" && AGENT_HARNESS_SELF=stub sh scripts/skill-dispatch.kit.sh /tdd --tier implementer --ticket 743 --prompt 'nested' --dry-run
NEST_EOF
chmod +x "$NEST743"
cat >"$SCRATCH/nesting.config.sh" <<NEST_CFG
AGENT_HARNESSES='nest'
AGENT_HARNESS_NEST_CMD='$NEST743 {model_flag} < {prompt_file}'
AGENT_HARNESS_NEST_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='nest:'
NEST_CFG
printf "TRACE_DIR='%s'\n" "$SCRATCH/nest-trace" >"$STUBTREE/scripts/trace.kit.config.sh"
spawn_dispatch AGENTS_CONFIG="$SCRATCH/nesting.config.sh" TRACE_DIR="$SCRATCH/nest-trace" \
	TRACE_RUN=$PARENT587 sh scripts/agent-dispatch.sh implementer --prompt 'x'
printf '%s\n' "$TRACE_OFF" >"$STUBTREE/scripts/trace.kit.config.sh"
[ "$T_STATUS" = 0 ] || fail "the dispatch whose worker runs a skill dispatch exited $T_STATUS: $T_ERR"
worker743=$(printf '%s\n' "$T_OUT" | sed -n 's/^worker TRACE_RUN=//p')
p=$(dry_prompt)
[ "$(printf '%s\n' "$p" | sed -n 1p)" = "Trace-Run: $worker743 $PARENT587" ] &&
	pass "a skill dispatch inside a dispatched worker opens with the worker's run, the dispatching run its parent" ||
	fail "the nested prompt's first line is not 'Trace-Run: $worker743 $PARENT587': $(printf '%s\n' "$p" | sed -n 1p)"
[ "$(printf '%s\n' "$p" | sed -n 2p)" = "Trace-Spawn: tier=implementer domain=none skill=tdd ticket=#743" ] &&
	pass "…then the Trace-Spawn line" ||
	fail "the nested prompt's second line is not the Trace-Spawn line: $(printf '%s\n' "$p" | sed -n 2p)"

# ---------------------------------------------------------------------------
banner "4e. A dry run names the spawn's agent type and model (#588)"
# ---------------------------------------------------------------------------
# spend/R6–R7: under the Claude Code adapter a spawn takes its tier's agent
# type (adapters/claude-code/agents/<tier>.md) and the model the resolver
# printed for that tier and domain; an unmapped tier keeps its agent type and
# names no model, so the spawn inherits the session's. The dry run says both,
# so a session spawning in its own harness reads them off one line.
cat >"$STUBTREE/scripts/agents.kit.local.config.sh" <<'LOCAL_CFG'
AGENT_TIER_REVIEWER='model-for-reviewing'
AGENT_TIER_IMPLEMENTER_TESTS='model-for-testing'
LOCAL_CFG
local_dispatch() { t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$STUBTREE" AGENT_HARNESS_SELF=local sh scripts/skill-dispatch.kit.sh "$@"; }
local_dispatch /review-pr --prompt 'x' --dry-run
case "$T_ERR" in
*"agent type 'reviewer', model 'model-for-reviewing'"*) pass "a mapped tier's dry run names its agent type and the resolver's model" ;;
*) fail "the dry run does not name agent type and model for a mapped tier: $T_ERR" ;;
esac
local_dispatch /tdd --tier implementer --domain tests --prompt 'x' --dry-run
case "$T_ERR" in
*"agent type 'implementer', model 'model-for-testing'"*) pass "…the model is the tier-and-domain answer, the type the tier's" ;;
*) fail "the dry run does not resolve the domain for the model: $T_ERR" ;;
esac
local_dispatch /tdd --tier planner --prompt 'x' --dry-run
case "$T_ERR" in
*"agent type 'planner', no model"*) pass "an unmapped tier's dry run names its agent type and no model — the spawn inherits" ;;
*) fail "the dry run does not name the agent type with no model for an unmapped tier: $T_ERR" ;;
esac
# A resolver that REFUSES is not an unmapped tier: a value it cannot accept
# must not read as "no model — the spawn inherits" (PR #618 review, M-2):
# here the policy file the dispatch names does not exist.
t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$STUBTREE" AGENT_HARNESS_SELF=absent sh scripts/skill-dispatch.kit.sh /tdd --tier planner --prompt 'x' --dry-run
case "$T_STATUS:$T_ERR" in
0:* | *"no model"*) fail "a refused resolution read as an unmapped tier (exit $T_STATUS): $T_ERR" ;;
*) pass "a resolver that refuses fails the dry run instead of printing 'no model'" ;;
esac

# ---------------------------------------------------------------------------
banner "4f. An in-session reviewer is handed back with its staged contract (#880)"
# ---------------------------------------------------------------------------
# The manual's review one-liner redirects the dispatcher to a file and runs the
# broker only on exit 0. A reviewer tier that names no agent harness is exit 3,
# so the broker half never ran and every review was improvised by hand. Now the
# dispatcher hands the review back as the cascade hands back a rung: exit 3,
# the model on stdout, and the offline contract staged — Trace-Run and
# Trace-Spawn first — under the checkout's git dir, never its working tree.
# The reviewer agent type reads files and runs nothing, so the dispatcher pins
# the branch's commit and stages its diff beside the prompt.
HBTREE="$SCRATCH/handback-tree"
cp -R "$STUBTREE" "$HBTREE"
t_git_identity "$HBTREE" t t@t
t_commit "$HBTREE" base >/dev/null
git -C "$HBTREE" checkout -qb feat/under-review
printf 'a reviewed line\n' >"$HBTREE/reviewed.txt"
HB_SHA=$(t_commit "$HBTREE" 'feat: under review')
HB_STATE="$(git -C "$HBTREE" rev-parse --absolute-git-dir)/skill-review"
printf 'the ticket body as spec\n' >"$SCRATCH/hb-spec.md"
hb_dispatch() { t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$HBTREE" AGENT_HARNESS_SELF="$1" TRACE_RUN=$RUN587 sh scripts/skill-dispatch.kit.sh /review-pr --ticket 880 --set BRANCH=feat/under-review --set BASE=main --set-file "SPEC=$SCRATCH/hb-spec.md" ${2:+"$2"}; }

hb_dispatch local
[ "$T_STATUS" = 3 ] && [ "$T_OUT" = model-for-reviewing ] &&
	pass "an in-session reviewer tier is handed back: exit 3, the model alone on stdout" ||
	fail "the in-session review exited $T_STATUS with stdout '$T_OUT': $T_ERR"
if [ -f "$HB_STATE/prompt" ]; then
	pass "…and the contract is staged at <git dir>/skill-review/prompt, outside the working tree"
	hb_p=$(cat "$HB_STATE/prompt")
	[ "$(printf '%s\n' "$hb_p" | sed -n 1p)" = "Trace-Run: $RUN587" ] &&
		[ "$(printf '%s\n' "$hb_p" | sed -n 2p)" = "Trace-Spawn: tier=reviewer domain=none skill=review-pr ticket=#880" ] &&
		pass "…opening with the Trace-Run and Trace-Spawn lines" ||
		fail "the staged prompt does not open with both lines: $(printf '%s\n' "$hb_p" | sed -n 1,2p)"
	case "$hb_p" in
	*'<!--'* | *'%%'[A-Z]*'%%'*) fail "…but the editor header or an unfilled marker reached it" ;;
	*) pass "…its editor header stripped and every marker filled" ;;
	esac
	case "$hb_p" in
	*'no network'*'feat/under-review'*'the ticket body as spec'*) pass "…the offline contract, the branch and the spec in it" ;;
	*) fail "the staged prompt lacks the contract, the branch or the spec" ;;
	esac
	case "$hb_p" in
	*"$HB_SHA"*"$HB_STATE/diff"*) pass "…naming the pinned commit and the staged diff it reads in place of git" ;;
	*) fail "the staged prompt names neither the pinned commit $HB_SHA nor $HB_STATE/diff" ;;
	esac
	[ "$(cat "$HB_STATE/diff" 2>/dev/null)" = "$(git -C "$HBTREE" diff "main...$HB_SHA")" ] &&
		[ -n "$(cat "$HB_STATE/diff")" ] &&
		pass "…and the staged diff is the branch's diff against its base at that commit" ||
		fail "the staged diff is missing or is not 'git diff main...$HB_SHA'"
else
	fail "no contract staged at $HB_STATE/prompt for the session to spawn"
fi
case "$T_ERR" in
*"$HB_STATE/prompt"*broker*) pass "…and stderr names the prompt and sends the saved report to the broker" ;;
*) fail "stderr does not name the staged prompt and the broker: $T_ERR" ;;
esac
[ -z "$(git -C "$HBTREE" status --porcelain)" ] &&
	pass "…the working tree left clean" ||
	fail "the hand-back dirtied the working tree: $(git -C "$HBTREE" status --porcelain)"

rm -rf "$HB_STATE"
hb_dispatch local --dry-run
[ ! -e "$HB_STATE" ] && pass "a dry run stages nothing" ||
	fail "a dry run staged a hand-back under $HB_STATE"

hb_dispatch stub
[ "$T_STATUS" = 0 ] && printf '%s\n' "$T_OUT" | grep -q 'model-for-reviewing' &&
	printf '%s\n' "$T_OUT" | grep -q 'no network' &&
	pass "a harness-backed reviewer is dispatched as before, the contract on the worker's stdin" ||
	fail "the harness-backed review exited $T_STATUS: $T_ERR"
[ ! -e "$HB_STATE" ] && pass "…and nothing is staged for a hand-back" ||
	fail "a dispatched review staged a hand-back under $HB_STATE"

# Each refusal is the hand-back's own — exit 2, its message on stderr, nothing
# staged — so the assertion names the check that refused, never any exit 2.
# Exit 2 here is a caller error to repair (DISPATCHED-REVIEW.md), not a stop.
hb_refused() {
	_hr_label=$1 _hr_msg=$2
	shift 2
	rm -rf "$HB_STATE"
	t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$HBTREE" AGENT_HARNESS_SELF=local sh scripts/skill-dispatch.kit.sh /review-pr "$@"
	if [ "$T_STATUS" = 2 ] && [ ! -e "$HB_STATE" ] && _t_has "$T_ERR" "skill-dispatch: $_hr_msg"; then
		pass "$_hr_label (exit 2, nothing staged)"
	else
		fail "$_hr_label — exit $T_STATUS, staged: $([ -e "$HB_STATE" ] && echo yes || echo no), stderr: $T_ERR"
	fi
}
hb_refused "a branch that names no commit is refused by name" \
	"BRANCH 'no-such-branch' names no commit" --set BRANCH=no-such-branch --set BASE=main --prompt x
hb_refused "a base that names no commit is refused by name" \
	"BASE 'no-such-base' names no commit" --set BRANCH=feat/under-review --set BASE=no-such-base --prompt x
hb_refused "a missing BRANCH is named as the one thing missing" \
	"missing --set BRANCH=<branch>;" --set BASE=main --prompt x
hb_refused "a missing BASE is named as the one thing missing" \
	"missing --set BASE=<base>;" --set BRANCH=feat/under-review --prompt x
hb_refused "a missing BRANCH and BASE are both named" \
	"missing --set BRANCH=<branch> and --set BASE=<base>;" --prompt x
hb_refused "a ref opening with '-' is refused before git reads it as an option" \
	"BRANCH and BASE name refs; '--all' opens with '-'" --set BRANCH=--all --set BASE=main --prompt x
hb_refused "a marker set twice is refused by the hand-back" \
	"marker 'BASE' is set twice" --set BRANCH=feat/under-review --set BASE=main --set BASE=main --prompt x
hb_refused "a --set with no NAME=VALUE is refused by the hand-back" \
	"--set takes NAME=VALUE, got 'BASE'" --set BRANCH=feat/under-review --set BASE --prompt x
hb_refused "a trailing --set with no value is refused by the hand-back" \
	"--set needs a value" --set BRANCH=feat/under-review --set BASE=main --prompt x --set
hb_refused "a marker NAME of the wrong shape is refused by the hand-back" \
	"a marker NAME must match [A-Za-z_][A-Za-z0-9_]*, got '1BAD'" --set BRANCH=feat/under-review --set BASE=main --set 1BAD=x --prompt x
hb_refused "a --set-file path that is no file is refused by the hand-back" \
	"--set-file path is not a readable file: $SCRATCH/hb-no-such-file" --set BRANCH=feat/under-review --set BASE=main --set-file "SPEC=$SCRATCH/hb-no-such-file"

# A --prompt-file is the caller's own document: no hand-back, the plain exit 3.
printf 'my own contract\n' >"$SCRATCH/hb-own-prompt.md"
rm -rf "$HB_STATE"
t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$HBTREE" AGENT_HARNESS_SELF=local sh scripts/skill-dispatch.kit.sh /review-pr --set BRANCH=feat/under-review --set BASE=main --prompt-file "$SCRATCH/hb-own-prompt.md"
[ "$T_STATUS" = 3 ] && [ ! -e "$HB_STATE" ] &&
	pass "a --prompt-file keeps the plain exit 3 and stages nothing" ||
	fail "a --prompt-file review exited $T_STATUS, staged: $([ -e "$HB_STATE" ] && echo yes || echo no): $T_ERR"

# An agent-dispatch exit other than 3 is passed through, and the staged
# hand-back is removed: a prompt left behind would be spawned as a review.
HBX="$SCRATCH/handback-exit"
cp -R "$HBTREE" "$HBX"
printf '#!/bin/sh\nprintf "model-from-stub\\n"\nexit 5\n' >"$HBX/scripts/agent-dispatch.sh"
HBX_STATE="$(git -C "$HBX" rev-parse --absolute-git-dir)/skill-review"
rm -rf "$HBX_STATE"
t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$HBX" AGENT_HARNESS_SELF=local sh scripts/skill-dispatch.kit.sh /review-pr --set BRANCH=feat/under-review --set BASE=main --prompt x
[ "$T_STATUS" = 5 ] && [ "$T_OUT" = model-from-stub ] && [ ! -e "$HBX_STATE" ] &&
	pass "a dispatch exit other than 3 is passed through, its stdout kept, the staged files removed" ||
	fail "a dispatch exit 5 came back as $T_STATUS with stdout '$T_OUT', staged: $([ -e "$HBX_STATE" ] && echo yes || echo no): $T_ERR"

# ---------------------------------------------------------------------------
banner "4g. The verifier is staged as files, offline, and an absent one is recorded (runtime/R206, R208)"
# ---------------------------------------------------------------------------
# `review-pr --tier reviewer --domain cross-provider --pr <N>` is the verifier
# (ADR-0044): its model comes from the kit wrapper's two-rung walk against the
# diff's author, never the plain tier. The dispatcher stages the verifier
# contract, the head's diff against its base and the ticket body as files
# under <git dir>/skill-verify/, hands the worker no forge credential, and —
# when the walk prints nothing, or a spawn still fails after one re-resolve —
# records one `verify.verdict outcome=unavailable` on the PR, exit 6, nothing
# staged for the broker.
VTREE="$SCRATCH/verify-tree"
cp -R "$HBTREE" "$VTREE"
VTRACE="$SCRATCH/vtrace"
printf "TRACE_DIR='%s'\n" "$VTRACE" >"$VTREE/scripts/trace.kit.config.sh"
V_STATE="$(git -C "$VTREE" rev-parse --absolute-git-dir)/skill-verify"
VSTUB="$SCRATCH/verify-harness"
cat >"$VSTUB" <<'VSTUB_EOF'
#!/bin/sh
# Fails for any model named in $VSTUB_FAIL, as a refused spawn does.
for m in ${VSTUB_FAIL:-}; do
	case " $* " in *" --model $m "*) echo "stub: $m refused" >&2; exit 1 ;; esac
done
echo "ARGV: $*"
echo "GH_TOKEN=${GH_TOKEN:-unset} GITHUB_TOKEN=${GITHUB_TOKEN:-unset}"
echo "STDIN-BEGIN"
cat
echo "STDIN-END"
VSTUB_EOF
chmod +x "$VSTUB"
# vstub: this session's harness is anthropic's, the stub harness another
# provider's, and the stub's candidates come first.
cat >"$VTREE/scripts/agents.kit.vstub.config.sh" <<VCFG
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$VSTUB --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='sonnet'
AGENT_TIER_REVIEWER_FALLBACK='opus haiku'
AGENT_KIT_PROVIDER_VSTUB='anthropic'
AGENT_KIT_PROVIDER_STUB='otherco'
AGENT_KIT_VERIFIER_CANDIDATES='stub:model-a stub:model-b'
VCFG
# vlocal: no other provider declared, so the walk's second rung answers.
sed -e "s/^AGENT_KIT_VERIFIER_CANDIDATES=.*/AGENT_KIT_VERIFIER_CANDIDATES=''/" -e 's/^AGENT_KIT_PROVIDER_VSTUB=/AGENT_KIT_PROVIDER_VLOCAL=/' \
	"$VTREE/scripts/agents.kit.vstub.config.sh" >"$VTREE/scripts/agents.kit.vlocal.config.sh"
# The check-table reader, its grammar and vocabulary, a living spec and a
# test file the check table pins (runtime/R207): the pinned test is committed
# first, then rewritten, so "as it stood at the pinned commit" is observable.
cp "$ROOT/scripts/check-table.sh" "$ROOT/scripts/requirement.lib.sh" "$ROOT/scripts/vocab.sh" \
	"$ROOT/scripts/vocab.config.sh" "$VTREE/scripts/"
mkdir -p "$VTREE/docs/specs" "$VTREE/tests"
printf '# Runtime\n\nR1. The first requirement, which the pinned test checks.\nR2. The second requirement.\nR3. The third requirement.\nR4. The fourth, checked in CI.\n' \
	>"$VTREE/docs/specs/runtime.md"
printf 'the pinned test, as it stood at the pinned commit\n' >"$VTREE/tests/pin.test.sh"
V_PIN=$(t_commit "$VTREE" 'test: the pinned test')
printf 'the pinned test, rewritten after the pin\n' >"$VTREE/tests/pin.test.sh"
# Committed on the branch under review, so the working tree stays clean.
t_commit "$VTREE" 'chore: verifier policies' >/dev/null
V_SHA=$(git -C "$VTREE" rev-parse feat/under-review)
printf 'the ticket body, staged for the verifier\n' >"$SCRATCH/v-spec.md"
# A PR body with no check table, the default; and one whose table holds one
# row of each result (runtime/R207).
printf '## Summary\n\nNo check table here.\n' >"$SCRATCH/v-body-none.md"
cat >"$SCRATCH/v-body.md" <<VBODY
## Check table

<!-- check-table -->
| Requirement | Test tier | Result | Evidence |
| --- | --- | --- | --- |
| runtime/R1 | suite | pass | tests/pin.test.sh::runtime R1 holds@$V_PIN |
| runtime/R2 | suite | fail | tests/pin.test.sh::runtime/R2@$V_PIN |
| runtime/R3 | manual | skipped | - |
| runtime/R4 | suite | pass | https://ci.invalid/runs/4 |

<!-- explain-diff-appendix -->
VBODY
v_dispatch() {
	_vd_self=$1
	shift
	t_exec env -u TRACE_RUN -u TRACE_PARENT -C "$VTREE" AGENT_HARNESS_SELF="$_vd_self" AGENT_SESSION_MODEL="${V_AUTHOR:-sonnet}" \
		GH_TOKEN=forge-secret GITHUB_TOKEN=forge-secret \
		sh scripts/skill-dispatch.kit.sh review-pr --tier reviewer --domain cross-provider --ticket 941 \
		--set "BRANCH=${V_BRANCH:-feat/under-review}" --set BASE=main --set-file "SPEC=$SCRATCH/v-spec.md" \
		--pr-body "${V_BODY:-$SCRATCH/v-body-none.md}" "$@"
}
v_verdicts() { TRACE_CONFIG="$VTREE/scripts/trace.kit.config.sh" sh "$VTREE/scripts/trace.sh" show "pr:#$1" --kind verify.verdict 2>/dev/null; }
# v_emit <field=value>… — an event in the verifier tree's trace, as the kit's
# own review records it.
v_emit() { env -u TRACE_RUN -u TRACE_PARENT TRACE_CONFIG="$VTREE/scripts/trace.kit.config.sh" sh "$VTREE/scripts/trace.sh" emit "$@" </dev/null >/dev/null 2>&1; }
# runtime/R218: the verifier runs only once the kit's own Axis-1 verdict is
# recorded at the head — so every PR a leg below dispatches on gets one,
# recorded after the last commit that moved the head.
v_kit_at_head() {
	for _v_pr in "$@"; do
		v_emit kind=review.verdict "subject=pr:#$_v_pr" outcome=pass data.axis=1 'reason=the kit review at the head'
	done
}
v_kit_at_head 71 72 73

v_dispatch vstub --pr 71
[ "$T_STATUS" = 0 ] && pass "runtime/R206: a verifier on another provider's harness is dispatched, exit 0" ||
	fail "runtime/R206: the dispatched verifier exited $T_STATUS: $T_ERR"
case "$T_OUT" in
*'--model model-a'*) pass "…on the walk's first cross-provider candidate" ;;
*) fail "the verifier did not run on model-a: $T_OUT" ;;
esac
case "$T_OUT" in
*'GH_TOKEN=unset GITHUB_TOKEN=unset'*) pass "runtime/R206: the worker is handed no forge credential" ;;
*) fail "runtime/R206: a forge token reached the worker: $(printf '%s\n' "$T_OUT" | grep TOKEN)" ;;
esac
VP=$(staged_prompt)
case "$VP" in
*'verifier'*'no network'*) pass "runtime/R206: the prompt is the verifier contract: its role, then the offline review worker's" ;;
*) fail "runtime/R206: the prompt does not carry the verifier role and the worker contract" ;;
esac
case "$VP" in
*'<!--'* | *'%%'[A-Z]*'%%'*) fail "…but an editor header or an unfilled marker reached it" ;;
*) pass "…every editor header stripped and every marker filled" ;;
esac
case "$VP" in
*"$V_STATE/diff"*"$V_STATE/spec"*) pass "…naming the staged diff and the staged ticket body" ;;
*) fail "the prompt names neither $V_STATE/diff nor $V_STATE/spec" ;;
esac
[ -n "$(cat "$V_STATE/diff" 2>/dev/null)" ] && [ "$(cat "$V_STATE/diff")" = "$(git -C "$VTREE" diff "main...$V_SHA")" ] &&
	pass "runtime/R206: the head's diff against its base is staged as a file" ||
	fail "runtime/R206: $V_STATE/diff is missing or is not git diff main...$V_SHA"
cmp -s "$V_STATE/spec" "$SCRATCH/v-spec.md" &&
	pass "runtime/R206: the ticket body is staged as a file" ||
	fail "runtime/R206: $V_STATE/spec is not the ticket body"
[ "$(cat "$V_STATE/rung" 2>/dev/null)" = cross-provider ] && [ "$(cat "$V_STATE/provider" 2>/dev/null)" = otherco ] &&
	[ "$(cat "$V_STATE/commit" 2>/dev/null)" = "$V_SHA" ] &&
	pass "…with the rung, the provider and the pinned commit the broker is passed" ||
	fail "the staged rung/provider/commit are not cross-provider/otherco/$V_SHA"
case "$T_ERR" in
*'forge-broker.kit.sh 71 '*'--verifier --rung cross-provider --provider otherco'*) pass "…and stderr names the broker call that posts the report" ;;
*) fail "stderr does not name the verifier's broker call: $T_ERR" ;;
esac
[ -z "$(git -C "$VTREE" status --porcelain)" ] && pass "…the working tree left clean" ||
	fail "the verifier dirtied the working tree: $(git -C "$VTREE" status --porcelain)"

# The second rung, in this session: handed back, exit 3, the model on stdout.
rm -rf "$V_STATE"
v_dispatch vlocal --pr 72
[ "$T_STATUS" = 3 ] && [ "$T_OUT" = opus ] &&
	pass "runtime/R206: a same-provider verifier is handed back, exit 3, its model alone on stdout" ||
	fail "the same-provider verifier exited $T_STATUS with '$T_OUT': $T_ERR"
[ -f "$V_STATE/prompt" ] && [ -f "$V_STATE/diff" ] && [ -f "$V_STATE/spec" ] && [ "$(cat "$V_STATE/rung" 2>/dev/null)" = same-provider ] &&
	pass "…the prompt, the diff, the ticket body and the rung staged under <git dir>/skill-verify/" ||
	fail "the hand-back staged no prompt, diff, spec or same-provider rung under $V_STATE"

# runtime/R208: a walk that prints nothing.
rm -rf "$V_STATE"
V_AUTHOR='nobody:model' v_dispatch vstub --pr 73
[ "$T_STATUS" = 6 ] && [ -z "$T_OUT" ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R208: no verifier resolved is exit 6, nothing on stdout, nothing staged" ||
	fail "runtime/R208: an unresolved verifier exited $T_STATUS with '$T_OUT', staged: $([ -e "$V_STATE" ] && echo yes || echo no): $T_ERR"
case $(v_verdicts 73) in
*'"outcome":"unavailable"'*'"reason":'*'provider'*) pass "runtime/R208: …and one verify.verdict outcome=unavailable is recorded with the reason" ;;
*) fail "runtime/R208: no unavailable verdict on pr:#73: $(v_verdicts 73)" ;;
esac
# runtime/R208: a walk that names a model whose provider the policy does not
# declare is no verifier either — the verdict needs a provider token.
sed '/^AGENT_KIT_PROVIDER_VLOCAL=/d' "$VTREE/scripts/agents.kit.vlocal.config.sh" >"$VTREE/scripts/agents.kit.vnoprov.config.sh"
printf 'AGENT_KIT_PROVIDER_VNOPROV=%s\n' "''" >>"$VTREE/scripts/agents.kit.vnoprov.config.sh"
t_commit "$VTREE" 'chore: a policy with no provider for its own harness' >/dev/null
v_kit_at_head 74 75 76 77 78
V_AUTHOR='stub:model-z' v_dispatch vnoprov --pr 77
[ "$T_STATUS" = 6 ] && [ -z "$T_OUT" ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R208: a named model with no provider token for its harness is exit 6, nothing staged" ||
	fail "runtime/R208: a model with no provider token exited $T_STATUS with '$T_OUT': $T_ERR"
case $(v_verdicts 77) in
*'"outcome":"unavailable"'*'provider token'*) pass "runtime/R208: …and records unavailable, its reason naming the missing provider token" ;;
*) fail "runtime/R208: no unavailable verdict naming the provider on pr:#77: $(v_verdicts 77)" ;;
esac
# runtime/R208: a spawn that fails is re-resolved once, past the failed model.
VSTUB_FAIL=model-a
export VSTUB_FAIL
v_dispatch vstub --pr 74
[ "$T_STATUS" = 0 ] && _t_has "$T_OUT" '--model model-b' && [ "$(cat "$V_STATE/provider" 2>/dev/null)" = otherco ] &&
	pass "runtime/R208: a refused spawn is re-resolved once with that model unreachable, and runs on the next" ||
	fail "runtime/R208: the re-resolve did not run model-b (exit $T_STATUS): $T_OUT $T_ERR"
[ -z "$(v_verdicts 74)" ] && pass "…recording no unavailable verdict" || fail "a verifier that ran recorded unavailable: $(v_verdicts 74)"
VSTUB_FAIL='model-a model-b'
v_dispatch vstub --pr 75
[ "$T_STATUS" = 6 ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R208: a spawn that still fails after the one re-resolve is exit 6, nothing staged" ||
	fail "runtime/R208: two refused spawns exited $T_STATUS, staged: $([ -e "$V_STATE" ] && echo yes || echo no): $T_ERR"
case $(v_verdicts 75) in
*'"outcome":"unavailable"'*) pass "runtime/R208: …and one unavailable verdict is recorded" ;;
*) fail "runtime/R208: no unavailable verdict on pr:#75" ;;
esac
[ "$(v_verdicts 75 | grep -c verify.verdict)" = 1 ] && pass "…exactly one" || fail "more than one verdict on pr:#75: $(v_verdicts 75)"
unset VSTUB_FAIL
# A policy the dispatcher reads and refuses is no failed spawn: its 78 is the
# answer, and the trace is told of no verifier that was unavailable (T-125).
v_kit_at_head 780
cp "$VTREE/scripts/agents.kit.vstub.config.sh" "$SCRATCH/vstub.kept"
echo ':' >>"$VTREE/scripts/agents.kit.vstub.config.sh"
v_dispatch vstub --pr 780
cp "$SCRATCH/vstub.kept" "$VTREE/scripts/agents.kit.vstub.config.sh"
[ "$T_STATUS" = 78 ] && [ ! -e "$V_STATE" ] && [ -z "$(v_verdicts 780)" ] &&
	pass "a policy the dispatcher refuses ends the verifier with its 78, nothing staged or recorded" ||
	fail "a refused policy exited $T_STATUS, verdicts '$(v_verdicts 780)': $T_ERR"
# An in-session spawn that failed is the session's to report: --spawn-failed
# names the model, the walk re-resolves once past it, and a second failure
# is unavailable.
v_dispatch vlocal --pr 76
v_dispatch vlocal --pr 76 --spawn-failed opus
[ "$T_STATUS" = 3 ] && [ "$T_OUT" = haiku ] &&
	pass "runtime/R208: --spawn-failed re-resolves once past the failed model and hands the next back" ||
	fail "runtime/R208: --spawn-failed opus answered $T_STATUS '$T_OUT': $T_ERR"
v_dispatch vlocal --pr 76 --spawn-failed haiku
[ "$T_STATUS" = 6 ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R208: a second failed spawn is exit 6, the hand-back removed" ||
	fail "runtime/R208: a second --spawn-failed answered $T_STATUS '$T_OUT', staged: $([ -e "$V_STATE" ] && echo yes || echo no)"
case $(v_verdicts 76) in
*'"outcome":"unavailable"'*) pass "runtime/R208: …and records unavailable" ;;
*) fail "runtime/R208: no unavailable verdict on pr:#76" ;;
esac
# The verifier contract is kit-only, as the dispatcher that stages it is:
# its role lives in the dispatcher, and nothing under .agents/prompts/, which
# every consumer receives, carries it.
grep -rlq 'You are the verifier' "$ROOT/.agents/prompts" &&
	fail "runtime/R206: a file under .agents/prompts/ carries the verifier's role — it would ship" ||
	pass "runtime/R206: the verifier's role ships nowhere: no file under .agents/prompts/ carries it"
# runtime/R208: the record is the whole outcome, so a trace that refuses it
# is said — never "Recorded".
printf "TRACE_DIR='%s'\n" "$SCRATCH/v-trace-is-a-file" >"$VTREE/scripts/trace.kit.config.sh"
: >"$SCRATCH/v-trace-is-a-file"
V_AUTHOR='nobody:model' v_dispatch vstub --pr 78
[ "$T_STATUS" = 6 ] && _t_has "$T_ERR" 'was NOT recorded' && ! _t_has "$T_ERR" 'Recorded verify.verdict' &&
	pass "runtime/R208: an unavailable verdict the trace refused is said not recorded, still exit 6" ||
	fail "runtime/R208: a refused unavailable record exited $T_STATUS and said: $T_ERR"
git -C "$VTREE" checkout -q -- scripts/trace.kit.config.sh
# The PR is the dispatcher's to record on: a verifier dispatch names it.
v_dispatch vstub
[ "$T_STATUS" = 2 ] && _t_has "$T_ERR" '--pr' && pass "a verifier dispatch with no --pr is a usage error naming it" ||
	fail "a verifier dispatch with no --pr exited $T_STATUS: $T_ERR"

# ---------------------------------------------------------------------------
banner "4h. The verifier is staged the check table's passing rows and the kit review's findings (runtime/R207, R217, R218)"
# ---------------------------------------------------------------------------
# For each `pass` row the check-table reader returns: the line of the head's
# living spec carrying the row's id, and the pinned test file as it stood at
# the pinned commit. `fail` and `skipped` rows stage nothing. And the kit's
# own review's findings at the head, one data file — empty when it raised
# none — but never the verifier's own.
rm -rf "$V_STATE"
v_kit_at_head 81 83
v_emit kind=finding.raise subject=pr:#81 outcome=raised data.id=H-1 data.severity=high data.agent=security \
	data.where=scripts/a.sh:3 data.posted=yes 'reason=the kit finding, in its words'
v_emit kind=finding.raise subject=pr:#81 outcome=raised data.id=V-M-1 data.severity=medium data.agent=verifier \
	data.where=scripts/a.sh:4 data.posted=yes 'reason=a verifier finding'
v_emit kind=finding.raise subject=pr:#80 outcome=raised data.id=M-9 data.severity=medium data.agent=security \
	data.where=scripts/a.sh:5 data.posted=yes 'reason=a finding on another PR'
V_BODY="$SCRATCH/v-body.md"
v_dispatch vstub --pr 81
unset V_BODY
[ "$T_STATUS" = 0 ] && pass "a verifier on a PR body carrying a check table is dispatched, exit 0" ||
	fail "the verifier on a check-table PR exited $T_STATUS: $T_ERR"
[ "$(cut -f1 "$V_STATE/pins" 2>/dev/null | tr '\n' ' ')" = 'runtime/R1 runtime/R4 ' ] &&
	pass "runtime/R207: one pin is staged per pass row — none for the fail or the skipped row" ||
	fail "runtime/R207: the staged pins are not runtime/R1 and runtime/R4: $(cat "$V_STATE/pins" 2>/dev/null)"
[ "$(cat "$V_STATE/pin/1.spec" 2>/dev/null)" = 'R1. The first requirement, which the pinned test checks.' ] &&
	pass "runtime/R207: …with the head's living spec line that carries its id" ||
	fail "runtime/R207: the staged spec line is '$(cat "$V_STATE/pin/1.spec" 2>/dev/null)'"
[ "$(cat "$V_STATE/pin/1.test" 2>/dev/null)" = 'the pinned test, as it stood at the pinned commit' ] &&
	pass "runtime/R207: …and the pinned test file as it stood at the pinned commit, not at the head" ||
	fail "runtime/R207: the staged test file is '$(cat "$V_STATE/pin/1.test" 2>/dev/null)'"
[ "$(sed -n 1p "$V_STATE/pins")" = "$(printf 'runtime/R1\ttests/pin.test.sh\truntime R1 holds\t%s' "$V_PIN")" ] &&
	pass "runtime/R207: a pin whose test name holds spaces stages its path, its whole name and its commit (process/R46)" ||
	fail "runtime/R207: the spaced pin staged '$(sed -n 1p "$V_STATE/pins")'"
[ "$(sed -n 2p "$V_STATE/pins")" = "$(printf 'runtime/R4\t-\t-\t-')" ] &&
	[ "$(cat "$V_STATE/pin/2.spec" 2>/dev/null)" = 'R4. The fourth, checked in CI.' ] && [ -f "$V_STATE/pin/2.test" ] && [ ! -s "$V_STATE/pin/2.test" ] &&
	pass "runtime/R207: a pass row whose evidence is a URL stages its spec line and no test file, its pin fields '-'" ||
	fail "runtime/R207: the URL-evidence row staged '$(sed -n 2p "$V_STATE/pins")', spec '$(cat "$V_STATE/pin/2.spec" 2>/dev/null)'"
[ ! -e "$V_STATE/pin/3.spec" ] && [ ! -e "$V_STATE/pin/3.test" ] &&
	pass "runtime/R207: …and nothing else under pin/" || fail "runtime/R207: a third pin was staged"
[ "$(cat "$V_STATE/findings" 2>/dev/null)" = "$(printf 'H-1\thigh\tscripts/a.sh:3\tthe kit finding, in its words')" ] &&
	pass "runtime/R217: the kit review's finding at the head is staged — id, severity, place, text — and the verifier's own is not" ||
	fail "runtime/R217: the staged findings are: $(cat "$V_STATE/findings" 2>/dev/null)"
VP=$(staged_prompt)
case "$VP" in
*"$V_STATE/pins"*"$V_STATE/findings"*) pass "runtime/R217: the prompt names the staged pins and findings files" ;;
*) fail "runtime/R217: the prompt names neither $V_STATE/pins nor $V_STATE/findings" ;;
esac
case "$VP" in
*'pin: <id> — <upheld|disputed>'*) pass "runtime/R207: the contract asks for the CI review prompt's pin line shape" ;;
*) fail "runtime/R207: the contract does not ask for 'pin: <id> — <upheld|disputed>'" ;;
esac
case "$VP" in
*'finding: <id> — <confirmed|disputed> — <path>:<line> — <span>'*) pass "runtime/R219: the contract asks for one finding verdict line, its evidence a path:line and a quoted span" ;;
*) fail "runtime/R219: the contract does not ask for the finding verdict line" ;;
esac
case "$T_ERR" in
*"--staged $V_STATE"*) pass "…and the broker call it names passes the staged directory" ;;
*) fail "the broker call does not pass --staged $V_STATE: $T_ERR" ;;
esac
# A PR with no table and no kit finding: both files staged, both empty.
rm -rf "$V_STATE"
v_dispatch vstub --pr 83
[ "$T_STATUS" = 0 ] && [ -f "$V_STATE/pins" ] && [ ! -s "$V_STATE/pins" ] && [ -f "$V_STATE/findings" ] && [ ! -s "$V_STATE/findings" ] &&
	pass "runtime/R217: a PR with no table and no kit finding stages an empty pins file and an empty findings file" ||
	fail "runtime/R217: exit $T_STATUS, pins '$(cat "$V_STATE/pins" 2>/dev/null)', findings '$(cat "$V_STATE/findings" 2>/dev/null)': $T_ERR"
# runtime/R218: no kit Axis-1 verdict at the head — none at all, and one
# recorded before the head's commit — is unavailable, recorded, nothing staged.
rm -rf "$V_STATE"
v_dispatch vstub --pr 82
[ "$T_STATUS" = 6 ] && [ -z "$T_OUT" ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R218: no kit Axis-1 verdict at the head is exit 6, nothing on stdout, nothing staged" ||
	fail "runtime/R218: a PR with no kit verdict exited $T_STATUS with '$T_OUT': $T_ERR"
case $(v_verdicts 82) in
*'"outcome":"unavailable"'*'Axis-1'*) pass "runtime/R218: …and records verify.verdict outcome=unavailable naming that reason" ;;
*) fail "runtime/R218: no unavailable verdict naming the kit review on pr:#82: $(v_verdicts 82)" ;;
esac
v_emit kind=review.verdict subject=pr:#84 outcome=pass data.axis=2 'reason=an Axis-2 verdict is no standards review'
git -C "$VTREE" checkout -qb feat/future
GIT_COMMITTER_DATE='2099-01-01T00:00:00Z' t_commit "$VTREE" 'feat: a head committed after every verdict' >/dev/null
git -C "$VTREE" checkout -q feat/under-review
v_emit kind=review.verdict subject=pr:#84 outcome=pass data.axis=1 'reason=a kit review of an earlier head'
V_BRANCH=feat/future
v_dispatch vstub --pr 84
unset V_BRANCH
[ "$T_STATUS" = 6 ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R218: a kit verdict recorded before the head's commit is not at the head — exit 6" ||
	fail "runtime/R218: a stale kit verdict exited $T_STATUS: $T_ERR"
v_emit kind=review.verdict subject=pr:#85 outcome=confirm data.axis=2 'reason=the confirm-list alone'
v_dispatch vstub --pr 85
[ "$T_STATUS" = 6 ] && [ ! -e "$V_STATE" ] &&
	pass "runtime/R218: an Axis-2 verdict alone at the head is no kit standards review — exit 6" ||
	fail "runtime/R218: an Axis-2-only head exited $T_STATUS: $T_ERR"

# T-248: a plain id is unique only with its PRD, so its text is found through
# the ticket: the PRD its `parent:` names, held against the living spec that
# PRD's `Area:` line names. PRD-02's R1, and the spec's own R4, are texts of
# the same number that are not this ticket's.
mkdir -p "$VTREE/.factory/items/T-07" "$VTREE/.factory/items/T-08" "$VTREE/.factory/items/PRD-01" "$VTREE/.factory/items/PRD-02"
printf -- '---\nid: T-07\nparent: PRD-01\n---\n\nCovers: R1, R2, R3, R4\n' >"$VTREE/.factory/items/T-07/ticket.md"
printf -- '---\nid: T-08\nparent: agentic-sdlc\n---\n\nCovers: R1\n' >"$VTREE/.factory/items/T-08/ticket.md"
printf -- '---\nid: PRD-01\n---\n\nArea: ledger\n\nR1. The ledger SHALL balance.\nR2. Not delivered yet.\nR3. The text as the PRD first wrote it.\n' \
	>"$VTREE/.factory/items/PRD-01/prd.md"
printf -- '---\nid: PRD-02\n---\n\nArea: other\n\nR1. Another PRD, the same number.\nR4. Another PRD, the same number.\n' \
	>"$VTREE/.factory/items/PRD-02/prd.md"
printf '# Ledger\n\nR1. The ledger SHALL balance.\nR3. Another text under the same number.\nR4. A line PRD-01 never wrote.\n' \
	>"$VTREE/docs/specs/ledger.md"
t_commit "$VTREE" 'chore: a ticket of plain ids, its PRD and its living spec' >/dev/null
v_kit_at_head 86 87 88
{
	printf '<!-- check-table -->\n| Requirement | Test tier | Result | Evidence |\n| --- | --- | --- | --- |\n'
	for _v_id in R1 R2 R3 R4 runtime/R1 runtime/R9; do
		printf '| %s | suite | pass | https://ci.invalid/runs/4 |\n' "$_v_id"
	done
} >"$SCRATCH/v-body-plain.md"
v_said_none() { staged_prompt | sed -n 's/^- no requirement text was found for \(.*\)$/\1/p' | tr '\n' ' '; }
rm -rf "$V_STATE"
V_BODY="$SCRATCH/v-body-plain.md"
v_dispatch vstub --pr 86 --ticket T-07
[ "$T_STATUS" = 0 ] && [ "$(cat "$V_STATE/pin/1.spec" 2>/dev/null)" = 'R1. The ledger SHALL balance.' ] &&
	pass "T-248: a plain id is staged with its requirement's text, its PRD and the living spec agreeing" ||
	fail "T-248: exit $T_STATUS, R1 staged '$(cat "$V_STATE/pin/1.spec" 2>/dev/null)': $T_ERR"
[ "$(cat "$V_STATE/pin/2.spec" 2>/dev/null)" = 'R2. Not delivered yet.' ] &&
	pass "T-248: …a plain id its living spec does not hold is staged with the PRD's text" ||
	fail "T-248: R2 staged '$(cat "$V_STATE/pin/2.spec" 2>/dev/null)'"
[ -f "$V_STATE/pin/3.spec" ] && [ ! -s "$V_STATE/pin/3.spec" ] && [ -f "$V_STATE/pin/4.spec" ] && [ ! -s "$V_STATE/pin/4.spec" ] &&
	pass "T-248: …and two differing texts, or a line the ticket's PRD never wrote, are no text, never a guess" ||
	fail "T-248: R3 staged '$(cat "$V_STATE/pin/3.spec" 2>/dev/null)', R4 '$(cat "$V_STATE/pin/4.spec" 2>/dev/null)'"
[ "$(v_said_none)" = 'R3 R4 runtime/R9 ' ] &&
	pass "T-248: the prompt says for each row with no text that none was found, by its id alone" ||
	fail "T-248: the prompt says no text was found for '$(v_said_none)', not for R3, R4 and runtime/R9"
_t_has "$(staged_prompt)" 'It still takes its pin line:' &&
	pass "T-248: …and that the row still takes its pin line, which an empty file alone would deny" ||
	fail "T-248: the prompt does not say a row with no text still takes its pin line"
case "$(staged_prompt)" in
*'The ledger SHALL balance'* | *'Another PRD'*) fail "T-248: a requirement's text reached the prompt — it is data, staged in a file" ;;
*) pass "T-248: …and no requirement's text is in the prompt itself" ;;
esac
# A ticket under no PRD, and an issue, name no PRD to read a plain id from.
v_dispatch vstub --pr 87 --ticket T-08
_v_orphan=$(v_said_none)
v_dispatch vstub --pr 88
[ "$_v_orphan" = 'R1 R2 R3 R4 runtime/R9 ' ] && [ "$(v_said_none)" = "$_v_orphan" ] && [ ! -s "$V_STATE/pin/1.spec" ] &&
	pass "T-248: a ticket under no PRD, and a forge issue, say so for every plain id" ||
	fail "T-248: under no PRD the prompt named '$_v_orphan', for an issue '$(v_said_none)'"
V_BODY="$SCRATCH/v-body.md"
v_dispatch vstub --pr 88
unset V_BODY
[ "$T_STATUS" = 0 ] && [ -z "$(v_said_none)" ] &&
	pass "T-248: where every row has its text the prompt says nothing of the kind" ||
	fail "T-248: exit $T_STATUS, the prompt says no text was found for '$(v_said_none)'"

# ---------------------------------------------------------------------------
banner "5. EVERY skill, in BOTH policies, resolves to a model something can run"
# ---------------------------------------------------------------------------
# The declaration is only worth having if it ends in an executable spawn. For
# every skill on the roster, under each agent harness's policy: the phase maps
# to a tier, the tier resolves to a non-empty model, and that model is
# reachable by exactly one of the two paths — an in-session spawn word when it
# is local, a dispatch to a declared agent harness when it crosses. A tier
# that is neither is the silent inherit the whole mechanism exists to stop.
for cfg in scripts/agents.kit.config.sh scripts/agents.kit.codex.config.sh; do
	_clabel=$(basename "$cfg")
	_unreachable=0
	_checked=0
	for d in .agents/skills/*/; do
		[ -f "$d/SKILL.md" ] || continue
		_skill=$(basename "$d")
		_tier_args=$(sh "$DISPATCH" --tier-of "$_skill") || {
			fail "$_clabel: /$_skill has no tier"
			continue
		}
		_checked=$((_checked + 1))
		# shellcheck disable=SC2086  # one or two words, by construction
		_model=$(AGENTS_CONFIG="$cfg" sh "$ROOT/scripts/agents.lib.sh" $_tier_args 2>/dev/null)
		# shellcheck disable=SC2086
		_harness=$(AGENTS_CONFIG="$cfg" sh "$ROOT/scripts/agents.lib.sh" --harness $_tier_args 2>/dev/null)
		if [ -z "$_model" ]; then
			fail "$_clabel: /$_skill ($_tier_args) resolves to no model — it would inherit the session silently"
			_unreachable=$((_unreachable + 1))
			continue
		fi
		if [ -n "$_harness" ]; then
			# A crossing must name an agent harness the policy declares AND
			# gave a command template, or the dispatch dies at run time.
			# Whether it is declared is the resolver's answer, asked of its
			# agents_split_harness under this policy — the one membership
			# test (#597), never a copy kept here to drift from it.
			_split=$(
				. "$ROOT/scripts/agents.lib.sh"
				. "$cfg" >/dev/null 2>&1
				AGENTS_TIER_QUIET=1
				agents_split_harness "$_harness:$_model"
				printf '%s' "$_ah_harness"
			)
			_cmdvar="AGENT_HARNESS_$(printf '%s' "$_harness" | tr 'a-z-' 'A-Z_')_CMD"
			_cmd=$(AGENTS_CONFIG="$cfg" sh -c '. "$0" 2>/dev/null; eval printf "%s" "\$$1"' "$cfg" "$_cmdvar")
			case "$_split" in
			"$_harness") : ;;
			*)
				fail "$_clabel: /$_skill crosses to '$_harness', which AGENT_HARNESSES does not declare"
				_unreachable=$((_unreachable + 1))
				continue
				;;
			esac
			[ -n "$_cmd" ] || {
				fail "$_clabel: /$_skill crosses to '$_harness', which has no ${_cmdvar} — the dispatch would die at run time"
				_unreachable=$((_unreachable + 1))
				continue
			}
		elif [ "$cfg" = scripts/agents.kit.config.sh ]; then
			# Local to Claude Code: the in-session spawn parameter takes the
			# family word, so a pinned id must fold to one it accepts.
			# shellcheck disable=SC2086
			_alias=$(sh "$ROOT/scripts/agents.kit.sh" --alias $_tier_args)
			case "$_alias" in
			fable | opus | sonnet | haiku) : ;;
			*)
				fail "$_clabel: /$_skill resolves to '$_model', which folds to '$_alias' — not a word the spawn parameter accepts"
				_unreachable=$((_unreachable + 1))
				;;
			esac
		fi
	done
	[ "$_checked" -ge 17 ] && [ "$_unreachable" = 0 ] &&
		pass "$_clabel: all $_checked skills resolve to a model that is actually runnable" ||
		fail "$_clabel: $_unreachable of $_checked skills resolve to nothing runnable"
done

# And the phases are not all the same answer: a policy where every phase
# resolved to one model would pass everything above and mean nothing.
_distinct=$(for ph in planner implementer tester mechanical reviewer; do
	sh "$DISPATCH" --phase-tier "$ph" | while read -r a b; do
		AGENTS_CONFIG=scripts/agents.kit.config.sh sh "$ROOT/scripts/agents.lib.sh" $a $b 2>/dev/null
	done
done | sort -u | grep -c .)
[ "$_distinct" -ge 3 ] &&
	pass "the five phases resolve to $_distinct distinct models — the phase changes the answer" ||
	fail "the five phases resolve to only $_distinct model(s) — the phase is not changing anything"

t_done "skill phases"
