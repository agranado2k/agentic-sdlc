#!/bin/sh
# tests/replay-verdict-edges.test.sh — the review replay's verdict at its
# edges (PRD-16, T-105), beside the approved tests/replay-cost.test.sh, whose
# fixture this suite builds the same way: eighteen defect PRs and their fixes,
# a stub judge checked valid on ten labels, test-set runs written by hand
# with stubbed usage. The fixture is a deliberate copy of that suite's: the
# approved file may not be edited (its acceptance guard holds it), so it
# cannot source a shared one, and a shared fixture for the two suites is a
# behaviour-preserving refactor of its own (shared invariant §10). NO REAL
# MODEL CALL: `claude` and `codex` on PATH are tripwires, `gh` a stub forge.
#
# The edges:
#   - a previous run no report ever read through a valid judge keeps no
#     judge, so the verdict is `not comparable` and says it was never read;
#   - a partial cost on either side is said on the verdict line;
#   - a model with no price in the trace policy is counted, not priced: the
#     cost reads partial and stderr names the model; a malformed price is
#     named as malformed.
#
# Usage: sh tests/replay-verdict-edges.test.sh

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
printf "\nTRACE_DIR='%s'\n" "$SCRATCH/trace" >>"$TREE/scripts/trace.kit.config.sh"

# --- the stub judge, the tripwires and the stub forge ---------------------------
BIN="$SCRATCH/bin"
SPAWNS="$SCRATCH/spawns"
JUDGE_TABLE="$SCRATCH/judge-table"
FORGE_LOG="$SCRATCH/forge.log"
REAL_LOG="$SCRATCH/real-harness.log"
mkdir -p "$BIN" "$SPAWNS"
STUB="$SCRATCH/stub-agent-harness"
{
	printf "SPAWNS='%s'\n" "$SPAWNS"
	printf "JUDGE_TABLE='%s'\n" "$JUDGE_TABLE"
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
d="$SPAWNS/$(printf %03d "$n")-$role"
cat >"$d/prompt"
printf '%s\n' "$model" >"$d/model"
# The state: every file the prompt names, a directory read file by file.
for p in $(grep -oE '/[^[:space:]`"<>()]+' "$d/prompt" | sed 's/[.,;:]*$//' | sort -u); do
	if [ -f "$p" ]; then
		printf '=== %s\n' "$p"
		cat "$p"
	elif [ -d "$p" ]; then
		find "$p" -type f | sort | while IFS= read -r f; do
			printf '=== %s\n' "$f"
			cat "$f"
		done
	fi
done >"$d/files" 2>/dev/null
grep -oE 'judge-pair-[0-9]+' "$d/files" | sort -u >"$d/pairs"
if [ "$(grep -c . "$d/pairs")" != 1 ]; then
	echo "error: the stub judge was handed $(grep -c . "$d/pairs") pairs, not one" >&2
	exit 1
fi
pair=$(cat "$d/pairs")
answer=$(awk -v k="$pair" '$1 == k { print $2; exit }' "$JUDGE_TABLE")
printf '%s\n' "${answer:-none}" >"$d/answer"
if [ "$answer" = match ]; then
	printf 'match 0.91\nno-match 0.09\n'
else
	printf 'match 0.07\nno-match 0.93\n'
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
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$STUB judge {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_PLANNER='stub:model-for-planning'
AGENT_TIER_IMPLEMENTER='stub:model-for-building'
AGENT_TIER_MECHANICAL='stub:model-for-chores'
AGENT_TIER_MECHANICAL_JUDGE='stub:model-for-judging'
AGENT_TIER_REVIEWER='stub:model-for-reviewing'
AGENT_KIT_PROVIDER_CLAUDE_CODE='home'
AGENT_KIT_PROVIDER_STUB='home'
AGENT_HARNESS_STUB_REPLAY_CONFINED='yes'
CFG

CRED=ghp_replayFixtureForgeCredential0123456789
TIMEOUT=''
command -v timeout >/dev/null 2>&1 && TIMEOUT='timeout 120'

# The price table the report reads: the trace policy's, for the stub models.
{
	printf "TRACE_PRICE_MODEL_FOR_REVIEWING='3,15,0,0'\n"
	printf "TRACE_PRICE_MODEL_FOR_VERIFYING='1,5,2,0.5'\n"
} >>"$TREE/scripts/trace.kit.config.sh"

# --- the fixture repository ------------------------------------------------------
at() {
	_at=$((NOW_S - $1 * 86400))
	GIT_AUTHOR_DATE="@$_at +0000"
	GIT_COMMITTER_DATE="@$_at +0000"
	export GIT_AUTHOR_DATE GIT_COMMITTER_DATE
}
# land <repo> <branch> <number> <title> — merge the branch as a GitHub-style PR.
land() {
	git -C "$1" checkout -q main
	git -C "$1" merge -q --no-ff "$2" -m "Merge pull request #$3 from fixture/$2" -m "$4" -m "Body of PR $3."
}
t_repo
R=$REPO
at 900
printf 'seed\n' >"$R/README.md"
git -C "$R" add -A && git -C "$R" commit -q -m 'chore: seed'
_d=400
_n=41
while [ "$_n" -le 58 ]; do
	at "$_d"
	git -C "$R" checkout -q -b "b$_n" main
	mkdir -p "$R/src"
	printf 'line-one-%s\nline-two-%s\nline-three-%s\n' "$_n" "$_n" "$_n" >"$R/src/f$_n.sh"
	git -C "$R" add -A && git -C "$R" commit -q -m "feat(f$_n): add f$_n"
	land "$R" "b$_n" "$_n" "feat(f$_n): add f$_n"
	at $((_d - 2))
	git -C "$R" checkout -q -b "fix$_n" main
	printf 'line-one-%s\nline-two-%s-guarded\nline-three-%s\n' "$_n" "$_n" "$_n" >"$R/src/f$_n.sh"
	git -C "$R" add -A && git -C "$R" commit -q -m "fix(f$_n): line two of f$_n lost its guard"
	land "$R" "fix$_n" "$((_n + 100))" "fix(f$_n): line two of f$_n lost its guard"
	_d=$((_d - 10))
	_n=$((_n + 1))
done
unset GIT_AUTHOR_DATE GIT_COMMITTER_DATE

# --- the command under test ------------------------------------------------------
# replay_in <args…> — the replay from the fixture's root, with the stub forge
# and tripwires first on PATH, the stub policy, and a forge credential in the
# environment.
replay_in() {
	$TIMEOUT env -C "$R" -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u TRACE_RUN -u TRACE_PARENT \
		PATH="$BIN:$PATH" AGENTS_CONFIG="$POLICY" TRACE_CONFIG="$TREE/scripts/trace.kit.config.sh" \
		AGENT_SESSION_MODEL=stub:model-for-building \
		GH_TOKEN="$CRED" GITHUB_TOKEN="$CRED" GH_ENTERPRISE_TOKEN="$CRED" GITHUB_ENTERPRISE_TOKEN="$CRED" \
		sh "$REPLAY" "$@"
}
replay() { t_exec replay_in "$@"; }
report() { replay report; }

t_exec replay_in cases
[ "$T_STATUS" = 0 ] || {
	fail "the fixture's cases could not be built (exit $T_STATUS): $T_ERR"
	t_done "replay-verdict-edges"
	exit 1
}
set_of() { awk -v s="$1" '$1 == s { print $2 }' "$R/.replay/split" | sort -n | tr '\n' ' '; }
reviewed_of() { sed -n 's/^reviewed: //p' "$R/.replay/cases/pr-$1"; }
DEFECTS="53 54 55 56 57 58"
CONTROLS="153 154 155 156 157 158"
[ "$(set_of test)" = "$DEFECTS $CONTROLS " ] &&
	grep -qx 'kind: defect' "$R/.replay/cases/pr-53" && grep -qx 'kind: control' "$R/.replay/cases/pr-158" &&
	pass "the fixture's test set is the defects #53 to #58 and the controls #153 to #158" ||
	fail "the fixture's test set is '$(set_of test)' — the claims below assume $DEFECTS $CONTROLS"
CASES_ALL="$DEFECTS $CONTROLS"

# --- stored runs -----------------------------------------------------------------
# new_run <set> <trials> <cases> — a run directory, its `run` file written;
# prints it. Run ids are minted by the trace, a second apart, so a later run
# sorts later.
new_run() {
	sleep 1
	_rid=$(sh "$TREE/scripts/trace.sh" id) || exit 2
	_rd="$R/.replay/runs/$_rid"
	mkdir -p "$_rd"
	printf 'set: %s\ntrials: %s\ncases: %s\nreviewer: stub:model-for-reviewing\nverifier: stub:model-for-verifying\n' "$1" "$2" "$3" >"$_rd/run"
	printf '%s\n' "$_rd"
}
# report_md <reviewed> <axis-1 lines file> <trailer lines file> — a report in
# the worker contract's shape, as tests/replay-report.test.sh writes one.
report_md() {
	printf 'REVIEWED: %s\nVERDICT: not blocking — stored fixture report\n\n## Axis 1 — Standards\n' "$1"
	for _sev in CRITICAL HIGH MEDIUM LOW; do
		printf '\n#### %s\n' "$_sev"
		_lines=$(sed -n "s/^$_sev //p" "$2")
		if [ -n "$_lines" ]; then
			printf '%s\n' "$_lines" | while IFS= read -r _l; do printf '%s\n↳ fix: restore the guard.\n' "$_l"; done
		else
			printf -- '— none found.\n'
		fi
	done
	printf '\n## Axis 2 — Behavior (for a human)\n\n✅ SPECIFIED    the file the PR named.\n'
	[ -s "$3" ] && { printf '\n'; cat "$3"; }
	return 0
}
# finding <id> <NNN> <path:line> — one finding line, its nonce judge-pair-<NNN>.
finding() { printf '**%s** `%s` — judge-pair-%s the-finding-says-%s the guard on this line is gone' "$1" "$3" "$2" "$2"; }
# usage_of <role> <scale> — the role's stored usage at the run's cost.
usage_of() {
	case $2 in half) _m=1 _q=2 ;; one) _m=1 _q=1 ;; double) _m=2 _q=1 ;; esac
	case $1 in
	reviewer) printf 'model-for-reviewing %s %s 0 0\n' $((100000 * _m / _q)) $((20000 * _m / _q)) ;;
	verifier) printf 'model-for-verifying %s %s %s %s\n' $((50000 * _m / _q)) $((10000 * _m / _q)) $((100000 * _m / _q)) $((200000 * _m / _q)) ;;
	esac
}
# trial <rundir> <pr> <k> <kit lines> <verdict lines> <scale> — a stored
# trial, both reports valid, the verifier raising nothing of its own.
trial() {
	_td="$1/pr-$2/trial-$3"
	mkdir -p "$_td"
	printf '%s' "$4" >"$SCRATCH/kit.lines"
	printf '%s' "$5" >"$SCRATCH/verdict.lines"
	: >"$SCRATCH/empty"
	report_md "$(reviewed_of "$2")" "$SCRATCH/kit.lines" "$SCRATCH/empty" >"$_td/reviewer.report"
	report_md "$(reviewed_of "$2")" "$SCRATCH/empty" "$SCRATCH/verdict.lines" >"$_td/verifier.report"
	echo valid >"$_td/reviewer.check"
	echo valid >"$_td/verifier.check"
	usage_of reviewer "$6" >"$_td/reviewer.usage"
	usage_of verifier "$6" >"$_td/verifier.usage"
}

# store_run <tag 11-89, one per run> <matched of 30> <scale> [<cases>] — a test-set run of
# five trials a case: each defect trial one HIGH kit finding on its key's line,
# nonce judge-pair-<tag><NN> (NN the defect trial, 01 to 30), confirmed by the
# verifier, and the judge's table answering `match` for the first <matched>
# of them; each control trial no finding. Prints the run directory.
store_run() {
	_sr=$(new_run test 5 "${4:-$CASES_ALL}")
	_i=0
	for _pr in ${4:-$CASES_ALL}; do
		_k=1
		while [ "$_k" -le 5 ]; do
			if grep -qx 'kind: defect' "$R/.replay/cases/pr-$_pr"; then
				_i=$((_i + 1))
				_nn=$1$(printf %02d "$_i")
				trial "$_sr" "$_pr" "$_k" "HIGH $(finding H-1 "$_nn" "src/f$_pr.sh:2")
" "finding: H-1 — confirmed — src/f$_pr.sh:2 — line-two-$_pr
" "$3"
				if [ "$_i" -le "$2" ]; then _a=match; else _a=no-match; fi
				printf 'judge-pair-%s %s\n' "$_nn" "$_a" >>"$JUDGE_TABLE"
			else
				trial "$_sr" "$_pr" "$_k" '' '' "$3"
			fi
			_k=$((_k + 1))
		done
	done
	printf '%s\n' "$_sr"
}

# --- the judge: a tuning run, labelled, checked -----------------------------------
: >"$JUDGE_TABLE"
TUNE=$(new_run tuning 1 '41')
_tl=''
for _i in 01 02 03 04 05 06 07 08 09 10; do
	_tl="${_tl}LOW $(finding "L-${_i#0}" "9$_i" src/f41.sh:2)
"
	echo "judge-pair-9$_i match" >>"$JUDGE_TABLE"
done
trial "$TUNE" 41 1 "$_tl" '' one
printf 'match\n%.0s' 1 2 3 4 5 6 7 8 9 10 | replay_in judge --label >"$SCRATCH/label.out" 2>&1
replay judge --check
expect_out_has "judge: valid 10/10" "the stub judge checks valid 10/10 on the operator's ten labels"

# line_is <field> <value> <label> — stdout holds a line `<field>: <value>`,
# the value its first word.
line_is() {
	printf '%s\n' "$T_OUT" | awk -v f="$1: " -v v="$2" '
		index($0, f) == 1 { split(substr($0, length(f) + 1), w, " "); if (w[1] == v) ok = 1 }
		END { exit !ok }'
	_t_expect $? "$3" "no line '$1: $2'"
}
# num_is <field> <number> <label> — stdout holds a line `<field>: <value>`,
# the value its first word, a number equal to <number>.
num_is() {
	printf '%s\n' "$T_OUT" | awk -v f="$1: " -v v="$2" '
		index($0, f) == 1 { split(substr($0, length(f) + 1), w, " ")
			if (w[1] ~ /^[0-9]+(\.[0-9]+)?$/ && w[1] + 0 == v + 0) ok = 1 }
		END { exit !ok }'
	_t_expect $? "$3" "no line '$1: <a number equal to $2>'"
}
# word2_is <field> <word> <label> — the field's line carries <word> as its
# second word.
word2_is() {
	printf '%s\n' "$T_OUT" | awk -v f="$1: " -v v="$2" '
		index($0, f) == 1 { split(substr($0, length(f) + 1), w, " "); if (w[2] == v) ok = 1 }
		END { exit !ok }'
	_t_expect $? "$3" "the '$1:' line has no '$2' after its value"
}
# no_line <prefix> <label> — no line of stdout opens with the prefix.
no_line() {
	! printf '%s\n' "$T_OUT" | awk -v p="$1" 'index($0, p) == 1 { f = 1 } END { exit !f }'
	_t_expect $? "$2" "a line opens with '$1'"
}
# no_verdict <label> — no `verdict:` line naming better, worse or flag.
no_verdict() {
	! printf '%s\n' "$T_OUT" | grep -qE '^verdict: (better|worse|flag)( |$)'
	_t_expect $? "$1" "a verdict line was printed"
}
# not_comparable <label> — one line says `not comparable` and goes on to say why.
not_comparable() {
	printf '%s\n' "$T_OUT" | grep -qE 'not comparable.*[[:alpha:]]{3}'
	_t_expect $? "$1" "no line says 'not comparable' and why"
}

# ---------------------------------------------------------------------------
banner "replay/R24: a previous run never read through a valid judge is not comparable"
# ---------------------------------------------------------------------------
P=$(store_run 31 11 one)
N=$(store_run 32 14 one)
report
expect_status 0 "report exits 0"
printf '%s\n' "$T_OUT" | grep -qE '^verdict: not comparable — .*never read'
_t_expect $? "the unread previous run: verdict: not comparable, never read" "no 'never read' line"
no_verdict "and no verdict"
rm -rf "$P" "$N"

# ---------------------------------------------------------------------------
banner "replay/R22: a partial cost is said on the verdict line"
# ---------------------------------------------------------------------------
A=$(store_run 33 11 one)
report
B=$(store_run 34 14 one)
echo 'missing no-usage' >"$B/pr-158/trial-5/verifier.usage"
report
word2_is cost-per-review partial "the newest run's cost is partial"
printf '%s\n' "$T_OUT" | grep -qE '^verdict: better .*\(a partial cost\)'
_t_expect $? "and its verdict line says a partial cost" "the verdict line names no partial cost"
rm -rf "$A" "$B"
# The previous run's partial cost, kept in its reading, is said too.
P=$(store_run 36 11 one)
echo 'missing no-usage' >"$P/pr-158/trial-5/reviewer.usage"
report
Q=$(store_run 37 14 one)
report
! printf '%s\n' "$T_OUT" | grep -E '^cost-per-review: ' | grep -qw partial
_t_expect $? "the newest run's cost is whole" "the newest cost line says partial"
# 14/30 at cost one against 11/30 at a partial 0.99: recall rose and the
# cost rose with it, so the verdict is flag, partial on its line.
printf '%s\n' "$T_OUT" | grep -qE '^verdict: flag .*\(a partial cost\)'
_t_expect $? "and the verdict line says the previous run's partial cost" "the verdict line names no partial cost"
rm -rf "$P" "$Q"

# ---------------------------------------------------------------------------
banner "replay/R21: a model with no price is counted, not priced, and the cost reads partial"
# ---------------------------------------------------------------------------
sed '/^TRACE_PRICE_MODEL_FOR_VERIFYING=/d' "$TREE/scripts/trace.kit.config.sh" >"$SCRATCH/trace.cfg" &&
	cat "$SCRATCH/trace.cfg" >"$TREE/scripts/trace.kit.config.sh"
U=$(store_run 35 11 one)
report
num_is tokens-per-review 480000 "every count still counted: tokens-per-review 480000"
num_is cost-per-review 0.6 "only the reviewer priced: cost-per-review 0.6"
word2_is cost-per-review partial "and the cost reads partial"
expect_err_has "no price for model-for-verifying" "stderr names the unpriced model"
no_line usage-missing "no usage is missing: no usage-missing: line"
rm -rf "$U"

# A price not of the table's shape is said to be malformed, never priced.
printf "TRACE_PRICE_MODEL_FOR_VERIFYING='1,5'\n" >>"$TREE/scripts/trace.kit.config.sh"
V=$(store_run 38 11 one)
report
expect_status 0 "report exits 0 on a malformed price"
expect_err_has "TRACE_PRICE_MODEL_FOR_VERIFYING is not four prices" "stderr names the malformed price"
word2_is cost-per-review partial "and the cost reads partial"

t_done "replay-verdict-edges"
