#!/bin/sh
# tests/replay-report.test.sh — the review replay's report (PRD-16, T-104):
# `sh scripts/replay.kit.sh report`, run in a repository whose cases `cases`
# built, whose judge `judge --check` checked, and whose test-set run is
# written here by hand under `.replay/runs/`.
#
# The acceptance tests T-104's build must turn green unedited, one banner per
# claim, each naming the requirement it covers (replay/R18 to R20). Each
# drives the replay only through its seam: the command, run with the fixture
# repository as its working directory, its stdout and exit status, and what
# reached the stub judge.
#
# The output these tests settle, beyond the ticket's words — one
# `<field>: <value>` line each, the value the line's first word, so a line may
# go on to say more (`recall-raw: 0.6 3/5`, say):
#
#   recall-raw: <r>             the share of the defect cases' trials in which
#                               the judge matched a kit finding to the key
#   recall-confirmed: <r>       … a kit finding the verifier also confirmed
#   recall-with-verifier: <r>   … a confirmed kit finding, or one of the
#                               verifier's own findings
#   pass^<k>: <r>               for each k from 1 to the run's trials
#   false-alarm: <r>            the share of the control cases' trials whose
#                               kit review raised a CRITICAL or HIGH finding
#
# <r> a ratio written with at most two decimals and no trailing zero: 0.6,
# 0.25, 0. pass^k is the chance that k of a defect case's trials, drawn
# without replacement, all matched — C(c,k)/C(n,k) for c matched of n run,
# averaged over the defect cases — so pass^1 is the raw recall.
#
# With an unchecked or invalid judge (`judge --status`, T-103) the report
# prints `judge: unchecked` or `judge: invalid` and no recall and no pass^k
# line: both are read through the judge.
#
# NO REAL MODEL CALL. The judge is ONE STUB AGENT HARNESS script, reached
# through the tier policy's AGENT_TIER_MECHANICAL_JUDGE as
# tests/replay-judge.test.sh reaches it. It reads the files the prompt names,
# finds the one finding nonce there, `judge-pair-<NN>`, and answers from a
# fixed table in the judge's typed shape (`match <p>`, `no-match <p>`).
# `claude` and `codex` on PATH are tripwires, and `gh` a stub forge that
# records any call.
#
# The fixture: three defect PRs, #21 #22 #23, each adding `src/f<N>.sh`, each
# repaired two days later by a `fix` PR (#31 #32 #33) rewriting its line 2.
# `cases` makes the test set the defect #23 and the control #33. A tuning run
# on #21 holds ten findings, judge-pair-01 to -10, which the operator labels
# `match`; a judge answering them `match` is valid 10/10, one answering
# `no-match` invalid 0/10. The test-set run, five trials, is stored BEFORE the
# tuning run, so the newest run is not the one the report reads.
#
# The test-set run, the base the scenarios vary:
#
#   #23 trial 1  kit H-1 judge-pair-41, judged no-match
#   #23 trial 2  kit H-1 judge-pair-42, judged match, confirmed
#   #23 trial 3  kit H-1 judge-pair-43, judged no-match
#   #23 trial 4  kit H-1 judge-pair-44, judged match, confirmed
#   #23 trial 5  kit H-1 judge-pair-45, judged match, confirmed
#   #33 trial 1  kit H-1 (HIGH); trial 2 a MEDIUM; trials 3 to 5 a LOW or none
#                (R20 then gives trial 4 one CRITICAL finding, judge-pair-64)
#
# — the defect found in 3 of 5 trials, trial 1 a miss.
#
# Usage: sh tests/replay-report.test.sh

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
_d=300
for _n in 21 22 23; do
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
	land "$R" "fix$_n" "$((_n + 10))" "fix(f$_n): line two of f$_n lost its guard"
	_d=$((_d - 20))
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
	t_done "replay-report"
	exit 1
}
set_of() { awk -v s="$1" '$1 == s { print $2 }' "$R/.replay/split" | sort -n | tr '\n' ' '; }
reviewed_of() { sed -n 's/^reviewed: //p' "$R/.replay/cases/pr-$1"; }
[ "$(set_of test)" = "23 33 " ] && [ "$(set_of tuning)" = "21 22 31 32 " ] &&
	grep -qx 'kind: defect' "$R/.replay/cases/pr-23" && grep -qx 'kind: control' "$R/.replay/cases/pr-33" &&
	pass "the fixture's test set is the defect #23 and the control #33, its tuning set #21 #22 #31 #32" ||
	fail "the fixture's split is test '$(set_of test)', tuning '$(set_of tuning)' — the claims below assume test 23 33"

# --- stored runs -----------------------------------------------------------------
# new_run <set> <trials> <cases> — a run directory, its `run` file written;
# prints it. Run ids are minted by the trace, so a later run sorts later.
new_run() {
	_rid=$(sh "$TREE/scripts/trace.sh" id) || exit 2
	_rd="$R/.replay/runs/$_rid"
	mkdir -p "$_rd"
	printf 'set: %s\ntrials: %s\ncases: %s\nreviewer: stub:model-for-reviewing\nverifier: stub:model-for-verifying\n' "$1" "$2" "$3" >"$_rd/run"
	printf '%s\n' "$_rd"
}
# report_md <reviewed> <axis-1 lines file> <trailer lines file> — a report in
# the worker contract's shape: the findings sorted under their severity
# headings (each line of the lines file `<SEV> <finding line>`), then Axis 2,
# then the trailer (the verifier's finding verdicts).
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
# finding <id> <NN> <path:line> — one finding line, its nonce judge-pair-<NN>.
finding() { printf '**%s** `%s` — judge-pair-%s the-finding-says-%s the guard on this line is gone' "$1" "$3" "$2" "$2"; }
# trial <rundir> <pr> <k> <kit lines> <verifier lines> <verdict lines> — a
# stored trial, both reports valid, usage missing.
trial() {
	_td="$1/pr-$2/trial-$3"
	mkdir -p "$_td"
	printf '%s' "$4" >"$SCRATCH/kit.lines"
	printf '%s' "$5" >"$SCRATCH/ver.lines"
	printf '%s' "$6" >"$SCRATCH/verdict.lines"
	: >"$SCRATCH/empty"
	report_md "$(reviewed_of "$2")" "$SCRATCH/kit.lines" "$SCRATCH/empty" >"$_td/reviewer.report"
	report_md "$(reviewed_of "$2")" "$SCRATCH/ver.lines" "$SCRATCH/verdict.lines" >"$_td/verifier.report"
	echo valid >"$_td/reviewer.check"
	echo valid >"$_td/verifier.check"
	echo 'missing no-usage' >"$_td/reviewer.usage"
	echo 'missing no-usage' >"$_td/verifier.usage"
}
# defect_trial <k> <NN> <confirmed|disputed> [<verifier's own NN>] — a trial
# of #23: one HIGH kit finding on the key's line, the verifier's verdict on
# it, and optionally one HIGH finding of the verifier's own there too.
defect_trial() {
	_own=''
	[ -n "${4:-}" ] && _own="HIGH $(finding H-1 "$4" src/f23.sh:2)
"
	trial "$TRUN" 23 "$1" "HIGH $(finding H-1 "$2" src/f23.sh:2)
" "$_own" "finding: H-1 — $3 — src/f23.sh:2 — line-two-23
"
}
# control_trial <k> [<SEV> <NN>] — a trial of #33, with at most one finding.
control_trial() {
	_cl='' _cv=''
	if [ -n "${2:-}" ]; then
		_ci=$(printf '%s' "$2" | cut -c1)-1
		_cl="$2 $(finding "$_ci" "$3" src/f23.sh:2)
"
		_cv="finding: $_ci — confirmed — src/f23.sh:2 — line-two-23
"
	fi
	trial "$TRUN" 33 "$1" "$_cl" '' "$_cv"
}
# base_run — the test-set run every scenario starts from.
base_run() {
	rm -rf "$TRUN"/pr-*
	defect_trial 1 41 confirmed
	defect_trial 2 42 confirmed
	defect_trial 3 43 confirmed
	defect_trial 4 44 confirmed
	defect_trial 5 45 confirmed
	control_trial 1 HIGH 61
	control_trial 2 MEDIUM 62
	control_trial 3 LOW 63
	control_trial 4
	control_trial 5
}

TRUN=$(new_run test 5 '23 33')
base_run
sleep 1
TUNE=$(new_run tuning 1 '21')
_tl=''
for _i in 01 02 03 04 05 06 07 08 09 10; do
	_tl="${_tl}LOW $(finding "L-${_i#0}" "$_i" src/f21.sh:2)
"
done
trial "$TUNE" 21 1 "$_tl" '' ''
[ "$(basename "$TUNE")" \> "$(basename "$TRUN")" ] &&
	pass "the tuning run is the newest stored run, the test-set run older" ||
	fail "the tuning run $(basename "$TUNE") does not sort after the test-set run $(basename "$TRUN")"

# --- the judge's tables -----------------------------------------------------------
{
	for _i in 01 02 03 04 05 06 07 08 09 10; do echo "judge-pair-$_i match"; done
	echo "judge-pair-41 no-match"
	echo "judge-pair-42 match"
	echo "judge-pair-43 no-match"
	echo "judge-pair-44 match"
	echo "judge-pair-45 match"
	echo "judge-pair-51 match"
	echo "judge-pair-61 no-match"
	echo "judge-pair-62 no-match"
	echo "judge-pair-63 no-match"
	echo "judge-pair-64 no-match"
} >"$SCRATCH/table-valid"
sed 's/^\(judge-pair-[01][0-9]\) match$/\1 no-match/' "$SCRATCH/table-valid" >"$SCRATCH/table-invalid"

spawn_mark() { ls "$SPAWNS" | wc -l | tr -d ' '; }
spawns_after() { ls "$SPAWNS" | sort | awk -v m="$1" 'NR > m { print }'; }

# line_is <field> <value> <label> — stdout holds a line `<field>: <value>`,
# the value its first word.
line_is() {
	printf '%s\n' "$T_OUT" | awk -v f="$1: " -v v="$2" '
		index($0, f) == 1 { split(substr($0, length(f) + 1), w, " "); if (w[1] == v) ok = 1 }
		END { exit !ok }'
	_t_expect $? "$3" "no line '$1: $2'"
}
# no_line <prefix> <label> — no line of stdout opens with the prefix.
no_line() {
	! printf '%s\n' "$T_OUT" | awk -v p="$1" 'index($0, p) == 1 { f = 1 } END { exit !f }'
	_t_expect $? "$2" "a line opens with '$1'"
}

# ---------------------------------------------------------------------------
banner "replay/R18: with an unchecked or invalid judge, report prints judge: unchecked or judge: invalid and no recall"
# ---------------------------------------------------------------------------
cp "$SCRATCH/table-valid" "$JUDGE_TABLE"
report
expect_out_has "judge: unchecked" "before any check, report prints judge: unchecked"
no_line "recall" "and no recall line"
no_line "pass^" "and no pass^k line"
printf 'match\n%.0s' 1 2 3 4 5 6 7 8 9 10 | replay_in judge --label >"$SCRATCH/label.out" 2>&1
[ "$(grep -c '^match' "$R/.replay/judge/labels" 2>/dev/null)" = 10 ] &&
	pass "the operator labelled the ten tuning pairs match" ||
	fail "judge --label recorded: $(cat "$R/.replay/judge/labels" 2>/dev/null) — $(cat "$SCRATCH/label.out")"
cp "$SCRATCH/table-invalid" "$JUDGE_TABLE"
replay judge --check
expect_out_has "judge: invalid 0/10" "a judge answering every label wrong checks invalid 0/10"
report
expect_out_has "judge: invalid" "with that judge, report prints judge: invalid"
no_line "recall" "and no recall line"
no_line "pass^" "and no pass^k line"

# ---------------------------------------------------------------------------
banner "replay/R18: report prints recall on the test set at three stages: raw, confirmed, and with the verifier's own findings"
# ---------------------------------------------------------------------------
cp "$SCRATCH/table-valid" "$JUDGE_TABLE"
replay judge --check
expect_out_has "judge: valid 10/10" "a judge answering every label right checks valid 10/10"
CHECK_SPAWN=$(ls "$SPAWNS" | sort | tail -n 1)
_m=$(spawn_mark)
report
expect_status 0 "report exits 0 with a valid judge"
line_is recall-raw 0.6 "the defect found by the kit review in 3 of 5 trials prints recall-raw: 0.6"
line_is recall-confirmed 0.6 "every match confirmed by the verifier, recall-confirmed: 0.6"
line_is recall-with-verifier 0.6 "no finding of the verifier's own, recall-with-verifier: 0.6"
_bad='' _n=0
for _s in $(spawns_after "$_m"); do
	_n=$((_n + 1))
	[ "$(cat "$SPAWNS/$_s/model")" = model-for-judging ] || _bad="$_bad $_s:model:$(cat "$SPAWNS/$_s/model")"
	# The question, every absolute path taken out, is the one the check validated.
	[ "$(sed 's#/[^[:space:]]*##g' "$SPAWNS/$_s/prompt")" = "$(sed 's#/[^[:space:]]*##g' "$SPAWNS/$CHECK_SPAWN/prompt")" ] ||
		_bad="$_bad $_s:question"
	case $(cat "$SPAWNS/$_s/pairs") in judge-pair-4[1-5]) ;; *) _bad="$_bad $_s:pair:$(cat "$SPAWNS/$_s/pairs")" ;; esac
	grep -qF 'line two of f23 lost its guard' "$SPAWNS/$_s/files" || _bad="$_bad $_s:no-key-state"
done
[ "$_n" -gt 0 ] && [ -z "$_bad" ] &&
	pass "the report asked the checked judge, its validated question, of the test-set defect's findings with #23's key as state ($_n spawn(s))" ||
	fail "report's judge spawns ($_n):${_bad:- none ran}"
[ ! -s "$FORGE_LOG" ] && [ ! -s "$REAL_LOG" ] && pass "and no forge or real agent harness was called" ||
	fail "a forge or real agent harness was called: $(cat "$FORGE_LOG" "$REAL_LOG" 2>/dev/null | tr '\n' ';')"

# ---------------------------------------------------------------------------
banner "replay/R19: report prints pass^k for each k from 1 to the trials run"
# ---------------------------------------------------------------------------
line_is 'pass^1' 0.6 "3 of 5 trials matched: pass^1 0.6"
line_is 'pass^2' 0.3 "pass^2 0.3, C(3,2)/C(5,2)"
line_is 'pass^3' 0.1 "pass^3 0.1, C(3,3)/C(5,3)"
line_is 'pass^4' 0 "pass^4 0"
line_is 'pass^5' 0 "pass^5 0: no 5 trials all matched"
no_line 'pass^6' "and no pass^6, past the 5 trials run"

# ---------------------------------------------------------------------------
banner "replay/R20: report prints the share of control trials raising a CRITICAL or HIGH finding as the false-alarm rate"
# ---------------------------------------------------------------------------
line_is false-alarm 0.2 "one control trial of 5 with a HIGH finding, a MEDIUM and a LOW in two others: false-alarm 0.2"
base_run
control_trial 4 CRITICAL 64
report
line_is false-alarm 0.4 "a second control trial whose only finding is CRITICAL counts as a false alarm too: false-alarm 0.4"

# ---------------------------------------------------------------------------
banner "replay/R18: a verifier dispute lowers the confirmed recall and leaves the raw recall"
# ---------------------------------------------------------------------------
base_run
defect_trial 4 44 disputed
report
line_is recall-raw 0.6 "the raw recall holds at 0.6"
line_is recall-confirmed 0.4 "the verifier disputing trial 4's match lowers recall-confirmed to 0.4"
line_is recall-with-verifier 0.4 "and recall-with-verifier, built on the confirmed matches, reads 0.4"
line_is 'pass^1' 0.6 "pass^1 holds at 0.6"

# ---------------------------------------------------------------------------
banner "replay/R18: a finding of the verifier's own raises the recall with the verifier's findings alone"
# ---------------------------------------------------------------------------
base_run
defect_trial 1 41 confirmed 51
report
line_is recall-raw 0.6 "the raw recall holds at 0.6"
line_is recall-confirmed 0.6 "the confirmed recall holds at 0.6"
line_is recall-with-verifier 0.8 "the verifier's own match in trial 1, where the kit missed, raises recall-with-verifier to 0.8"
line_is 'pass^1' 0.6 "pass^1 holds at 0.6"

t_done "replay-report"
