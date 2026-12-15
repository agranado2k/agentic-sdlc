#!/bin/sh
# tests/replay-cli.test.sh — the review replay's command line and its writes
# (PRD-16, T-100), beside the operator-approved tests/replay.test.sh, which
# this suite never edits and never duplicates:
#
# - a caller error — no subcommand, an unknown one, an unknown flag — exits 2
#   and writes nothing under `.replay/`;
# - a case file and the split are written atomically: the new content goes to
#   a file beside the destination and is renamed over it, so a reader that
#   holds the old file (modelled here by a hard link, which an in-place
#   rewrite would truncate and refill) still sees it whole, and no temporary
#   file is left behind;
# - `judge --check` exits 1 on an invalid judge and 2 with no labels or on a
#   failed judge spawn, recording no check, and `judge --label` prints no
#   control byte of a finding to the operator's terminal.
# - `report` (T-104) with an argument exits 2, and before any `cases` it
#   exits 2 naming the missing split, writing nothing.
#
# Usage: sh tests/replay-cli.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
REPLAY="$KIT/scripts/replay.kit.sh"

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

NOW_S=$(date +%s)

# at <days ago> — date every commit and merge that follows that many days back.
at() {
	_at=$((NOW_S - $1 * 86400))
	GIT_AUTHOR_DATE="@$_at +0000"
	GIT_COMMITTER_DATE="@$_at +0000"
	export GIT_AUTHOR_DATE GIT_COMMITTER_DATE
}
# pr <days ago> <number> <title> <path> <lines…> — one PR whose one commit
# writes that file, landed on main as a GitHub-style merge that day.
pr() {
	_d=$1 _n=$2 _t=$3 _p=$4
	shift 4
	at "$_d"
	git -C "$R" checkout -q -b "b$_n" main
	mkdir -p "$(dirname "$R/$_p")"
	printf '%s\n' "$@" >"$R/$_p"
	git -C "$R" add -A
	git -C "$R" commit -q -m "$_t"
	git -C "$R" checkout -q main
	git -C "$R" merge -q --no-ff "b$_n" -m "Merge pull request #$_n from fixture/b$_n" -m "$_t"
}
# cases [args…] — the command under test, run from the fixture's root.
cases() { t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$R" "$REPLAY" "$@"; }

# The fixture: an old untouched PR (a control), a culprit and its fix
# inside the window (a defect).
t_repo
R=$REPO
pr 400 1 'feat(docs): an old page' docs/u.md u1 u2
pr 10 2 'feat(a): add a' src/a.sh a1 a2 a3
pr 8 3 'fix(a): rewrite a line of a' src/a.sh a1 A2 a3

banner "a caller error exits 2 and writes nothing"
cases
expect_status 2 "no subcommand exits 2"
cases bogus
expect_status 2 "an unknown subcommand exits 2"
expect_err_has "usage:" "and prints the usage"
cases cases --bogus
expect_status 2 "an unknown flag to cases exits 2"
[ ! -e "$R/.replay" ] && pass "and none of them wrote .replay/" || fail "a caller error wrote $(ls -R "$R/.replay" | tr '\n' ' ')"

banner "report: an argument is a caller error, and with no split it exits 2, writing nothing"
cases report --bogus
expect_status 2 "an argument to report exits 2"
expect_err_has "usage:" "and prints the usage"
cases report
expect_status 2 "report before any cases exits 2"
expect_err_has "no split" "and says there is no split to read"
[ ! -e "$R/.replay" ] && pass "and neither wrote .replay/" || fail "report wrote $(ls -R "$R/.replay" | tr '\n' ' ')"

banner "outside a git repository, cases exits 2 and writes nothing"
NOGIT=$(mktemp -d "$SCRATCH/nogit.XXXXXX")
t_exec sh -c 'cd "$1" && GIT_CEILING_DIRECTORIES=$2 && export GIT_CEILING_DIRECTORIES && shift 2 && sh "$@"' _ "$NOGIT" "$SCRATCH" "$REPLAY" cases
expect_status 2 "cases in a directory git does not know exits 2"
expect_err_has "not inside a git repository" "and says why"
[ -z "$(ls -A "$NOGIT")" ] && pass "and writes nothing there" || fail "it wrote: $(ls -A "$NOGIT" | tr '\n' ' ')"

banner "the fix window is the trace policy's, 30 days when it is unusable"
# A copy of the replay in a kit tree of its own, so its trace policy is the
# test's: the fixture's fix #3 lands 2 days after its culprit #2.
mkdir -p "$SCRATCH/kit/scripts"
cp "$REPLAY" "$SCRATCH/kit/scripts/replay.kit.sh"
# window <value> — run the copy's cases with that TRACE_FIX_WINDOW_DAYS, on a
# fresh .replay/; sets KIND2, #2's case kind or `none`.
window() {
	printf 'TRACE_FIX_WINDOW_DAYS=%s\n' "$1" >"$SCRATCH/kit/scripts/trace.kit.config.sh"
	rm -rf "$R/.replay"
	t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$R" "$SCRATCH/kit/scripts/replay.kit.sh" cases
	KIND2=$(grep -lx 'pr: 2' "$R"/.replay/cases/* 2>/dev/null | head -1)
	KIND2=$([ -n "$KIND2" ] && sed -n 's/^kind: //p' "$KIND2")
	KIND2=${KIND2:-none}
}
window 1
expect_status 0 "a 1-day window runs"
[ "$KIND2" = none ] && pass "and a fix 2 days after #2, outside it, makes no case of #2" ||
	fail "with a 1-day window #2 is a $KIND2 case"
window abc
expect_status 0 "an unusable window runs"
expect_err_has "the 30-day fix window holds" "and warns that 30 days holds"
[ "$KIND2" = defect ] && pass "and with 30 days the fix 2 days after #2 makes #2 a defect case" ||
	fail "with the fallback window #2 is a $KIND2 case"
window 0
expect_err_has "the 30-day fix window holds" "a 0-day window is unusable too, and warns"
[ "$KIND2" = defect ] && pass "and falls back to 30 days" || fail "with a 0-day window #2 is a $KIND2 case"
rm -rf "$R/.replay"

banner "a case file and the split are replaced atomically, never rewritten in place"
cases cases
expect_status 0 "cases exits 0 on the fixture"
CASE=$(grep -lx 'pr: 2' "$R"/.replay/cases/* 2>/dev/null | head -1)
if [ -z "$CASE" ] || [ ! -f "$R/.replay/split" ]; then
	fail "the first run wrote no case for #2 or no split"
else
	printf 'stale\n' >"$CASE"
	ln "$CASE" "$SCRATCH/held-case"
	printf 'test 999\n' >"$R/.replay/split"
	ln "$R/.replay/split" "$SCRATCH/held-split"
	cases cases --refreeze
	expect_status 0 "a second run, refreezing, exits 0"
	grep -qx 'kind: defect' "$CASE" && pass "the stale case file is rewritten with #2's case" ||
		fail "the case file for #2 now reads: $(tr '\n' ' ' <"$CASE")"
	[ "$(cat "$SCRATCH/held-case")" = stale ] &&
		pass "a reader holding the old case file still sees it whole — the new one was renamed over it" ||
		fail "the old case file was rewritten in place: a holder now reads '$(tr '\n' ' ' <"$SCRATCH/held-case")'"
	if [ -f "$R/.replay/split" ] && ! grep -q '^test 999$' "$R/.replay/split"; then
		pass "the stale split is rewritten"
	else
		fail "the split is missing or still reads the stale 'test 999'"
	fi
	[ "$(cat "$SCRATCH/held-split")" = 'test 999' ] &&
		pass "a reader holding the old split still sees it whole" ||
		fail "the old split was rewritten in place: a holder now reads '$(tr '\n' ' ' <"$SCRATCH/held-split")'"
	_left=$(find "$R/.replay" -name '*.new')
	[ -z "$_left" ] && pass "no temporary file is left beside a destination" || fail "left behind: $_left"
fi

banner "a history that cannot be read touches no case file"
# A git that refuses `log` and runs every other command as the real one.
mkdir -p "$SCRATCH/bin"
printf '#!/bin/sh\n[ "$1" = log ] && { echo "fatal: the stub refuses log" >&2; exit 128; }\nexec %s "$@"\n' "$(command -v git)" >"$SCRATCH/bin/git"
chmod +x "$SCRATCH/bin/git"
_before=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
t_exec sh -c 'cd "$1" && PATH="$2:$PATH" && shift 2 && sh "$@"' _ "$R" "$SCRATCH/bin" "$REPLAY" cases
expect_status 2 "a failed history read exits 2"
expect_err_has "history" "and says the history could not be read"
_after=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
[ -n "$_before" ] && [ "$_before" = "$_after" ] && pass "and every existing case file is kept ($_after)" ||
	fail "the case files were '$_before' before and are '$_after' after"

banner "a per-fix git read that fails touches no case file"
# A git that refuses any command carrying the word in $STUB_FAIL, and runs
# every other as the real one.
mkdir -p "$SCRATCH/bin2"
{
	echo '#!/bin/sh'
	echo 'for _a in "$@"; do [ "$_a" = "$STUB_FAIL" ] && { echo "fatal: the stub refuses $STUB_FAIL" >&2; exit 128; }; done'
	echo "exec $(command -v git) \"\$@\""
} >"$SCRATCH/bin2/git"
chmod +x "$SCRATCH/bin2/git"
for _cmd in diff blame rev-list; do
	_before=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
	t_exec sh -c 'cd "$1" && PATH="$2:$PATH" && STUB_FAIL=$3 && export STUB_FAIL && shift 3 && sh "$@"' _ "$R" "$SCRATCH/bin2" "$_cmd" "$REPLAY" cases
	expect_status 2 "a failed git $_cmd exits 2"
	expect_err_has "history" "and says the history could not be read"
	_after=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
	[ -n "$_before" ] && [ "$_before" = "$_after" ] && pass "and every existing case file is kept" ||
		fail "the case files were '$_before' before and are '$_after' after a failed git $_cmd"
done

banner "a file that cannot be written fails the run, never reads as unchanged"
if [ "$(id -u)" = 0 ]; then
	skip "running as root: a read-only directory refuses no write"
else
	printf 'stale\n' >"$CASE"
	chmod 555 "$R/.replay/cases"
	cases cases
	chmod 755 "$R/.replay/cases"
	expect_status 2 "a case file that cannot be written exits 2"
	expect_err_has "could not be written" "and names the failure on stderr"
	[ "$(cat "$CASE")" = stale ] && pass "and the case file is left as it was" ||
		fail "the case file now reads '$(tr '\n' ' ' <"$CASE")'"
fi

banner "run: a caller error exits 2 and spawns nothing"
cases run --set bogus
expect_status 2 "run --set bogus exits 2"
expect_err_has "--set" "and names --set"
cases run --bogus
expect_status 2 "an unknown flag to run exits 2"
NOSPLIT=$(mktemp -d "$SCRATCH/nosplit.XXXXXX")
git -C "$NOSPLIT" init -q
t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$NOSPLIT" "$REPLAY" run
expect_status 2 "run where no split was frozen exits 2"
expect_err_has "run 'sh scripts/replay.kit.sh cases' first" "and sends the operator to cases"

banner "run stores each trial's envelope, report, usage and the broker's check"
# A kit tree whose tier policy names one stub agent harness for the reviewer
# and another for the verifier; the stub prints a Claude Code JSON envelope
# (T-101) — or, with $SCRATCH/bad present, a line that is no report.
cases cases
RTREE="$SCRATCH/rkit"
t_kit_tree "$KIT" "$RTREE"
printf "\nTRACE_DIR='%s'\n" "$SCRATCH/rtrace" >>"$RTREE/scripts/trace.kit.config.sh"
RSTUB="$SCRATCH/rstub"
cat >"$RSTUB" <<EOF
#!/bin/sh
cat >/dev/null
env >"$SCRATCH/env.\$1"
{ pwd -P; git rev-parse --show-toplevel; git rev-parse --path-format=absolute --git-common-dir; } >"$SCRATCH/where.\$1" 2>&1
if [ -e "$SCRATCH/bad" ]; then echo 'no report here'; exit 0; fi
sha=\$(git rev-parse HEAD)
body="REVIEWED: \$sha\\\\nVERDICT: no findings — stub \$1\\\\n\\\\n## Axis 1 — Standards\\\\n\\\\n#### CRITICAL\\\\n— none found.\\\\n\\\\n#### HIGH\\\\n— none found.\\\\n\\\\n#### MEDIUM\\\\n— none found.\\\\n\\\\n#### LOW\\\\n— none found.\\\\n\\\\n## Axis 2 — Behavior (for a human)\\\\n\\\\n✅ SPECIFIED    the page.\\\\n"
printf '{"type":"result","result":"%s","modelUsage":{"stub-model-%s[1m]":{"inputTokens":10,"outputTokens":20,"cacheCreationInputTokens":30,"cacheReadInputTokens":40}}}\n' "\$body" "\$1"
EOF
chmod +x "$RSTUB"
cat >"$RTREE/scripts/agents.kit.config.sh" <<CFG
AGENT_HARNESSES='stub rival'
AGENT_HARNESS_STUB_CMD='$RSTUB reviewer {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_HARNESS_RIVAL_CMD='$RSTUB verifier {model_flag} < {prompt_file}'
AGENT_HARNESS_RIVAL_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='stub:model-for-reviewing'
AGENT_KIT_PROVIDER_STUB='home'
AGENT_KIT_PROVIDER_RIVAL='away'
AGENT_KIT_VERIFIER_CANDIDATES='rival:model-for-verifying'
AGENT_HARNESS_STUB_REPLAY_CONFINED='yes'
AGENT_HARNESS_RIVAL_REPLAY_CONFINED='yes'
CFG
# rrun [args…] — the tree's replay `run`, from the fixture's root.
rrun() {
	t_exec env -C "$R" -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u TRACE_RUN -u TRACE_PARENT \
		AGENT_SESSION_MODEL=stub:model-for-building TRACE_CONFIG="$RTREE/scripts/trace.kit.config.sh" \
		sh "$RTREE/scripts/replay.kit.sh" run "$@"
}
if ! command -v node >/dev/null 2>&1; then
	skip "no node: the envelope's report and usage are read with it"
else
	rm -rf "$R/.replay/runs"
	rrun --trials 1
	expect_status 0 "run --trials 1 exits 0"
	_tds=$(find "$R/.replay/runs" -type d -name 'trial-*' | sort)
	_n=0 _bad=''
	for _td in $_tds; do
		_n=$((_n + 1))
		head -c 1 "$_td/reviewer.envelope" | grep -q '{' || _bad="$_bad $_td:envelope"
		head -n 1 "$_td/reviewer.report" | grep -q '^REVIEWED: [0-9a-f]\{40\}$' || _bad="$_bad $_td:report"
		[ "$(cat "$_td/reviewer.usage")" = 'stub-model-reviewer 10 20 30 40' ] || _bad="$_bad $_td:usage($(cat "$_td/reviewer.usage"))"
		[ "$(cat "$_td/verifier.usage")" = 'stub-model-verifier 10 20 30 40' ] || _bad="$_bad $_td:verifier-usage"
		[ "$(cat "$_td/reviewer.check")" = valid ] || _bad="$_bad $_td:check($(cat "$_td/reviewer.check"))"
		[ "$(cat "$_td/verifier.check")" = valid ] || _bad="$_bad $_td:verifier-check($(cat "$_td/verifier.check"))"
	done
	[ "$_n" -gt 0 ] && [ -z "$_bad" ] &&
		pass "each of $_n trial(s) keeps the JSON envelope, the report taken from it, one usage line per model with its window suffix gone, and a valid check" ||
		fail "the stored trials fall short ($_n trial(s)):${_bad:- none stored}"
	_rid=$(basename "$(find "$R/.replay/runs" -mindepth 1 -maxdepth 1 -type d | head -n 1)")
	sh "$KIT/scripts/trace.sh" id --check "$_rid" &&
		pass "the run's directory is named by an id the trace minted ($_rid), never one spelled here" ||
		fail "the run's directory '$_rid' is no id of the trace's shape"
	rm -rf "$R/.replay/runs"
	touch "$SCRATCH/bad"
	rrun --trials 1
	rm -f "$SCRATCH/bad"
	expect_status 0 "a run whose reviewer returns no report still exits 0"
	_td=$(find "$R/.replay/runs" -type d -name 'trial-*' | sort | head -n 1)
	[ -n "$_td" ] && [ "$(cat "$_td/reviewer.check")" != valid ] && grep -q 'REVIEWED' "$_td/reviewer.check" &&
		pass "the invalid report's check names what the broker's validation refused" ||
		fail "the invalid report's check reads: $(cat "$_td/reviewer.check" 2>/dev/null)"
	[ "$(cat "$_td/reviewer.usage" 2>/dev/null)" = 'missing no-usage' ] &&
		pass "and a plain-text envelope's usage is counted missing, never zero" ||
		fail "a plain-text envelope's usage reads: $(cat "$_td/reviewer.usage" 2>/dev/null)"
	[ -z "$(find "$R/.replay/runs" -name 'verifier.*')" ] && pass "and no verifier runs on a trial whose report is invalid" ||
		fail "a verifier ran on an invalid report: $(find "$R/.replay/runs" -name 'verifier.*' | tr '\n' ' ')"
fi

banner "run asks the session's own agent harness for its JSON envelope, through the replay's own template"
# A reviewer mapped with no agent harness runs on the session's own (Claude
# Code): the replay declares its own template for it in the spawn's policy
# copy (T-101). A stub `claude` first on PATH records its arguments and
# answers with an envelope.
if ! command -v node >/dev/null 2>&1; then
	skip "no node: the envelope's report and usage are read with it"
else
	mkdir -p "$SCRATCH/cbin"
	cat >"$SCRATCH/cbin/claude" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$SCRATCH/claude.args"
tee -a "$SCRATCH/claude.prompt" | "$RSTUB" claude "\$@"
EOF
	chmod +x "$SCRATCH/cbin/claude"
	sed -i.bak "s/^AGENT_TIER_REVIEWER=.*/AGENT_TIER_REVIEWER='model-x'/" "$RTREE/scripts/agents.kit.config.sh"
	rm -rf "$R/.replay/runs" "$SCRATCH/claude.args" "$SCRATCH/claude.prompt"
	PATH="$SCRATCH/cbin:$PATH" rrun --trials 1
	mv "$RTREE/scripts/agents.kit.config.sh.bak" "$RTREE/scripts/agents.kit.config.sh"
	expect_status 0 "run with a reviewer on the session's own agent harness exits 0"
	_args=$(head -n 1 "$SCRATCH/claude.args" 2>/dev/null)
	case " $_args " in
	*" -p "*"--output-format json"*"--model model-x"*) pass "the reviewer ran as 'claude -p --output-format json … --model model-x'" ;;
	*) fail "the session's own agent harness was called as '$_args'" ;;
	esac
	# Restricted to the case's worktree and its staged files (replay/R11): the
	# adapter README's restricted path, never an unscoped --allowedTools, so a
	# worker reads no credential file under HOME, no project settings of the
	# commit it reviews, and no answer key under the root's .replay/.
	_staged=$(grep -oE '/[^[:space:]`]+/diff' "$SCRATCH/claude.prompt" 2>/dev/null | head -n 1)
	_adddir=$(printf '%s\n' "$_args" | sed -n 's/.*--add-dir \([^ ]*\).*/\1/p')
	case " $_args " in
	*" --allowedTools"*) fail "the reviewer still runs with an unscoped --allowedTools: '$_args'" ;;
	*" --restricted "*"--tools Read,Grep,Glob "*"--strict-mcp-config "*) pass "and with --restricted, --tools Read,Grep,Glob and --strict-mcp-config, no --allowedTools" ;;
	*) fail "the reviewer ran without the restricted path's flags: '$_args'" ;;
	esac
	[ -n "$_adddir" ] && [ -n "$_staged" ] && [ "$_adddir/diff" = "$_staged" ] &&
		pass "and --add-dir names the directory its diff is staged in ($_adddir)" ||
		fail "--add-dir is '$_adddir', the staged diff '$_staged'"
	_td=$(find "$R/.replay/runs" -type d -name 'trial-*' | sort | head -n 1)
	[ -n "$_td" ] && [ "$(cat "$_td/reviewer.usage")" = 'stub-model-claude 10 20 30 40' ] && [ "$(cat "$_td/reviewer.check")" = valid ] &&
		pass "and its envelope's report and usage were stored, the report valid" ||
		fail "the stored trial reads usage '$(cat "$_td/reviewer.usage" 2>/dev/null)', check '$(cat "$_td/reviewer.check" 2>/dev/null)'"
fi

banner "run hands a worker an allow-listed environment, never a credential under any name"
# The spawn's environment is built from an allow-list, never by unsetting the
# names a denylist knows: a credential the list never heard of — another
# forge's token, an SSH agent, a git askpass helper — must not reach a worker,
# while what the agent CLI needs to run (its PATH, HOME) still does.
if ! command -v node >/dev/null 2>&1; then
	skip "no node: the run reads the envelope with it"
else
	rm -rf "$R/.replay/runs" "$SCRATCH"/env.*
	t_exec env -C "$R" -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u TRACE_RUN -u TRACE_PARENT \
		AGENT_SESSION_MODEL=stub:model-for-building TRACE_CONFIG="$RTREE/scripts/trace.kit.config.sh" \
		GH_TOKEN=planted-gh GITLAB_TOKEN=planted-gitlab SSH_AUTH_SOCK=/planted/agent.sock \
		GIT_ASKPASS=/planted/askpass NPM_TOKEN=planted-npm AWS_SECRET_ACCESS_KEY=planted-aws \
		sh "$RTREE/scripts/replay.kit.sh" run --trials 1
	expect_status 0 "run with credentials planted in its environment exits 0"
	_envs=$(ls "$SCRATCH"/env.* 2>/dev/null | tr '\n' ' ')
	_leak=$(grep -lE '^(GH_TOKEN|GITLAB_TOKEN|SSH_AUTH_SOCK|GIT_ASKPASS|NPM_TOKEN|AWS_SECRET_ACCESS_KEY)=' "$SCRATCH"/env.* 2>/dev/null | tr '\n' ' ')
	_leak="$_leak$(grep -l 'planted' "$SCRATCH"/env.* 2>/dev/null | tr '\n' ' ')"
	[ -n "$_envs" ] && [ -z "$_leak" ] &&
		pass "no planted credential reached the reviewer or the verifier" ||
		fail "a planted credential reached a worker (${_envs:-no worker ran}): $_leak"
	_home=$(grep -c "^HOME=$HOME\$" "$SCRATCH/env.reviewer" 2>/dev/null)
	grep -q '^PATH=' "$SCRATCH/env.reviewer" 2>/dev/null && [ "${_home:-0}" -ge 1 ] &&
		pass "and the worker still has the PATH and HOME its agent CLI runs on" ||
		fail "the worker's environment lacks PATH or HOME: $(cut -d= -f1 "$SCRATCH/env.reviewer" 2>/dev/null | tr '\n' ' ')"
	# --restricted confines a worker's reads to its working directory, so that
	# directory must be the case's own linked worktree — never the root
	# checkout, whose .replay/ holds every answer key.
	_rootp=$(cd "$R" && pwd -P)
	_bad=''
	for _role in reviewer verifier; do
		_cwd=$(sed -n 1p "$SCRATCH/where.$_role" 2>/dev/null)
		_top=$(sed -n 2p "$SCRATCH/where.$_role" 2>/dev/null)
		_common=$(sed -n 3p "$SCRATCH/where.$_role" 2>/dev/null)
		[ -n "$_cwd" ] && [ "$_cwd" = "$_top" ] && [ "$_cwd" != "$_rootp" ] && [ "$_common" = "$_rootp/.git" ] ||
			_bad="$_bad $_role(cwd=$_cwd top=$_top common=$_common)"
	done
	[ -z "$_bad" ] && pass "and each worker runs from the case's own linked worktree, never the root checkout" ||
		fail "a worker ran outside its case's linked worktree:$_bad"
fi

banner "run refuses, spawning nothing, an agent harness with no confined replay template"
# Fail closed (replay/R11): a reviewer or verifier whose agent harness is
# neither the session's own Claude Code — the replay's restricted template —
# nor declared AGENT_HARNESS_<TOKEN>_REPLAY_CONFINED='yes' in the tier policy
# is refused before any spawn, --dry-run too: never an unconfined worker.
for _undeclared in RIVAL STUB; do
	_role=verifier
	[ "$_undeclared" = STUB ] && _role=reviewer
	_tok=$(printf '%s' "$_undeclared" | tr 'A-Z' 'a-z')
	cp "$RTREE/scripts/agents.kit.config.sh" "$SCRATCH/policy.keep"
	sed -i.bak "/^AGENT_HARNESS_${_undeclared}_REPLAY_CONFINED=/d" "$RTREE/scripts/agents.kit.config.sh"
	rm -rf "$R/.replay/runs" "$SCRATCH"/env.*
	rrun --trials 1
	expect_status 2 "a $_role on the undeclared agent harness '$_tok' exits 2"
	expect_err_has "the $_role agent harness '$_tok' has no confined replay template" "and names the agent harness and what it lacks"
	[ ! -d "$R/.replay/runs" ] && [ -z "$(ls "$SCRATCH"/env.* 2>/dev/null)" ] &&
		pass "and spawns, stages and stores nothing" ||
		fail "a refused run still left: $(ls "$R/.replay/runs" "$SCRATCH"/env.* 2>/dev/null | tr '\n' ' ')"
	rrun --trials 1 --dry-run
	expect_status 2 "and --dry-run refuses it too, exit 2"
	cp "$SCRATCH/policy.keep" "$RTREE/scripts/agents.kit.config.sh"
	rm -f "$RTREE/scripts/agents.kit.config.sh.bak"
done

banner "judge: --check exits 1 on invalid, 2 on no labels or a failed spawn, recording no check"
# Beside the approved tests/replay-judge.test.sh, which this suite never
# edits: the exit statuses `judge --check` states and the terminal `--label`
# writes to. A hand-built .replay/ tree — one tuning defect case, one stored
# trial of two findings inside its key — and a stub judge whose answer is the
# content of $SCRATCH/jmode: match, no-match, or fail (exit 1).
JR="$SCRATCH/jrepo"
mkdir -p "$JR"
git -C "$JR" init -q
mkdir -p "$JR/.replay/cases" "$JR/.replay/runs/r1/pr-5/trial-1"
printf 'tuning 5\n' >"$JR/.replay/split"
printf 'kind: defect\npr: 5\nreviewed: x\nbase: y\nmerged: z\nkey-fix: 6 fix(a): line two lost its guard\nkey: src/a.sh 2\n' >"$JR/.replay/cases/pr-5"
printf 'set: tuning\n' >"$JR/.replay/runs/r1/run"
_esc=$(printf '\033')
{
	printf 'REVIEWED: x\nVERDICT: not blocking\n\n## Axis 1 — Standards\n\n#### LOW\n'
	printf '**L-1** `src/a.sh:2` — the guard is gone %s[2J here\n' "$_esc"
	printf '**L-2** `src/a.sh:3` — another finding\n'
	printf '\n## Axis 2 — Behavior (for a human)\n'
} >"$JR/.replay/runs/r1/pr-5/trial-1/reviewer.report"
echo valid >"$JR/.replay/runs/r1/pr-5/trial-1/reviewer.check"
JSTUB="$SCRATCH/jstub"
cat >"$JSTUB" <<EOF
#!/bin/sh
cat >/dev/null
case \$(cat "$SCRATCH/jmode") in
match) printf 'match 0.9\nno-match 0.1\n' ;;
no-match) printf 'match 0.1\nno-match 0.9\n' ;;
*) echo 'error: the stub judge fails' >&2; exit 1 ;;
esac
EOF
chmod +x "$JSTUB"
cat >>"$RTREE/scripts/agents.kit.config.sh" <<CFG
AGENT_HARNESSES='stub rival jstub'
AGENT_HARNESS_JSTUB_CMD='$JSTUB {model_flag} < {prompt_file}'
AGENT_HARNESS_JSTUB_MODEL_FLAG='--model {model}'
AGENT_TIER_MECHANICAL_JUDGE='jstub:model-for-judging'
AGENT_KIT_PROVIDER_JSTUB='home'
AGENT_HARNESS_JSTUB_REPLAY_CONFINED='yes'
CFG
# judge [args…] — the tree's replay `judge`, from the hand-built repository.
judge() {
	t_exec env -C "$JR" -u AGENT_HARNESS_SELF -u TRACE_RUN -u TRACE_PARENT \
		TRACE_CONFIG="$RTREE/scripts/trace.kit.config.sh" sh "$RTREE/scripts/replay.kit.sh" judge "$@"
}
judge --check
expect_status 2 "--check with no labels exits 2"
expect_err_has "no labels" "and says there are none to check"
[ ! -e "$JR/.replay/judge/checks" ] && pass "and records no check" || fail "--check with no labels recorded: $(cat "$JR/.replay/judge/checks")"

printf 'match\nmatch\n' >"$SCRATCH/answers"
judge --label <"$SCRATCH/answers"
expect_status 0 "--label records two answers from stdin and exits 0"
case $T_OUT in
*"$_esc"*) fail "--label printed a finding's escape byte to the operator's terminal" ;;
*) pass "--label prints no control byte of a finding to the operator's terminal" ;;
esac
expect_out_has "the guard is gone" "and still shows the finding's text"
[ "$(grep -c . "$JR/.replay/judge/labels")" = 2 ] && pass "and the labels file holds both answers" ||
	fail "the labels file holds: $(cat "$JR/.replay/judge/labels" 2>/dev/null)"

echo no-match >"$SCRATCH/jmode"
judge --check
expect_status 1 "--check with a judge right on 0 of 2 labels exits 1"
expect_out_has "judge: invalid 0/2" "and prints judge: invalid 0/2"
echo match >"$SCRATCH/jmode"
judge --check
expect_status 0 "--check with a judge right on 2 of 2 exits 0"
expect_out_has "judge: valid 2/2" "and prints judge: valid 2/2"
_before=$(grep -c . "$JR/.replay/judge/checks")
echo fail >"$SCRATCH/jmode"
judge --check
expect_status 2 "--check whose judge spawn fails exits 2"
expect_err_has "no check recorded" "and says no check was recorded"
[ "$(grep -c . "$JR/.replay/judge/checks")" = "$_before" ] && pass "and appends nothing to the checks" ||
	fail "a failed spawn appended a check: $(tail -n 1 "$JR/.replay/judge/checks")"
judge --status
expect_out_has "judge: valid" "--status still reads the last passing check"

t_done "replay-cli"
