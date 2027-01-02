#!/bin/sh
# tests/replay-run.test.sh — the review replay's `run` step (PRD-16, T-102):
# `sh scripts/replay.kit.sh run [--trials <1..5>] [--set test|tuning]
# [--dry-run]`, run in a repository whose cases `cases` already built, reviews
# each case of the set at its reviewed commit, trial after trial, with the
# review worker contract and then the verifier, and posts nothing.
#
# The acceptance tests T-102's build must turn green unedited, one banner per
# requirement the ticket covers (replay/R8 to R13; R8 twice, the second its
# `--set tuning` widening, the operator's amendment of 2026-12-04). Each drives
# the replay only through its seam: the command, run with the fixture
# repository as its working directory, its stdout and stderr, its exit status,
# the files it leaves under `.replay/`, and what reached the stub spawns.
#
# NO REAL MODEL CALL. The reviewer and the verifier are ONE STUB AGENT HARNESS
# script, reached through the same policy indirection tests/agent-dispatch.test.sh
# drives: a tier policy whose AGENT_HARNESSES names two harnesses, `stub` (the
# reviewer tier) and `rival` (the verifier's cross-provider candidate), each
# with an AGENT_HARNESS_<TOKEN>_CMD template that runs the stub. The policy is
# planted where the kit's own tier resolver reads it — the stub kit tree's
# `scripts/agents.kit.config.sh`, the tree being a copy of this kit with that
# file, the trace policy's TRACE_DIR and nothing else changed — and
# $AGENTS_CONFIG names it too. A replay that keeps its own templates for the
# real agent harnesses (T-101's decision) still runs these two through the
# tier policy's, the only templates that name them. `claude` and `codex` on
# PATH are tripwires that record and fail: no suite runs a real one.
#
# The stub records each spawn under $SPAWNS/<nnn>-<role>/: its prompt, the
# files the prompt names (a staged diff, spec or findings file, read the way a
# worker reads them), its environment, its model, and the fixture's worktree
# list at the moment it ran. It answers as the worker contract asks — a
# `REVIEWED: <sha>` first line naming the linked worktree's HEAD, a VERDICT,
# both axes — the reviewer with one LOW finding on the case's one added line,
# tagged with the trial's nonce `stub-finding-<nnn>`, and the verifier with a
# `finding:` verdict on that finding. With $FAILFILE present, it prints one
# error line and exits 1 instead.
#
# The forge is a stub `gh` on PATH that records every call, and the run's
# environment carries a fixture forge credential in GH_TOKEN, GITHUB_TOKEN and
# the two enterprise names, so a credential reaching a spawn is visible.
#
# Stored reports, as these tests read them: a file under `.replay/`, outside
# `cases/` and `split`, whose first line is `REVIEWED: <sha>`; a file whose
# name ends `.envelope` is the harness's raw output (T-101's stored shape) and
# is not counted again.
#
# The fixture: six old PRs, #11 to #16, each adding one page `docs/c<N>.md`
# whose one line is `marker-pr-<N>`, merged in that order 600 to 550 days
# back, each merge message carrying the PR's title and a body paragraph, an
# even one under the landing script's idempotency marker (ADR-0068).
# None is ever repaired, so all six are control cases, and `cases` puts the
# newest third, #15 and #16, in the test set and #11 to #14 in the tuning set.
#
# Usage: sh tests/replay-run.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

NOW_S=$(date +%s)

# --- the stub kit tree ---------------------------------------------------------
TREE="$SCRATCH/kit"
t_kit_tree "$KIT" "$TREE"
REPLAY="$TREE/scripts/replay.kit.sh"
# The trace goes to scratch, never to a checkout's own `.trace`.
printf "\nTRACE_DIR='%s'\n" "$SCRATCH/trace" >>"$TREE/scripts/trace.kit.config.sh"

# --- the stub agent harness, the tripwires and the stub forge ------------------
BIN="$SCRATCH/bin"
SPAWNS="$SCRATCH/spawns"
FAILFILE="$SCRATCH/stub-fail"
REPOFILE="$SCRATCH/fixture-repo"
FORGE_LOG="$SCRATCH/forge.log"
REAL_LOG="$SCRATCH/real-harness.log"
mkdir -p "$BIN" "$SPAWNS"
STUB="$SCRATCH/stub-agent-harness"
{
	printf "SPAWNS='%s'\n" "$SPAWNS"
	printf "FAILFILE='%s'\n" "$FAILFILE"
	printf "REPOFILE='%s'\n" "$REPOFILE"
} >"$SCRATCH/stub.env"
cat >"$STUB" <<'STUB_EOF'
#!/bin/sh
# The stub agent harness: <role> [--model <id>] < prompt
. "$(dirname "$0")/stub.env"
role=$1
shift
model=''
while [ $# -gt 0 ]; do
	[ "$1" = --model ] && model=${2:-}
	shift
done
n=$(ls "$SPAWNS" | wc -l)
n=$((n + 1))
while ! mkdir "$SPAWNS/$(printf %03d "$n")-$role" 2>/dev/null; do n=$((n + 1)); done
nnn=$(printf %03d "$n")
d="$SPAWNS/$nnn-$role"
cat >"$d/prompt"
printf '%s\n' "$model" >"$d/model"
env >"$d/env"
pwd >"$d/cwd"
(
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
	git -C "$(cat "$REPOFILE")" worktree list --porcelain
) >"$d/worktrees" 2>&1
# The files the prompt names, read as a worker reads them.
for p in $(grep -oE '/[^[:space:]`"<>()]+' "$d/prompt" | sed 's/[.,;:]*$//' | sort -u); do
	[ -f "$p" ] && { printf '=== %s\n' "$p"; cat "$p"; }
done >"$d/files" 2>/dev/null
cat "$d/prompt" "$d/files" >"$d/seen"
if [ -e "$FAILFILE" ]; then
	echo "error: stub agent harness refused the spawn (fixture failure)" >&2
	exit 1
fi
sha=$(awk '/^HEAD / { if (n++) { print $2; exit } }' "$d/worktrees")
[ -n "$sha" ] || sha=$(grep -oE '[0-9a-f]{40}' "$d/prompt" | head -n 1)
marker=$(grep -oE 'marker-pr-[0-9]+' "$d/seen" | head -n 1)
page="docs/c${marker#marker-pr-}.md"
if [ "$role" = reviewer ]; then
	printf '%s\n' "stub-finding-$nnn" >"$d/nonce"
	cat <<EOF
REVIEWED: $sha
VERDICT: not blocking — stub reviewer, one LOW finding

## Axis 1 — Standards

#### CRITICAL
— none found.

#### HIGH
— none found.

#### MEDIUM
— none found.

#### LOW
**L-1** \`$page:1\` — stub-finding-$nnn $page:1 $marker
↳ fix: none; the stub reviewed the case.

## Axis 2 — Behavior (for a human)

✅ SPECIFIED    the page the PR named.
EOF
else
	judged=$(grep -oE 'stub-finding-[0-9]+ [^ ]+ marker-pr-[0-9]+' "$d/seen" | sort -u)
	printf '%s\n' "$judged" | sed -n 's/^\(stub-finding-[0-9]*\) .*/\1/p' >"$d/saw"
	cat <<EOF
REVIEWED: $sha
VERDICT: no findings — stub verifier, the kit's findings judged

## Axis 1 — Standards

#### CRITICAL
— none found.

#### HIGH
— none found.

#### MEDIUM
— none found.

#### LOW
— none found.

## Axis 2 — Behavior (for a human)

✅ SPECIFIED    the page the PR named.

EOF
	printf '%s\n' "$judged" | awk 'NF == 3 { print "finding: L-1 — confirmed — " $2 " — " $3 }'
fi
STUB_EOF
chmod +x "$STUB"

for _h in claude codex; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\necho "%s: a real agent harness was called" >&2\nexit 97\n' \
		"$_h" "$REAL_LOG" "$_h" >"$BIN/$_h"
	chmod +x "$BIN/$_h"
done
printf '#!/bin/sh\necho "gh $*" >>"%s"\necho "gh: the stub forge refuses every call" >&2\nexit 1\n' "$FORGE_LOG" >"$BIN/gh"
chmod +x "$BIN/gh"

POLICY="$TREE/scripts/agents.kit.config.sh"
cat >"$POLICY" <<CFG
AGENT_HARNESSES='stub rival'
AGENT_HARNESS_STUB_CMD='$STUB reviewer {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_HARNESS_RIVAL_CMD='$STUB verifier {model_flag} < {prompt_file}'
AGENT_HARNESS_RIVAL_MODEL_FLAG='--model {model}'
AGENT_TIER_PLANNER='stub:model-for-planning'
AGENT_TIER_IMPLEMENTER='stub:model-for-building'
AGENT_TIER_MECHANICAL='stub:model-for-chores'
AGENT_TIER_REVIEWER='stub:model-for-reviewing'
AGENT_TIER_REVIEWER_FALLBACK='stub:model-for-reviewing-too'
AGENT_KIT_PROVIDER_CLAUDE_CODE='home'
AGENT_KIT_PROVIDER_STUB='home'
AGENT_KIT_PROVIDER_RIVAL='away'
AGENT_KIT_VERIFIER_CANDIDATES='rival:model-for-verifying'
AGENT_HARNESS_STUB_REPLAY_CONFINED='yes'
AGENT_HARNESS_RIVAL_REPLAY_CONFINED='yes'
CFG

CRED=ghp_replayFixtureForgeCredential0123456789

# --- the fixture repository ------------------------------------------------------
# at <days ago> — date every commit and merge that follows that many days back.
at() {
	_at=$((NOW_S - $1 * 86400))
	GIT_AUTHOR_DATE="@$_at +0000"
	GIT_COMMITTER_DATE="@$_at +0000"
	export GIT_AUTHOR_DATE GIT_COMMITTER_DATE
}
t_repo
R=$REPO
printf '%s\n' "$R" >"$REPOFILE"
at 900
printf 'seed\n' >"$R/README.md"
git -C "$R" add -A && git -C "$R" commit -q -m 'chore: seed'
_d=600
for _n in 11 12 13 14 15 16; do
	at "$_d"
	git -C "$R" checkout -q -b "b$_n" main
	mkdir -p "$R/docs"
	printf 'marker-pr-%s\n' "$_n" >"$R/docs/c$_n.md"
	git -C "$R" add -A && git -C "$R" commit -q -m "feat(c): page $_n"
	git -C "$R" checkout -q main
	_key=
	[ $((_n % 2)) = 1 ] || _key='<!-- idempotency: key=r1:merge -->'
	git -C "$R" merge -q --no-ff "b$_n" -m "Merge pull request #$_n from fixture/b$_n" ${_key:+-m "$_key"} \
		-m "feat(c): page $_n" -m "Body of PR $_n: the page for readers of chapter $_n."
	_d=$((_d - 10))
done
t_exec sh -c 'cd "$1" && sh "$2" cases' _ "$R" "$REPLAY"
[ "$T_STATUS" = 0 ] || {
	fail "the fixture's cases could not be built (exit $T_STATUS): $T_ERR"
	t_done "replay-run"
	exit 1
}

# reviewed_of <pr> — the case's reviewed commit, as `cases` wrote it.
reviewed_of() { sed -n 's/^reviewed: //p' "$(grep -lx "pr: $1" "$R"/.replay/cases/* | head -n 1)"; }
# set_of <set> — the PRs the frozen split places in that set, sorted.
set_of() { awk -v s="$1" '$1 == s { print $2 }' "$R/.replay/split" | sort -n | tr '\n' ' '; }

# replay <args…> — the command under test, from the fixture's root, with the
# stub forge and tripwires first on PATH, the stub policy, and a forge
# credential in the environment.
replay() {
	t_exec env -C "$R" -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u TRACE_RUN -u TRACE_PARENT \
		PATH="$BIN:$PATH" AGENTS_CONFIG="$POLICY" TRACE_CONFIG="$TREE/scripts/trace.kit.config.sh" \
		AGENT_SESSION_MODEL=stub:model-for-building \
		GH_TOKEN="$CRED" GITHUB_TOKEN="$CRED" GH_ENTERPRISE_TOKEN="$CRED" GITHUB_ENTERPRISE_TOKEN="$CRED" \
		sh "$REPLAY" run "$@"
}

# spawn_mark — the number of spawns so far; spawns_after <mark> [<role>] —
# the spawn directories made since, in order.
spawn_mark() { ls "$SPAWNS" | wc -l | tr -d ' '; }
spawns_after() {
	ls "$SPAWNS" | sort | awk -v m="$1" -v r="${2:-}" 'NR > m && (r == "" || $0 ~ ("-" r "$")) { print }'
}
# count_after <mark> [<role>] — how many.
count_after() { spawns_after "$@" | grep -c .; }
# markers_after <mark> <role> — the case markers those spawns saw, sorted, unique.
markers_after() {
	for _s in $(spawns_after "$1" "$2"); do
		grep -oE 'marker-pr-[0-9]+' "$SPAWNS/$_s/seen" | head -n 1 | sed 's/marker-pr-//'
	done | sort -nu | tr '\n' ' '
}
# report_files — every stored report under .replay/, one path per line.
report_files() {
	(cd "$R" && find .replay -type f ! -path '.replay/cases/*' ! -name split ! -name '*.envelope' 2>/dev/null) |
		while IFS= read -r _f; do
			head -n 1 "$R/$_f" | grep -q '^REVIEWED: ' && printf '%s\n' "$_f"
		done | sort
}
# linked_worktrees — the fixture's worktrees besides its main one.
linked_worktrees() { git -C "$R" worktree list --porcelain | grep -c '^worktree ' | awk '{ print $1 - 1 }'; }

TEST_SET="15 16 "
TUNING_SET="11 12 13 14 "
[ "$(set_of test)" = "$TEST_SET" ] && [ "$(set_of tuning)" = "$TUNING_SET" ] &&
	pass "the fixture's test set is #15 and #16, its tuning set #11 to #14" ||
	fail "the fixture's split is test '$(set_of test)', tuning '$(set_of tuning)' — the claims below assume #15 #16 and #11-#14"

# ---------------------------------------------------------------------------
banner "replay/R8: run reviews each test-set case at its reviewed commit in a throwaway worktree, removed after the case"
# ---------------------------------------------------------------------------
_m=$(spawn_mark)
replay --trials 1
expect_status 0 "run --trials 1 exits 0"
[ "$(count_after "$_m" reviewer)" = 2 ] && pass "one reviewer spawn per test-set case, two in all" ||
	fail "the run made $(count_after "$_m" reviewer) reviewer spawn(s), expected 2"
[ "$(markers_after "$_m" reviewer)" = "$TEST_SET" ] && pass "the reviewers saw the test-set cases #15 and #16, and no tuning case" ||
	fail "the reviewers saw cases '$(markers_after "$_m" reviewer)', expected '$TEST_SET'"
_ok=0 _bad=''
for _s in $(spawns_after "$_m" reviewer); do
	_p=$(grep -oE 'marker-pr-[0-9]+' "$SPAWNS/$_s/seen" | head -n 1 | sed 's/marker-pr-//')
	_wt_n=$(grep -c '^worktree ' "$SPAWNS/$_s/worktrees")
	_wt_head=$(awk '/^HEAD / { if (n++) { print $2; exit } }' "$SPAWNS/$_s/worktrees")
	if [ -n "$_p" ] && [ "$_wt_n" = 2 ] && [ "$_wt_head" = "$(reviewed_of "$_p")" ]; then
		_ok=$((_ok + 1))
	else
		_bad="$_bad $_s(case ${_p:-none}, $_wt_n worktree(s), linked HEAD ${_wt_head:-none})"
	fi
done
[ "$_ok" = 2 ] && [ -z "$_bad" ] &&
	pass "while each reviewer ran, one linked worktree stood at that case's reviewed commit, and only one" ||
	fail "a reviewer ran without its case's worktree:$_bad"
[ "$(linked_worktrees)" = 0 ] && pass "after the run the fixture holds no linked worktree" ||
	fail "after the run the fixture still holds $(linked_worktrees) linked worktree(s): $(git -C "$R" worktree list)"
_left=''
for _s in $(spawns_after "$_m" reviewer); do
	_w=$(awk '/^worktree / { if (n++) { print substr($0, 10); exit } }' "$SPAWNS/$_s/worktrees")
	[ -n "$_w" ] && [ -e "$_w" ] && _left="$_left $_w"
done
[ -z "$_left" ] && pass "and every worktree a case ran in is gone from disk" ||
	fail "worktrees left on disk:$_left"

# ---------------------------------------------------------------------------
banner "replay/R8: --set tuning runs the tuning cases, and only them"
# ---------------------------------------------------------------------------
_m=$(spawn_mark)
replay --set tuning --trials 1
expect_status 0 "run --set tuning --trials 1 exits 0"
[ "$(count_after "$_m" reviewer)" = 4 ] && pass "one reviewer spawn per tuning case, four in all" ||
	fail "the tuning run made $(count_after "$_m" reviewer) reviewer spawn(s), expected 4"
[ "$(markers_after "$_m" reviewer)" = "$TUNING_SET" ] && pass "the reviewers saw #11 to #14, and no test-set case" ||
	fail "the tuning run's reviewers saw cases '$(markers_after "$_m" reviewer)', expected '$TUNING_SET'"
[ "$(linked_worktrees)" = 0 ] && pass "and left no linked worktree" ||
	fail "the tuning run left $(linked_worktrees) linked worktree(s)"
_m=$(spawn_mark)
replay --set test --trials 1
expect_status 0 "run --set test --trials 1 exits 0"
[ "$(markers_after "$_m" reviewer)" = "$TEST_SET" ] && pass "--set test runs the test set, as the default does" ||
	fail "--set test ran cases '$(markers_after "$_m" reviewer)', expected '$TEST_SET'"

# ---------------------------------------------------------------------------
banner "replay/R10: --trials runs that many trials per case, from 1 to 5, and refuses 0 and 6 with exit 2"
# ---------------------------------------------------------------------------
_before=$(report_files)
_m=$(spawn_mark)
replay --trials 3
expect_status 0 "run --trials 3 exits 0"
R10_MARK=$_m
[ "$(count_after "$_m" reviewer)" = 6 ] && [ "$(count_after "$_m" verifier)" = 6 ] &&
	pass "three trials of two cases: six reviewer and six verifier spawns" ||
	fail "--trials 3 made $(count_after "$_m" reviewer) reviewer and $(count_after "$_m" verifier) verifier spawn(s), expected 6 and 6"
_new=$(printf '%s\n' "$(report_files)" | grep -vxF -e "$_before" | grep .)
[ -z "$_before" ] && _new=$(report_files)
for _p in 15 16; do
	_sha=$(reviewed_of "$_p")
	_mine=$(printf '%s\n' "$_new" | while IFS= read -r _f; do
		[ -n "$_f" ] && head -n 1 "$R/$_f" | grep -qx "REVIEWED: $_sha" && printf '%s\n' "$_f"
	done)
	_n=$(printf '%s\n' "$_mine" | grep -c .)
	_rv=$(printf '%s\n' "$_mine" | while IFS= read -r _f; do [ -n "$_f" ] && grep -l '^VERDICT: .*stub reviewer' "$R/$_f"; done | grep -c .)
	_vf=$(printf '%s\n' "$_mine" | while IFS= read -r _f; do [ -n "$_f" ] && grep -l '^VERDICT: .*stub verifier' "$R/$_f"; done | grep -c .)
	[ "$_n" = 6 ] && [ "$_rv" = 3 ] && [ "$_vf" = 3 ] &&
		pass "case #$_p: its 3 trials stored 6 reports, 3 the reviewer's and 3 the verifier's" ||
		fail "case #$_p: the run stored $_n report(s) naming its commit ($_rv reviewer, $_vf verifier), expected 6 (3 and 3)"
done
for _t in 1 5; do
	_m=$(spawn_mark)
	replay --trials "$_t" --dry-run
	expect_status 0 "--trials $_t, the range's edge, is accepted (with --dry-run)"
done
for _t in 0 6; do
	_m=$(spawn_mark)
	replay --trials "$_t"
	expect_status 2 "--trials $_t is refused with exit 2"
	expect_err_has "--trials" "and the refusal names --trials"
	[ "$(count_after "$_m")" = 0 ] && pass "--trials $_t spawns nothing" ||
		fail "--trials $_t made $(count_after "$_m") spawn(s)"
done

# ---------------------------------------------------------------------------
banner "replay/R9: each trial stages the review worker contract, the case's diff and the PR body, then the verifier contract with that trial's kit findings"
# ---------------------------------------------------------------------------
# The contract's first line below its editor header, as the dispatcher sends it.
CONTRACT_LINE=$(awk '/^-->$/ { f = 1; next } f && NF { print; exit }' "$TREE/.agents/prompts/review-worker.md")
[ -n "$CONTRACT_LINE" ] && pass "the worker contract's first line is read from .agents/prompts/review-worker.md" ||
	fail "no line read from the worker contract"
_n=0 _bad=''
for _s in $(spawns_after "$R10_MARK" reviewer); do
	_n=$((_n + 1))
	_p=$(grep -oE 'marker-pr-[0-9]+' "$SPAWNS/$_s/seen" | head -n 1 | sed 's/marker-pr-//')
	_seen="$SPAWNS/$_s/seen"
	grep -qF -- "$CONTRACT_LINE" "$_seen" || _bad="$_bad $_s:no-contract"
	grep -qx "+marker-pr-$_p" "$_seen" || _bad="$_bad $_s:no-diff"
	grep -qF "feat(c): page $_p" "$_seen" || _bad="$_bad $_s:no-title"
	grep -qF "Body of PR $_p: the page for readers of chapter $_p." "$_seen" || _bad="$_bad $_s:no-body"
	! grep -qF 'idempotency: key=' "$_seen" || _bad="$_bad $_s:the-landing's-key"
	grep -q "^+++ b/docs/c$_p.md" "$_seen" || _bad="$_bad $_s:no-diff-header"
done
[ "$_n" -gt 0 ] && [ -z "$_bad" ] &&
	pass "each of the $_n reviewer spawns saw the worker contract, its case's diff, and the PR's title and body as the spec" ||
	fail "reviewer spawns missing what R9 stages ($_n spawn(s)):${_bad:- none ran}"
_n=0 _bad=''
for _s in $(spawns_after "$R10_MARK" verifier); do
	_n=$((_n + 1))
	_seen="$SPAWNS/$_s/seen"
	grep -qF "You are the verifier" "$_seen" || _bad="$_bad $_s:no-verifier-role"
	grep -qF -- "$CONTRACT_LINE" "$_seen" || _bad="$_bad $_s:no-contract"
	[ "$(grep -c . "$SPAWNS/$_s/saw" 2>/dev/null)" = 1 ] || _bad="$_bad $_s:saw-$(grep -c . "$SPAWNS/$_s/saw" 2>/dev/null)-findings"
done
[ "$_n" = 6 ] && [ -z "$_bad" ] &&
	pass "each of the 6 verifier spawns saw the verifier's role, the worker contract and exactly one trial's kit finding" ||
	fail "verifier spawns missing what R9 stages ($_n spawn(s)):${_bad:- none ran}"
_nonces=$(for _s in $(spawns_after "$R10_MARK" reviewer); do cat "$SPAWNS/$_s/nonce" 2>/dev/null; done | sort)
_saw=$(for _s in $(spawns_after "$R10_MARK" verifier); do cat "$SPAWNS/$_s/saw" 2>/dev/null; done | sort)
[ -n "$_nonces" ] && [ "$_nonces" = "$_saw" ] &&
	pass "every trial's kit finding reached exactly one verifier: its own trial's" ||
	fail "the reviewers' findings '$(printf '%s' "$_nonces" | tr '\n' ' ')' and what the verifiers judged '$(printf '%s' "$_saw" | tr '\n' ' ')' differ"
_bad=''
for _s in $(spawns_after "$R10_MARK" verifier); do
	_f=$(cat "$SPAWNS/$_s/saw" 2>/dev/null)
	_vp=$(grep -oE 'marker-pr-[0-9]+' "$SPAWNS/$_s/seen" | sort -u | tr '\n' ' ')
	for _r in $(spawns_after "$R10_MARK" reviewer); do
		[ "$(cat "$SPAWNS/$_r/nonce" 2>/dev/null)" = "$_f" ] || continue
		_rp=$(grep -oE 'marker-pr-[0-9]+' "$SPAWNS/$_r/seen" | head -n 1)
		case " $_vp" in *" $_rp "*) ;; *) _bad="$_bad $_s" ;; esac
	done
done
[ -z "$_bad" ] && pass "and each verifier judged it on the same case its reviewer reviewed" ||
	fail "verifiers that judged a finding on another case:$_bad"
_bad=''
for _s in $(spawns_after "$R10_MARK" reviewer); do
	[ "$(cat "$SPAWNS/$_s/model")" = model-for-reviewing ] || _bad="$_bad $_s:$(cat "$SPAWNS/$_s/model")"
done
for _s in $(spawns_after "$R10_MARK" verifier); do
	[ "$(cat "$SPAWNS/$_s/model")" = model-for-verifying ] || _bad="$_bad $_s:$(cat "$SPAWNS/$_s/model")"
done
[ -z "$_bad" ] && pass "the reviewer ran on the model the tier resolver names, the verifier on the walk's cross-provider candidate" ||
	fail "spawns on another model:$_bad"

# ---------------------------------------------------------------------------
banner "replay/R11: the run posts nothing to the forge and hands no forge credential to a reviewer or verifier"
# ---------------------------------------------------------------------------
[ "$(spawn_mark)" -gt 0 ] && pass "the runs above spawned reviewers and verifiers, so the claims below hold of something" ||
	fail "no run above spawned anything — the claims below would hold of nothing"
[ ! -s "$FORGE_LOG" ] && pass "the stub forge recorded no call" ||
	fail "the stub forge was called: $(tr '\n' ';' <"$FORGE_LOG")"
_leak=$(grep -lF "$CRED" "$SPAWNS"/*/env "$SPAWNS"/*/seen 2>/dev/null | sed "s#^$SPAWNS/##" | tr '\n' ' ')
[ -z "$_leak" ] && pass "no spawn's environment, prompt or staged file holds the forge credential" ||
	fail "the forge credential reached: $_leak"
_named=$(grep -lE '^(GH_TOKEN|GITHUB_TOKEN|GH_ENTERPRISE_TOKEN|GITHUB_ENTERPRISE_TOKEN)=.' "$SPAWNS"/*/env 2>/dev/null | sed "s#^$SPAWNS/##" | tr '\n' ' ')
[ -z "$_named" ] && pass "and no spawn's environment sets a forge token variable at all" ||
	fail "a forge token variable is set in: $_named"
[ ! -s "$REAL_LOG" ] && pass "no real agent harness was called" ||
	fail "a real agent harness was called: $(tr '\n' ';' <"$REAL_LOG")"

# ---------------------------------------------------------------------------
banner "replay/R12: --dry-run prints the cases, trials and spawns it would make, and spawns nothing"
# ---------------------------------------------------------------------------
# has_number <n> — stdout holds n as a number of its own.
has_number() { printf '%s\n' "$T_OUT" | grep -qE "(^|[^0-9.])$1([^0-9.]|\$)"; }
_before=$(report_files)
_m=$(spawn_mark)
replay --trials 5 --dry-run
expect_status 0 "run --trials 5 --dry-run exits 0"
has_number 2 && pass "it prints the test set's 2 cases" || fail "no case count 2 in: $T_OUT"
{ has_number 5 || has_number 10; } && pass "it prints the trials, 5 per case (10 in all)" || fail "no trial count 5 or 10 in: $T_OUT"
has_number 20 && pass "it prints the 20 spawns, a reviewer and a verifier per trial" || fail "no spawn count 20 in: $T_OUT"
[ "$(count_after "$_m")" = 0 ] && pass "and spawns nothing" || fail "--dry-run made $(count_after "$_m") spawn(s)"
[ "$(linked_worktrees)" = 0 ] && pass "and adds no worktree" || fail "--dry-run left $(linked_worktrees) linked worktree(s)"
[ "$(report_files)" = "$_before" ] && pass "and stores no report" || fail "--dry-run stored a report"
_m=$(spawn_mark)
replay --set tuning --trials 3 --dry-run
expect_status 0 "run --set tuning --trials 3 --dry-run exits 0"
has_number 4 && pass "it prints the tuning set's 4 cases" || fail "no case count 4 in: $T_OUT"
{ has_number 3 || has_number 12; } && pass "it prints the trials, 3 per case (12 in all)" || fail "no trial count 3 or 12 in: $T_OUT"
has_number 24 && pass "it prints the 24 spawns" || fail "no spawn count 24 in: $T_OUT"
[ "$(count_after "$_m")" = 0 ] && pass "and spawns nothing" || fail "--dry-run made $(count_after "$_m") spawn(s)"

# ---------------------------------------------------------------------------
banner "replay/R13: three spawns failing with the same signature in a row stop the run, which prints the signature"
# ---------------------------------------------------------------------------
touch "$FAILFILE"
_m=$(spawn_mark)
replay --trials 5
rm -f "$FAILFILE"
[ "$T_STATUS" != 0 ] && pass "the run stops with a non-zero exit ($T_STATUS)" ||
	fail "the run exited 0 though every spawn failed"
[ "$(count_after "$_m")" = 3 ] && [ "$(count_after "$_m" reviewer)" = 3 ] &&
	pass "it stopped at the third failing spawn, of the 20 its ten trials would make" ||
	fail "the failing run made $(count_after "$_m") spawn(s) ($(count_after "$_m" reviewer) reviewer), expected 3, all reviewers"
case "$T_OUT
$T_ERR" in
*"stub agent harness refused the spawn"*) pass "and printed the signature, naming the failure's first error line" ;;
*) fail "the stop does not print the signature's error line: out '$T_OUT' err '$T_ERR'" ;;
esac
[ "$(linked_worktrees)" = 0 ] && pass "and left no linked worktree behind" ||
	fail "the stopped run left $(linked_worktrees) linked worktree(s)"

# ---------------------------------------------------------------------------
banner "replay/R26: a program that cannot run the broker's check stops the run, and no report is marked invalid for it"
# ---------------------------------------------------------------------------
# A program older than the scripts: the real one, less the broker's subcommand,
# which it refuses as it does any word it does not know, usage and exit 2. Given
# a word, it refuses only a call carrying it.
PROGRAM=$(command -v agentic-sdlc)
old_program() {
	cat >"$BIN/agentic-sdlc" <<EOF
#!/bin/sh
case "\$*" in
forge-broker-kit*"${1:-}"*) echo "usage: agentic-sdlc version" >&2; exit 2 ;;
esac
exec "$PROGRAM" "\$@"
EOF
	chmod +x "$BIN/agentic-sdlc"
}
# stopped_on <role> <spawns> — the run just made stopped at <role>'s check.
stopped_on() {
	_run=$(ls -d "$R"/.replay/runs/* | grep -vxF -e "$_runs")
	expect_status 1 "the run stops at the $1's check, exit 1"
	expect_err_has "$BIN/agentic-sdlc" "and names the program it could not run"
	expect_err_has "exit 2" "and the status the check ended with"
	[ "$(count_after "$_m")" = "$2" ] && pass "and spawns nothing after that check" ||
		fail "the run made $(count_after "$_m") spawn(s), expected $2"
	[ -s "$_run/pr-15/trial-1/$1.report" ] && [ ! -e "$_run/pr-15/trial-1/$1.check" ] &&
		pass "the $1's report is stored with no check, so nothing calls it invalid" ||
		fail "the $1's report or check is wrong under $_run: $(ls "$_run/pr-15/trial-1" 2>&1 | tr '\n' ' ')"
	_bad=$(find "$_run" -name '*.check' -exec grep -Lx valid {} +)
	[ -z "$_bad" ] && pass "and the run holds no report marked invalid" || fail "marked invalid: $_bad"
	grep -q '^stopped: .*agentic-sdlc' "$_run/stopped" 2>/dev/null && pass "the stored run says it stopped, and on what" ||
		fail "no stop naming the program in $_run/stopped"
	[ "$(linked_worktrees)" = 0 ] && pass "and no linked worktree is left behind" ||
		fail "the stopped run left $(linked_worktrees) linked worktree(s)"
}
_m=$(spawn_mark) _runs=$(ls -d "$R"/.replay/runs/*)
old_program
replay --trials 1
stopped_on reviewer 1
_m=$(spawn_mark) _runs=$(ls -d "$R"/.replay/runs/*)
old_program --verifier
replay --trials 1
stopped_on verifier 2
rm -f "$BIN/agentic-sdlc"

t_done "replay-run"
