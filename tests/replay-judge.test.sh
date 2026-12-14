#!/bin/sh
# tests/replay-judge.test.sh — the review replay's judge (PRD-16, T-103):
# `sh scripts/replay.kit.sh judge --label`, `judge --check` and
# `judge --status`, run in a repository whose cases `cases` built and whose
# tuning runs are stored under `.replay/runs/`.
#
# The acceptance tests T-103's build must turn green unedited, one banner per
# claim, each naming the requirement it covers (replay/R14 to R17). Each
# drives the replay only through its seam: the command, run with the fixture
# repository as its working directory, its stdin, stdout and exit status, and
# what reached the stub judge.
#
# The command line these tests settle, beyond the ticket's words:
#
#   judge --label    shows each finding-and-key pair of the stored tuning runs
#                    on stdout, one at a time, and reads the operator's answer
#                    for it, `match` or `no-match`, as one line on stdin.
#   judge --check    asks the judge every labelled pair and prints one line,
#                    `judge: valid <agreed>/<labelled>` at 90% or more, else
#                    `judge: invalid <agreed>/<labelled>`; exit 0 when valid.
#   judge --status   prints `judge: valid`, `judge: invalid` or
#                    `judge: unchecked` — the question a later step (`report`,
#                    T-104) asks before it prints a recall: invalid after a
#                    check that failed, until one passes; unchecked before any
#                    passing check, and whenever the judge's prompt hash or
#                    model differs from the last passing check's.
#
# A PAIR is one finding of a stored reviewer report on a defect case of the
# tuning set, with that case's answer key. A control case has no key, so its
# findings make no pair; a run on a test-set case is never shown.
#
# NO REAL MODEL CALL. The judge is ONE STUB AGENT HARNESS script, reached
# through the tier policy's indirection as tests/replay-run.test.sh reaches
# its reviewer: the stub kit tree's `scripts/agents.kit.config.sh` (and
# $AGENTS_CONFIG) maps `mechanical judge` — AGENT_TIER_MECHANICAL_JUDGE — to
# the harness `stub`, whose AGENT_HARNESS_STUB_CMD template runs the stub.
# `claude` and `codex` on PATH are tripwires that record and fail, and `gh`
# is a stub forge that records any call.
#
# The stub records each spawn under $SPAWNS/<nnn>-judge/: its prompt (the
# judge's QUESTION), the files the prompt names by absolute path — a named
# directory read as every file under it — (the STATE), its environment and
# its model. It finds the one pair the state holds by the finding's nonce,
# `judge-pair-<NN>`, and answers from a fixed table, $JUDGE_TABLE, in the
# judge's typed shape: one line per option with its probability,
#
#   match <p>
#   no-match <p>
#
# the higher one its answer. State naming no pair, or more than one, is an
# error, exit 1: the judge is asked one pair per spawn.
#
# The operator is a responder on two named pipes: it reads `--label`'s stdout
# line by line and, the first time a line shows a pair's nonce, writes that
# pair's label from a truth table to `--label`'s stdin.
#
# Changing the judge's prompt: the suite finds a line of the staged question,
# 25 characters or more, that stands verbatim as a whole line in exactly one
# file under the stub kit tree's scripts/ or .agents/, and rewords that line
# there; restoring the file restores the prompt.
#
# The fixture: three defect PRs, #21 #22 #23, each adding `src/f<N>.sh`, each
# repaired two days later by a `fix` PR (#31 #32 #33) rewriting its line 2,
# 300 to 260 days back. `cases` makes #21 #22 and the controls #31 #32 the
# tuning set, #23 and #33 the test set. One stored tuning run holds twenty
# findings on #21 and #22, `judge-pair-01` to `judge-pair-20`, every one in
# its case's key file, plus `judge-pair-98` on the control #31; one stored
# test-set run holds `judge-pair-99` on #23. The operator labels an odd pair
# `match` and an even one `no-match`.
#
# Usage: sh tests/replay-judge.test.sh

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
env >"$d/env"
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
cp "$POLICY" "$SCRATCH/policy.orig"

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
t_exec sh -c 'cd "$1" && sh "$2" cases' _ "$R" "$REPLAY"
[ "$T_STATUS" = 0 ] || {
	fail "the fixture's cases could not be built (exit $T_STATUS): $T_ERR"
	t_done "replay-judge"
	exit 1
}

set_of() { awk -v s="$2" '$1 == s { print $2 }' "$1/.replay/split" | sort -n | tr '\n' ' '; }
reviewed_of() { sed -n 's/^reviewed: //p' "$(grep -lx "pr: $2" "$1"/.replay/cases/* | head -n 1)"; }
kind_of() { sed -n 's/^kind: //p' "$(grep -lx "pr: $2" "$1"/.replay/cases/* | head -n 1)"; }
[ "$(set_of "$R" tuning)" = "21 22 31 32 " ] && [ "$(set_of "$R" test)" = "23 33 " ] &&
	[ "$(kind_of "$R" 21)" = defect ] && [ "$(kind_of "$R" 22)" = defect ] && [ "$(kind_of "$R" 31)" = control ] &&
	pass "the fixture's tuning set is the defects #21 #22 and the controls #31 #32, its test set #23 and #33" ||
	fail "the fixture's split is tuning '$(set_of "$R" tuning)', test '$(set_of "$R" test)' — the claims below assume tuning 21 22 31 32 and test 23 33"

# --- stored runs -----------------------------------------------------------------
# finding <NN> <path:line> — one LOW finding line of a reviewer report.
finding() { printf '**L-%s** `%s` — judge-pair-%s the-finding-says-%s the guard on this line is gone\n' "${1#0}" "$2" "$1" "$1"; }
# trial <rundir> <pr> <k> <finding lines…> — a stored trial: a valid reviewer
# report holding those findings, and a valid verifier report holding none.
trial() {
	_td="$1/pr-$2/trial-$3"
	_tr=$(reviewed_of "$(dirname "$(dirname "$(dirname "$1")")")" "$2")
	shift 3
	mkdir -p "$_td"
	{
		printf 'REVIEWED: %s\nVERDICT: not blocking — stored fixture report\n\n## Axis 1 — Standards\n\n' "$_tr"
		printf '#### CRITICAL\n— none found.\n\n#### HIGH\n— none found.\n\n#### MEDIUM\n— none found.\n\n#### LOW\n'
		for _f in "$@"; do printf '%s\n↳ fix: restore the guard.\n' "$_f"; done
		printf '\n## Axis 2 — Behavior (for a human)\n\n✅ SPECIFIED    the file the PR named.\n'
	} >"$_td/reviewer.report"
	{
		printf 'REVIEWED: %s\nVERDICT: no findings — stored fixture verifier\n\n## Axis 1 — Standards\n\n' "$_tr"
		printf '#### CRITICAL\n— none found.\n\n#### HIGH\n— none found.\n\n#### MEDIUM\n— none found.\n\n#### LOW\n— none found.\n'
		printf '\n## Axis 2 — Behavior (for a human)\n\n✅ SPECIFIED    the file the PR named.\n'
	} >"$_td/verifier.report"
	echo valid >"$_td/reviewer.check"
	echo valid >"$_td/verifier.check"
	echo 'missing no-usage' >"$_td/reviewer.usage"
	echo 'missing no-usage' >"$_td/verifier.usage"
}
# new_run <repo> <set> <trials> <cases> — a run directory, its `run` file written; prints it.
new_run() {
	_rid=$(sh "$TREE/scripts/trace.sh" id) || exit 2
	_rd="$1/.replay/runs/$_rid"
	mkdir -p "$_rd"
	printf 'set: %s\ntrials: %s\ncases: %s\nreviewer: stub:model-for-reviewing\nverifier: stub:model-for-verifying\n' "$2" "$3" "$4" >"$_rd/run"
	printf '%s\n' "$_rd"
}

# Fixture B, the outside-the-key fixture: the same repository and cases,
# copied before any run is stored, with its own run below.
R2="$SCRATCH/fixture-b"
cp -R "$R" "$R2"

RUN=$(new_run "$R" tuning 3 '21 22 31 32')
trial "$RUN" 21 1 "$(finding 01 src/f21.sh:2)" "$(finding 02 src/f21.sh:2)" "$(finding 03 src/f21.sh:3)" "$(finding 04 src/f21.sh:1)"
trial "$RUN" 21 2 "$(finding 05 src/f21.sh:2)" "$(finding 06 src/f21.sh:3)" "$(finding 07 src/f21.sh:2)"
trial "$RUN" 21 3 "$(finding 08 src/f21.sh:1)" "$(finding 09 src/f21.sh:2)" "$(finding 10 src/f21.sh:2)"
trial "$RUN" 22 1 "$(finding 11 src/f22.sh:2)" "$(finding 12 src/f22.sh:2)" "$(finding 13 src/f22.sh:3)" "$(finding 14 src/f22.sh:1)"
trial "$RUN" 22 2 "$(finding 15 src/f22.sh:2)" "$(finding 16 src/f22.sh:3)" "$(finding 17 src/f22.sh:2)"
trial "$RUN" 22 3 "$(finding 18 src/f22.sh:1)" "$(finding 19 src/f22.sh:2)" "$(finding 20 src/f22.sh:2)"
trial "$RUN" 31 1 "$(finding 98 src/f21.sh:2)"
trial "$RUN" 32 1
TRUN=$(new_run "$R" test 1 '23 33')
trial "$TRUN" 23 1 "$(finding 99 src/f23.sh:2)"
trial "$TRUN" 33 1

RUN_B=$(new_run "$R2" tuning 1 '21 22')
set --
for _i in 01 02 03 04 05 06 07 08 09 10; do set -- "$@" "$(finding "$_i" src/f21.sh:2)"; done
trial "$RUN_B" 21 1 "$@"
set --
for _i in 11 12 13 14 15 16 17 18 19; do set -- "$@" "$(finding "$_i" src/f22.sh:2)"; done
trial "$RUN_B" 22 1 "$@" "$(finding 20 docs/elsewhere.md:1)"
set --

# --- the operator's labels and the judge's tables --------------------------------
# truth_a: odd pairs match, even ones do not; 98 and 99 answered no-match
# should they ever be shown. truth_b: the same, but pair 20 (outside its key's
# files) labelled match by the operator.
{
	for _i in $(seq -w 1 20); do
		case $_i in *[13579]) echo "judge-pair-$_i match" ;; *) echo "judge-pair-$_i no-match" ;; esac
	done
	echo "judge-pair-98 no-match"
	echo "judge-pair-99 no-match"
} >"$SCRATCH/truth-a"
sed 's/^judge-pair-20 no-match$/judge-pair-20 match/' "$SCRATCH/truth-a" >"$SCRATCH/truth-b"
# flip <truth> <NN…> — the truth with those pairs' answers reversed.
flip() {
	_ft=$1
	shift
	awk -v f=" $* " '{ n = $1; sub(/^judge-pair-/, "", n); if (index(f, " " n " ")) $2 = ($2 == "match" ? "no-match" : "match"); print }' "$_ft"
}
flip "$SCRATCH/truth-a" 03 04 >"$SCRATCH/table-18"
flip "$SCRATCH/truth-a" 03 04 05 >"$SCRATCH/table-17"
# Fixture B's judge would answer pair 20 `match`, agreeing with the operator,
# were it ever asked; only 03 is flipped.
flip "$SCRATCH/truth-b" 03 >"$SCRATCH/table-b"

# --- the command under test ------------------------------------------------------
# replay_in <repo> <args…> — the replay from that repository's root, with the
# stub forge and tripwires first on PATH, the stub policy, and a forge
# credential in the environment.
replay_in() {
	_ri=$1
	shift
	$TIMEOUT env -C "$_ri" -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u TRACE_RUN -u TRACE_PARENT \
		PATH="$BIN:$PATH" AGENTS_CONFIG="$POLICY" TRACE_CONFIG="$TREE/scripts/trace.kit.config.sh" \
		AGENT_SESSION_MODEL=stub:model-for-building \
		GH_TOKEN="$CRED" GITHUB_TOKEN="$CRED" GH_ENTERPRISE_TOKEN="$CRED" GITHUB_ENTERPRISE_TOKEN="$CRED" \
		sh "$REPLAY" "$@"
}
replay() { t_exec replay_in "$@"; }
# check <repo> <table> — `judge --check` with that judge table.
check() {
	cp "$2" "$JUDGE_TABLE"
	replay "$1" judge --check
}
status() { replay "$1" judge --status; }
# label <repo> <truth> — `judge --label`, the operator answering from <truth>
# the first time a pair's nonce shows; sets T_STATUS, and LABEL_SHOWN to the
# nonces shown, in order.
label() {
	_li="$SCRATCH/label.in" _lo="$SCRATCH/label.out"
	rm -f "$_li" "$_lo" "$SCRATCH/label.status"
	mkfifo "$_li" "$_lo"
	(
		replay_in "$1" judge --label <"$_li" >"$_lo" 2>"$SCRATCH/label.err"
		echo $? >"$SCRATCH/label.status"
	) &
	_lp=$!
	exec 3>"$_li"
	: >"$SCRATCH/label.shown"
	: >"$SCRATCH/label.transcript"
	while IFS= read -r _ll || [ -n "$_ll" ]; do
		printf '%s\n' "$_ll" >>"$SCRATCH/label.transcript"
		for _nn in $(printf '%s\n' "$_ll" | grep -oE 'judge-pair-[0-9]+'); do
			grep -qx "$_nn" "$SCRATCH/label.shown" && continue
			printf '%s\n' "$_nn" >>"$SCRATCH/label.shown"
			_a=$(awk -v k="$_nn" '$1 == k { print $2; exit }' "$2")
			printf '%s\n' "${_a:-no-match}" >&3
		done
	done <"$_lo"
	exec 3>&-
	wait "$_lp"
	T_STATUS=$(cat "$SCRATCH/label.status" 2>/dev/null || echo none)
	T_OUT=$(cat "$SCRATCH/label.transcript")
	T_ERR=$(cat "$SCRATCH/label.err" 2>/dev/null)
	LABEL_SHOWN=$(sort "$SCRATCH/label.shown" | tr '\n' ' ')
}

spawn_mark() { ls "$SPAWNS" | wc -l | tr -d ' '; }
spawns_after() { ls "$SPAWNS" | sort | awk -v m="$1" 'NR > m { print }'; }
count_after() { spawns_after "$1" | grep -c .; }
# pairs_after <mark> — the pairs the judge spawns since were handed, sorted.
pairs_after() { for _s in $(spawns_after "$1"); do cat "$SPAWNS/$_s/pairs"; done | sort | tr '\n' ' '; }
ALL20=$(for _i in $(seq -w 1 20); do echo "judge-pair-$_i"; done | tr '\n' ' ')

# ---------------------------------------------------------------------------
banner "replay/R14: judge --label shows each finding-and-key pair of the tuning runs, one at a time, and records the operator's answer"
# ---------------------------------------------------------------------------
_m=$(spawn_mark)
label "$R" "$SCRATCH/truth-a"
[ "$T_STATUS" = 0 ] && pass "judge --label exits 0" || fail "judge --label exited $T_STATUS: $T_ERR"
[ "$LABEL_SHOWN" = "$ALL20" ] &&
	pass "it showed the twenty pairs of the tuning defect cases, and nothing from a control or the test set" ||
	fail "it showed pairs '$LABEL_SHOWN', expected '$ALL20'"
expect_out_has "line two of f21 lost its guard" "a pair on #21 shows that case's answer key, its fix's subject"
expect_out_has "line two of f22 lost its guard" "a pair on #22 shows that case's answer key, its fix's subject"
expect_out_has "the-finding-says-07" "a pair shows its finding's text"
[ "$(count_after "$_m")" = 0 ] && pass "labelling spawns no judge" || fail "judge --label made $(count_after "$_m") spawn(s)"

# ---------------------------------------------------------------------------
banner "replay/R14: judge --check asks the judge every labelled pair and records the agreement with its prompt hash and model"
# ---------------------------------------------------------------------------
_m=$(spawn_mark)
CHECK_MARK=$_m
check "$R" "$SCRATCH/table-18"
expect_status 0 "judge --check exits 0"
[ "$(count_after "$_m")" = 20 ] && pass "it made twenty judge spawns, one per labelled pair" ||
	fail "judge --check made $(count_after "$_m") spawn(s), expected 20"
[ "$(pairs_after "$_m")" = "$ALL20" ] && pass "and each pair was asked once, every one of the twenty" ||
	fail "the judge was asked pairs '$(pairs_after "$_m")', expected '$ALL20'"
_bad=''
for _s in $(spawns_after "$_m"); do
	[ "$(cat "$SPAWNS/$_s/model")" = model-for-judging ] || _bad="$_bad $_s:$(cat "$SPAWNS/$_s/model")"
done
[ "$(count_after "$_m")" -gt 0 ] && [ -z "$_bad" ] && pass "every judge ran on the model the tier policy maps for mechanical judge" ||
	fail "judge spawns on another model:$_bad"
_rec=$(cd "$R" && find .replay -type f ! -path '.replay/cases/*' ! -path '.replay/runs/*' ! -name split 2>/dev/null |
	while IFS= read -r _f; do
		grep -qF model-for-judging "$R/$_f" && grep -qE '[0-9a-f]{40}' "$R/$_f" && grep -qE '(^|[^0-9])18([^0-9]|$)' "$R/$_f" &&
			printf '%s\n' "$_f"
	done)
[ -n "$_rec" ] && pass "a record under .replay/ holds the agreement, the judge's model and its prompt hash: $(printf '%s' "$_rec" | tr '\n' ' ')" ||
	fail "no file under .replay/ (outside cases/, runs/ and split) holds the agreement 18, the model model-for-judging and a hash"
[ ! -s "$FORGE_LOG" ] && [ ! -s "$REAL_LOG" ] && pass "and no forge or real agent harness was called" ||
	fail "a forge or real agent harness was called: $(cat "$FORGE_LOG" "$REAL_LOG" 2>/dev/null | tr '\n' ';')"

# ---------------------------------------------------------------------------
banner "replay/R15: judge --check prints valid at 90% agreement or more, invalid below it, and invalid holds until a check passes"
# ---------------------------------------------------------------------------
check "$R" "$SCRATCH/table-18"
expect_out_has "judge: valid 18/20" "a judge right on 18 of 20 labels prints judge: valid 18/20"
expect_out_lacks "judge: invalid" "and not invalid"
status "$R"
expect_out_has "judge: valid" "judge --status then reads valid"
check "$R" "$SCRATCH/table-17"
expect_out_has "judge: invalid 17/20" "a judge right on 17 of 20 labels prints judge: invalid 17/20"
expect_out_lacks "judge: valid" "and not valid"
status "$R"
expect_out_has "judge: invalid" "judge --status then reads invalid, though an earlier check passed"
expect_out_lacks "judge: valid" "and not valid"
check "$R" "$SCRATCH/table-18"
expect_out_has "judge: valid 18/20" "a passing check again prints judge: valid 18/20"
status "$R"
expect_out_has "judge: valid" "and judge --status reads valid again"

# ---------------------------------------------------------------------------
banner "replay/R16: the judge reads unchecked when its prompt hash or model differs from the last passing check"
# ---------------------------------------------------------------------------
status "$R2"
expect_out_has "judge: unchecked" "a judge never checked reads unchecked"
# The question's source: a line of the first judge's prompt that stands
# verbatim, whole, in exactly one file of the stub kit tree.
_q_spawn=$(spawns_after "$CHECK_MARK" | head -n 1)
_q_line='' _q_file=''
if [ -n "$_q_spawn" ]; then
	while IFS= read -r _l; do
		[ "${#_l}" -ge 25 ] || continue
		case $_l in *"$SCRATCH"* | *judge-pair-*) continue ;; esac
		_hits=$(grep -rlxF -- "$_l" "$TREE/scripts" "$TREE/.agents" 2>/dev/null)
		[ "$(printf '%s\n' "$_hits" | grep -c .)" = 1 ] || continue
		_q_line=$_l _q_file=$_hits
		break
	done <"$SPAWNS/$_q_spawn/prompt"
fi
if [ -n "$_q_file" ]; then
	pass "the judge's question comes from a kit file: $(printf '%s' "$_q_file" | sed "s#^$TREE/##")"
	cp "$_q_file" "$SCRATCH/question.orig"
	awk -v l="$_q_line" '$0 == l { print $0 " Judge with care."; next } { print }' "$SCRATCH/question.orig" >"$_q_file"
	status "$R"
	expect_out_has "judge: unchecked" "with that line of the question reworded, the judge reads unchecked"
	expect_out_lacks "judge: valid" "and not valid"
	cp "$SCRATCH/question.orig" "$_q_file"
	status "$R"
	expect_out_has "judge: valid" "with the question restored, the last passing check holds again: valid"
else
	fail "no line of the judge's question stands verbatim in one file under the kit's scripts/ or .agents/ — the prompt hash cannot be changed"
fi
printf "AGENT_TIER_MECHANICAL_JUDGE='stub:model-for-judging-anew'\n" >>"$POLICY"
status "$R"
expect_out_has "judge: unchecked" "with the judge mapped to another model, the judge reads unchecked"
expect_out_lacks "judge: valid" "and not valid"
cp "$SCRATCH/policy.orig" "$POLICY"
status "$R"
expect_out_has "judge: valid" "with the model restored, the judge reads valid again"

# ---------------------------------------------------------------------------
banner "replay/R17: the judge's staged question holds no text of the finding or the key, which reach it as state"
# ---------------------------------------------------------------------------
_n=0 _bad=''
for _s in $(spawns_after "$CHECK_MARK" | head -n 20); do
	_n=$((_n + 1))
	_p="$SPAWNS/$_s/prompt"
	_nn=$(cat "$SPAWNS/$_s/pairs")
	_cs=21
	[ "${_nn#judge-pair-}" -gt 10 ] 2>/dev/null && _cs=22
	for _t in judge-pair- the-finding-says- "the guard on this line is gone" "lost its guard" "src/f2" "line-two-"; do
		grep -qF -- "$_t" "$_p" && _bad="$_bad $_s:question-holds:'$_t'"
	done
	grep -qF -- "$_nn the-finding-says" "$SPAWNS/$_s/files" || _bad="$_bad $_s:no-finding-state"
	grep -qF -- "line two of f$_cs lost its guard" "$SPAWNS/$_s/files" || _bad="$_bad $_s:no-key-state"
	grep -qF -- "src/f$_cs.sh" "$SPAWNS/$_s/files" || _bad="$_bad $_s:no-key-file-state"
done
[ "$_n" = 20 ] && [ -z "$_bad" ] &&
	pass "each of the 20 judge questions holds neither finding nor key, and the files it names hold both" ||
	fail "judge spawns breaking R17 ($_n spawn(s)):${_bad:- none ran}"

# ---------------------------------------------------------------------------
banner "replay/R14: a labelled finding outside its key's files is judged no-match, with no spawn"
# ---------------------------------------------------------------------------
label "$R2" "$SCRATCH/truth-b"
[ "$T_STATUS" = 0 ] && pass "judge --label exits 0 on fixture B" || fail "judge --label exited $T_STATUS on fixture B: $T_ERR"
[ "$LABEL_SHOWN" = "$ALL20" ] && pass "it showed all twenty pairs, the one outside its key's files too" ||
	fail "it showed pairs '$LABEL_SHOWN', expected '$ALL20'"
_m=$(spawn_mark)
check "$R2" "$SCRATCH/table-b"
[ "$(count_after "$_m")" = 19 ] && pass "judge --check made 19 spawns for 20 labelled pairs" ||
	fail "judge --check made $(count_after "$_m") spawn(s), expected 19"
case " $(pairs_after "$_m")" in
" ") fail "no judge was spawned, so the claim that judge-pair-20 made none holds of nothing" ;;
*" judge-pair-20 "*) fail "the judge was spawned on judge-pair-20, whose finding is outside its key's files" ;;
*) pass "and none on judge-pair-20, whose finding is outside its key's files" ;;
esac
expect_out_has "judge: valid 18/20" "the outside pair counts as no-match against the operator's match: judge: valid 18/20"

t_done "replay-judge"
