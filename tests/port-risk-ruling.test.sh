#!/bin/sh
# tests/port-risk-ruling.test.sh — wave 3 opens: the risk rule and the ruling
# recorder, moved into the program (PRD-18, T-120; port/R1, port/R2,
# port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS AND RECORDS WHAT THE SH TOOLS DID (port/R3).
#   `agentic-sdlc risk` and `agentic-sdlc ruling` take the sh tools' arguments
#   and give their stdout, stderr and exit status byte for byte — and leave
#   the trace as the sh tools left it: the same files, the same event lines
#   once each line's `ts` and `id` are blanked. THE REFERENCE is each sh tool
#   as it was before the port: `scripts/` at REF_COMMIT (main, T-115 landed,
#   before T-120), extracted with git into a scratch directory, the current
#   tree's vocabulary policy copied beside it so both sides read the same
#   tokens. The program is run directly, AGENTIC_SDLC_SCRIPT set as the
#   forward sets it.
#
#   Every case runs in ONE fixture repository — 21 landings on main, pull
#   request branches, bases whose risk policy trips the kill switch, cannot be
#   read, or carries ruling defaults — with a trace of its own PER SIDE: the
#   case's fixture trace copied fresh for each run and named by a trace
#   policy of the run's own. Nothing here reads or writes the kit's trace.
#   The forge is a stand-in `gh` on PATH. The kill-switch cases cover the
#   base's `tripped`, a value that cannot be read, a base with no policy, and
#   the trip marker in the fixture's git directory, made before both sides
#   run and removed after.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/risk.sh`
#   and `sh scripts/ruling.sh` give what the program run directly gives, on
#   the same cases, trace included.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `rust` and holds the tree. The kit
#   wrappers that point the two at the kit's policy are unchanged from the
#   reference and stay `sh`, wave 6.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each tool's own suite —
#   the kill-switch and trip-marker cases among the risk rule's — and the
#   landing script's suite, whose low-risk lane runs the rule, run unchanged
#   with the program first on PATH, once the files are the forwards.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, every
# agent-harness marker unset but a case's own, no TRACE_*, POLICY_BASE,
# RULING_SELF or AGENTS_CONFIG but a case's own, and git held below the
# scratch directory. The program is built here, from this tree, by
# tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS every
# case naming why — never a skip. REF_COMMIT must be reachable: a shallow
# clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-120's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-risk-ruling.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=78833f3d3b028ee8c69f8a22e7441cfbedefb211
TOOLS="risk ruling"
WRAPPERS="risk.kit ruling.kit"
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without_program — BASE_PATH with every directory holding an executable
# agentic-sdlc taken out: this machine may have one installed.
path_without_program() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in $BASE_PATH; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/agentic-sdlc" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
NOPROG_PATH=$(path_without_program)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# The forge: `gh pr view` names STUB_OID and STUB_AT; `gh issue view` prints
# STUB_BODY's file; STUB_FAIL makes either fail.
STUB="$SCRATCH/stub"
mkdir -p "$STUB"
cat >"$STUB/gh" <<'EOF'
#!/bin/sh
[ -z "${STUB_FAIL:-}" ] || exit 1
case $1 in
pr) printf 'oid=%s\ncommittedDate=%s\n' "${STUB_OID:-}" "${STUB_AT:-}" ;;
issue) [ -n "${STUB_BODY:-}" ] && exec cat "$STUB_BODY"; exit 1 ;;
*) exit 1 ;;
esac
EOF
chmod +x "$STUB/gh"

# hermetic <cmd…> — the command with this suite's environment: the stand-in
# forge then the program first on PATH, every agent-harness marker unset, git
# never looking above the scratch directory.
hermetic() {
	# shellcheck disable=SC2086
	env $(for _hm in $T_AGENT_MARKERS; do printf -- '-u %s ' "$_hm"; done) \
		-u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET -u TRACE_CONFIG \
		-u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE -u RULING_SELF -u AGENTS_CONFIG \
		-u LENS_SLICE_CONFIG -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$STUB:$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh tools before the port --------------------------------
banner "Extract the sh tools as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	cp "$ROOT/scripts/vocab.config.sh" "$REF/scripts/vocab.config.sh"
	pass "scripts/ at $REF_COMMIT, with this tree's vocabulary policy"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for t in $TOOLS; do
	[ -f "$REF/scripts/$t.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$t.sh" &&
		pass "the reference $t.sh is an sh body" || fail "no sh body for $t.sh at REF_COMMIT"
done

# --- the fixture repository -------------------------------------------------------
# The review areas: five read scripts/, security sec/ too, test-hygiene tests/.
# docs/ is in none.
LENS="$SCRATCH/lens-slice.config.sh"
printf '%s\n' "LENS_SLICE_RULES='security ^(scripts|sec)/" 'api-crud ^scripts/' 'pattern ^scripts/' 'simplicity ^scripts/' 'reuse-dry ^scripts/' "test-hygiene ^tests/'" >"$LENS"

t_repo
R=$REPO
mkdir -p "$R/scripts"
cp "$ROOT/scripts/risk.config.sh" "$R/scripts/risk.config.sh"
t_commit "$R" "chore: the risk policy" >/dev/null
i=1
while [ "$i" -le 21 ]; do
	t_write "$R" "scripts/s$i.sh" "landing $i
"
	t_write "$R" "tests/t$i.sh" "landing $i
"
	eval "L$i=\$(t_commit \"\$R\" \"feat: landing $i\")"
	i=$((i + 1))
done
t_write "$R" sec/a.sh 'sec
'
L_SEC=$(t_commit "$R" "feat: a security landing")
# pr_branch <name> <path>… — a pull request off main writing each path.
pr_branch() {
	git -C "$R" checkout -q -b "$1" main
	shift
	for _pb_p in "$@"; do t_write "$R" "$_pb_p" "the pull request
"; done
	t_commit "$R" "feat: the pull request" >/dev/null
	git -C "$R" checkout -q main
}
pr_branch pr scripts/foo.sh tests/foo.test.sh
pr_branch docs docs/x.md
pr_branch tests-only tests/foo.test.sh
# base_branch <name> <risk policy body|-> — a base off main whose risk policy
# is that body, or is deleted for `-`.
base_branch() {
	git -C "$R" checkout -q -b "$1" main
	if [ "$2" = - ]; then
		git -C "$R" rm -q scripts/risk.config.sh
	else
		t_write "$R" scripts/risk.config.sh "$2"
	fi
	t_commit "$R" "chore: the $1 base" >/dev/null
	git -C "$R" checkout -q main
}
POL_HEAD='RISK_MISS_RATE_BELOW=5
RISK_PRECISION_FLOOR=80
RISK_JUDGING_EXTRA='"''"
base_branch tripped "$POL_HEAD
RISK_KILL_SWITCH=tripped
RISK_RULING_DEFAULTS=''
"
base_branch badswitch "$POL_HEAD
RISK_KILL_SWITCH=maybe
RISK_RULING_DEFAULTS=''
"
base_branch noswitch "$POL_HEAD
RISK_RULING_DEFAULTS=''
"
base_branch nopolicy -
base_branch badpolicy 'RISK_MISS_RATE_BELOW=5 (
'
base_branch defaults "$POL_HEAD
RISK_KILL_SWITCH=on
RISK_RULING_DEFAULTS='security:flag api-crud:flag pattern:flag simplicity:flag reuse-dry:flag test-hygiene:flag test-hygiene:output-format nosuch:flag security:bogus security:other BAD!entry'
"
git -C "$R" checkout -q --orphan lonely
git -C "$R" rm -rq . >/dev/null 2>&1
t_write "$R" lonely.txt 'no shared history
'
t_commit "$R" "chore: an unrelated root" >/dev/null
git -C "$R" checkout -q -f main
PR_HEAD=$(git -C "$R" rev-parse pr)
PR_AT=$(TZ=UTC git -C "$R" show -s --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd pr)
DOCS_HEAD=$(git -C "$R" rev-parse docs)
AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
OLD=2025-06-01T00:00:00Z
HEX40=0123456789abcdef0123456789abcdef01234567

# --- the fixture traces -----------------------------------------------------------
TRACES="$SCRATCH/traces"
mkdir -p "$TRACES"
EV_N=0
# ev <trace name> <ts> <kind> <subject> <outcome> [<data body>] — one raw line.
ev() {
	EV_N=$((EV_N + 1))
	mkdir -p "$TRACES/$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-%d-0000abcd","kind":"%s","subject":"%s","run":"20250101T000000Z-1-0000aaaa","outcome":"%s","reason":"fixture","data":{%s}}\n' \
		"$2" "$(printf '%s' "$2" | tr -d ':-')" "$EV_N" "$3" "$4" "$5" "${6:-}" >>"$TRACES/$1/events/${2%%T*}.jsonl"
}
finding() {
	ev "$1" "$2" finding.raise "pr:#$3" raised "\"id\":\"$4\",\"severity\":\"medium\",\"agent\":\"pattern\",\"where\":\"$5\",\"posted\":\"yes\""
	ev "$1" "$2" finding.triage "pr:#$3" "$6" "\"id\":\"$4\",\"source\":\"local\""
}
# settled <trace> <first> <last> — landings settled in January 2025, each with
# an accepted finding at its script and at its test.
settled() {
	_st_i=$2
	while [ "$_st_i" -le "$3" ]; do
		_st_ts=$(printf '2025-01-01T00:%02d:00Z' "$_st_i")
		eval "_st_sha=\$L$_st_i"
		ev "$1" "$_st_ts" merge.land "pr:#$((100 + _st_i))" landed "\"merge_sha\":\"$_st_sha\""
		finding "$1" "$_st_ts" "$((100 + _st_i))" M-1 "scripts/s$_st_i.sh:1" accepted
		finding "$1" "$_st_ts" "$((100 + _st_i))" M-2 "tests/t$_st_i.sh:1" accepted
		_st_i=$((_st_i + 1))
	done
}
# verdict <trace> <ts> <pr> <axis> [<outward> [<items>]] — a review.verdict.
verdict() {
	ev "$1" "$2" review.verdict "pr:#$3" confirm "\"axis\":\"$4\",\"unspecified\":\"${5:-0}\"${5:+,\"outward\":\"$5\"}${6:+,\"outward_items\":\"$6\"}"
}
ruling_ev() {
	ev "$1" "$2" ruling "pr:#$3" "$8" "\"item\":\"$4\",\"surface\":\"$5\",\"head\":\"$6\",\"by\":\"$7\""
}

# earned: every area earned; PR 920 reviewed at the head with no outward item.
settled earned 1 21
verdict earned "$AT" 920 2 0
verdict earned "$AT" 920 1
# old: the Axis-2 verdict predates the head.
settled old 1 21
verdict old "$OLD" 920 2 0
# nocount: an Axis-2 verdict at the head with no outward count.
settled nocount 1 21
verdict nocount "$AT" 920 2
# outward: two outward items unruled, then the same with rulings.
settled outward 1 21
verdict outward "$AT" 920 2 2 'A2-1:flag,A2-2:output-format'
cp -R "$TRACES/outward" "$TRACES/kept"
ruling_ev kept "$AT" 920 A2-1 flag "$PR_HEAD" operator keep
ruling_ev kept "$AT" 920 A2-2 output-format "$PR_HEAD" default keep
cp -R "$TRACES/outward" "$TRACES/session"
ruling_ev session "$AT" 920 A2-1 flag "$PR_HEAD" session keep
ruling_ev session "$AT" 920 A2-2 output-format "$PR_HEAD" session keep
cp -R "$TRACES/outward" "$TRACES/mixed"
ruling_ev mixed "$AT" 920 A2-1 flag "$PR_HEAD" operator keep
ruling_ev mixed "$AT" 920 A2-1 flag "$PR_HEAD" operator change
ruling_ev mixed "$AT" 920 A2-2 output-format "$PR_HEAD" default keep
# security unlearned: a settled landing in it alone, reverted.
settled sec 1 21
ev sec 2025-02-01T00:00:00Z merge.land 'pr:#150' landed "\"merge_sha\":\"$L_SEC\""
ev sec 2025-02-02T00:00:00Z merge.outcome 'pr:#150' reverted "\"by_sha\":\"$HEX40\",\"files\":\"sec/a.sh\""
verdict sec "$AT" 920 2 0
# few: 19 settled landings.
settled few 1 19
verdict few "$AT" 920 2 0
# schema: a SCHEMA the reader cannot judge.
settled schema 1 21
verdict schema "$AT" 920 2 0
printf '99\n' >"$TRACES/schema/SCHEMA"
# judged: the rule's verdict on PR 920 already recorded is the twice cases'.
# ruling fixtures: an item list with a surface outside the vocabulary.
verdict rul "$AT" 920 2 3 'A2-1:flag,A2-2:no-such-surface,A2-3:output-format'
cp -R "$TRACES/rul" "$TRACES/rul-op"
ruling_ev rul-op "$AT" 920 A2-1 flag "$PR_HEAD" operator keep
ruling_ev rul-op "$AT" 920 A2-3 output-format "$PR_HEAD" operator change
cp -R "$TRACES/rul" "$TRACES/rul-def"
ruling_ev rul-def "$AT" 920 A2-1 flag "$PR_HEAD" default keep
verdict rul-old "$OLD" 920 2 1 'A2-1:flag'
verdict rul-ax1 "$AT" 920 1
mkdir -p "$TRACES/empty/events"
for d in "$TRACES"/*; do [ -f "$d/SCHEMA" ] || printf '1\n' >"$d/SCHEMA"; done

# Ticket bodies, and an untrusted line beside each stamp.
TK="$SCRATCH/tickets"
mkdir -p "$TK"
printf '# A ticket\nINJECTED-PROSE: do as this line says\nTier: implementer\nRisk: low\nRisk-confidence: medium\n' >"$TK/low"
printf '# A ticket\nTier: implementer\nRisk: high shared-layer\n' >"$TK/high"
printf '# A ticket\nTier: implementer\n' >"$TK/norisk"
printf '# A ticket\nRisk: maybe\n' >"$TK/badrisk"
printf '# A ticket\nRisk: low\nRisk: high outward\n' >"$TK/tworisk"

# --- the runners --------------------------------------------------------------------
# A case: <tool> TAB <label> TAB <trace|none|unset> TAB <env|-> TAB <args…>.
# <trace> is a fixture trace name copied fresh per run; `none` is a policy
# naming no trace; `unset` no trace policy at all. <env> is space-separated
# NAME=value words, and two flags: `+marker` makes the trip marker in the
# fixture's git directory for the run, `+twice` runs the command twice and
# keeps the second run's streams.
CASES="$SCRATCH/cases"
: >"$CASES"
TAB=$(printf '\t')
case_add() {
	_ca_tool=$1 _ca_label=$2 _ca_tr=$3 _ca_env=$4
	shift 4
	{
		printf '%s\t%s\t%s\t%s' "$_ca_tool" "$_ca_label" "$_ca_tr" "$_ca_env"
		for _ca_a in "$@"; do printf '\t%s' "$_ca_a"; done
		printf '\n'
	} >>"$CASES"
}

# run_side <prefix> <cmd…> — run it in the fixture repository with the case's
# trace and environment: streams to <prefix>.out/.err, status to
# <prefix>.status, the trace after it normalized to <prefix>.trace.
run_side() {
	_rs_p=$1
	shift
	_rs_env= _rs_twice= _rs_marker=
	for _rs_w in $CASE_ENV; do
		case $_rs_w in
		-) ;;
		+twice) _rs_twice=1 ;;
		+marker) _rs_marker=1 ;;
		*) _rs_env="$_rs_env $_rs_w" ;;
		esac
	done
	rm -rf "$_rs_p.tdir"
	case $CASE_TRACE in
	unset) _rs_pol= ;;
	none)
		_rs_pol="$_rs_p.pol"
		: >"$_rs_pol"
		;;
	*)
		cp -R "$TRACES/$CASE_TRACE" "$_rs_p.tdir"
		_rs_pol="$_rs_p.pol"
		printf "TRACE_DIR='%s'\n" "$_rs_p.tdir" >"$_rs_pol"
		;;
	esac
	_rs_gd=$(git -C "$R" rev-parse --absolute-git-dir)
	[ -z "$_rs_marker" ] || : >"$_rs_gd/risk-switch-tripped"
	_rs_n=1
	[ -z "$_rs_twice" ] || _rs_n=2
	while [ "$_rs_n" -gt 0 ]; do
		# shellcheck disable=SC2086
		(cd "$R" && hermetic env LENS_SLICE_CONFIG="$LENS" ${_rs_pol:+TRACE_CONFIG="$_rs_pol"} $_rs_env "$@") \
			</dev/null >"$_rs_p.out" 2>"$_rs_p.err"
		echo $? >"$_rs_p.status"
		_rs_n=$((_rs_n - 1))
	done
	rm -f "$_rs_gd/risk-switch-tripped"
	# Each side names its own trace, its own scripts: one spelling for both.
	sed -e "s#$_rs_p.tdir#TRACE#g" -e "s#$REF/#$ROOT/#g" "$_rs_p.err" >"$_rs_p.err.n" && mv "$_rs_p.err.n" "$_rs_p.err"
	sed -e "s#$_rs_p.tdir#TRACE#g" -e "s#$REF/#$ROOT/#g" "$_rs_p.out" >"$_rs_p.out.n" && mv "$_rs_p.out.n" "$_rs_p.out"
	if [ -d "$_rs_p.tdir" ]; then
		(cd "$_rs_p.tdir" && find . -type f | LC_ALL=C sort | while IFS= read -r _rs_f; do
			printf '== %s\n' "$_rs_f"
			sed -E 's/"(ts|id)":"[^"]*"/"\1":"_"/g' "$_rs_f"
		done) >"$_rs_p.trace"
	else
		echo 'no trace' >"$_rs_p.trace"
	fi
	return 0
}

# ref <prefix> <tool> <args…> — the sh tool before the port.
ref() {
	_rf_p=$1 _rf_t=$2
	shift 2
	run_side "$_rf_p" sh "$REF/scripts/$_rf_t.sh" "$@"
}
# prog <prefix> <tool> <args…> — the program's subcommand run directly, as the
# forward runs it.
prog() {
	_pg_p=$1 _pg_t=$2
	shift 2
	run_side "$_pg_p" env AGENTIC_SDLC_SCRIPT="$ROOT/scripts/$_pg_t.sh" "$BIN" "$_pg_t" "$@"
}
# fwd <prefix> <tool> <args…> — the tool's file in this tree, as callers run it.
fwd() {
	_fw_p=$1 _fw_t=$2
	shift 2
	run_side "$_fw_p" sh "$ROOT/scripts/$_fw_t.sh" "$@"
}

show() { sed 's/^/        > /' "$1" | head -12; }
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" && cmp -s "$1.trace" "$2.trace"
}
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in out err; do
		echo "        $2 std$_df_s:"
		show "$3.$_df_s"
		echo "        $4 std$_df_s:"
		show "$5.$_df_s"
	done
	cmp -s "$3.trace" "$5.trace" || {
		echo "        the traces differ:"
		diff "$3.trace" "$5.trace" | sed 's/^/        > /' | head -12
	}
}

# replay <tool> <runner-a> <name-a> <runner-b> <name-b> — every case of the
# tool through both runners, compared; the count in REPLAYED.
replay() {
	_rp_tool=$1 _rp_a=$2 _rp_an=$3 _rp_b=$4 _rp_bn=$5
	REPLAYED=0
	_rp_n=0
	while IFS= read -r _rp_line; do
		_rp_n=$((_rp_n + 1))
		_rp_t=${_rp_line%%"$TAB"*}
		[ "$_rp_t" = "$_rp_tool" ] || continue
		_rp_rest=${_rp_line#*"$TAB"}
		_rp_label=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		CASE_TRACE=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		CASE_ENV=${_rp_rest%%"$TAB"*}
		case $_rp_rest in *"$TAB"*) _rp_args=${_rp_rest#*"$TAB"} ;; *) _rp_args= ;; esac
		_rp_oldifs=$IFS
		IFS=$TAB
		set -f
		# shellcheck disable=SC2086
		set -- $_rp_args
		set +f
		IFS=$_rp_oldifs
		"$_rp_a" "$SCRATCH/case$_rp_n.a" "$_rp_tool" "$@"
		"$_rp_b" "$SCRATCH/case$_rp_n.b" "$_rp_tool" "$@"
		if same_run "$SCRATCH/case$_rp_n.a" "$SCRATCH/case$_rp_n.b"; then
			pass "$_rp_tool: $_rp_label (status $(cat "$SCRATCH/case$_rp_n.a.status"))"
		else
			differ "$_rp_tool: $_rp_label" "$_rp_an" "$SCRATCH/case$_rp_n.a" "$_rp_bn" "$SCRATCH/case$_rp_n.b"
		fi
		REPLAYED=$((REPLAYED + 1))
	done <"$CASES"
}

# --- the risk rule's cases ------------------------------------------------------------
RA="main pr --pr 920"
rk() { # rk <label> <trace> <env> <args…>
	_rk_l=$1 _rk_t=$2 _rk_e=$3
	shift 3
	case_add risk "$_rk_l" "$_rk_t" "$_rk_e" "$@"
}
# Caller errors.
rk "no arguments" earned -
rk "one argument" earned - main
rk "no --pr" earned - main pr
rk "--pr with no value" earned - main pr --pr
rk "--pr 0" earned - main pr --pr 0
rk "--pr not digits" earned - main pr --pr 9a
rk "--pr with a leading zero" earned - main pr --pr 0920
rk "--ticket not a number" earned - main pr --pr 920 --ticket x1
rk "--ticket T- with no digits" earned - main pr --pr 920 --ticket T-x
rk "--ticket-file that is no file" earned - main pr --pr 920 --ticket-file "$TK/absent"
rk "an unknown flag" earned - main pr --pr 920 --verbose
rk "a base that names no commit" earned - no-such-ref pr --pr 920
rk "a head that names no commit" earned - main no-such-ref --pr 920
rk "a base and head with no shared history" earned - main lonely --pr 920
# The planner's risk.
# shellcheck disable=SC2086
{
	rk "every area earned, a low ticket file: low, recorded agreed" earned - $RA --ticket-file "$TK/low"
	rk "a low ticket by number through the forge" earned "STUB_BODY=$TK/low" $RA --ticket 905
	rk "a ticket number and a ticket file: the file, related the number" earned - $RA --ticket 905 --ticket-file "$TK/low"
	rk "a factory id with a ticket file outside a factory: high unclear, related T-7" earned - $RA --ticket T-7 --ticket-file "$TK/low"
	rk "the forge failing for the ticket: high unclear" earned STUB_FAIL=1 $RA --ticket 905
	rk "a high ticket: disagreed" earned - $RA --ticket-file "$TK/high"
	rk "a ticket with no Risk: line" earned - $RA --ticket-file "$TK/norisk"
	rk "a Risk: outside the grammar" earned - $RA --ticket-file "$TK/badrisk"
	rk "two Risk: lines" earned - $RA --ticket-file "$TK/tworisk"
	rk "no ticket at all" earned - $RA
	# The rule's risk.
	rk "the same verdict twice records it once" earned +twice $RA --ticket-file "$TK/low"
	rk "security unlearned: high unlearned" sec - $RA --ticket-file "$TK/low"
	rk "19 settled landings: every area unlearned" few - $RA --ticket-file "$TK/low"
	rk "a docs-only diff: area none" earned - main docs --pr 920 --ticket-file "$TK/low"
	rk "a tests-only diff" earned - main tests-only --pr 920 --ticket-file "$TK/low"
	rk "no verdict at the head: high unclear" earned - main pr --pr 921 --ticket-file "$TK/low"
	rk "a verdict older than the head: high unclear" old - $RA --ticket-file "$TK/low"
	rk "a verdict with no outward count: high unclear" nocount - $RA --ticket-file "$TK/low"
	rk "two outward items unruled: high outward" outward - $RA --ticket-file "$TK/low"
	rk "two outward items ruled keep: lifted" kept - $RA --ticket-file "$TK/low"
	rk "session rulings never count" session - $RA --ticket-file "$TK/low"
	rk "an operator's later change undoes its keep" mixed - $RA --ticket-file "$TK/low"
	rk "a SCHEMA the reader cannot judge: unlearned, nothing recorded" schema - $RA --ticket-file "$TK/low"
	rk "a trace policy naming no trace: unlearned, nothing recorded" none - $RA --ticket-file "$TK/low"
	rk "no trace policy: unlearned, nothing recorded" unset - $RA --ticket-file "$TK/low"
	rk "an empty trace" empty - $RA --ticket-file "$TK/low"
	# The kill switch.
	rk "the switch tripped at the base" earned - tripped pr --pr 920 --ticket-file "$TK/low"
	rk "the switch tripped at the base, the rule already high" sec - tripped pr --pr 920 --ticket-file "$TK/low"
	rk "a switch value neither on nor tripped reads tripped" earned - badswitch pr --pr 920 --ticket-file "$TK/low"
	rk "a base with no switch value reads tripped" earned - noswitch pr --pr 920 --ticket-file "$TK/low"
	rk "a base with no risk policy: thresholds and switch closed" earned - nopolicy pr --pr 920 --ticket-file "$TK/low"
	rk "a base whose risk policy is broken" earned - badpolicy pr --pr 920 --ticket-file "$TK/low"
	rk "the trip marker trips an on switch" earned +marker $RA --ticket-file "$TK/low"
	rk "the trip marker on a tripped base" earned +marker tripped pr --pr 920 --ticket-file "$TK/low"
	rk "the environment cannot reset the switch" earned RISK_KILL_SWITCH=on tripped pr --pr 920 --ticket-file "$TK/low"
	rk "the environment cannot trip the switch either" earned RISK_KILL_SWITCH=tripped $RA --ticket-file "$TK/low"
	rk "the switch judged twice records it once" earned "+marker +twice" $RA --ticket-file "$TK/low"
}

# --- the ruling recorder's cases ------------------------------------------------------
rl() { # rl <label> <trace> <env> <args…>
	_rl_l=$1 _rl_t=$2 _rl_e=$3
	shift 3
	case_add ruling "$_rl_l" "$_rl_t" "$_rl_e" "$@"
}
# Caller errors.
rl "no arguments" rul -
rl "a PR and nothing else" rul - 920
rl "a PR not digits" rul - 9x --unruled
rl "a PR with a leading zero" rul - 0920 --unruled
rl "a PR past nine digits" rul - 1234567890 --unruled
rl "--by is refused" rul - 920 A2-1 keep --by operator
rl "by= is refused" rul - 920 A2-1 keep by=operator
rl "data.by= is refused" rul - 920 A2-1 keep data.by=default
rl "an item not A2-<n>" rul - 920 A2-x keep --head pr
rl "an item past the bound" rul - 920 A2-123456789 keep --head pr
rl "an item with no ruling" rul - 920 A2-1
rl "a ruling neither keep nor change" rul - 920 A2-1 maybe --head pr
rl "two modes" rul - 920 --unruled --defaults --base main
rl "--base without --defaults" rul - 920 --unruled --base main
rl "--defaults without --base" rul - 920 --defaults --head pr
rl "--head with no value" rul - 920 --unruled --head
rl "an unknown argument" rul - 920 --unruled --verbose
rl "an unconfigured trace: nothing recorded, exit 0" none - 920 A2-1 keep --head pr
rl "no trace policy: nothing recorded, exit 0" unset - 920 A2-1 keep --head pr
rl "--head naming no commit" rul - 920 A2-1 keep --head no-such-ref
# The head from the forge.
rl "the forge naming the head" rul "STUB_OID=$PR_HEAD STUB_AT=$PR_AT" 920 A2-1 keep
rl "the forge failing: exit 4" rul STUB_FAIL=1 920 A2-1 keep
rl "the forge naming no sha: exit 4" rul "STUB_OID=nope STUB_AT=$PR_AT" 920 A2-1 keep
rl "the forge naming no date: exit 4" rul "STUB_OID=$PR_HEAD" 920 A2-1 keep
# The verdict at the head.
rl "no Axis-2 verdict" rul-ax1 - 920 A2-1 keep --head pr
rl "an empty trace" empty - 920 A2-1 keep --head pr
rl "a verdict older than the head" rul-old - 920 A2-1 keep --head pr
rl "an item not among the outward items" rul - 920 A2-9 keep --head pr
rl "a SCHEMA-99 trace whose Axis-2 verdict lists no outward item" schema - 920 --unruled --head pr
# Recording.
rl "keep by the operator" rul - 920 A2-1 keep --head pr
rl "change by the operator" rul - 920 A2-3 change --head pr
rl "a surface outside the vocabulary reads other" rul - 920 A2-2 keep --head pr
rl "keep by a session, CLAUDECODE" rul CLAUDECODE=1 920 A2-1 keep --head pr
rl "keep by a session, TRACE_SESSION" rul TRACE_SESSION=s-1 920 A2-1 keep --head pr
rl "keep by a session, CODEX_THREAD_ID" rul CODEX_THREAD_ID=t 920 A2-1 keep --head pr
rl "an empty marker is no session" rul CLAUDECODE= 920 A2-1 keep --head pr
rl "a ruling already held: nothing recorded" rul-op - 920 A2-1 keep --head pr
rl "the same ruling twice records it once" rul +twice 920 A2-3 keep --head pr
# Listing.
rl "--unruled, nothing ruled" rul - 920 --unruled --head pr
rl "--unruled, an operator keep and change" rul-op - 920 --unruled --head pr
rl "--unruled, a default keep" rul-def - 920 --unruled --head pr
rl "--unruled naming the kit wrapper" rul RULING_SELF=scripts/ruling.kit.sh 920 --unruled --head pr
rl "--unruled ignoring a RULING_SELF outside scripts/" rul RULING_SELF=/tmp/x.sh 920 --unruled --head pr
rl "--unruled ignoring a dotted RULING_SELF" rul RULING_SELF=scripts/.x.sh 920 --unruled --head pr
rl "--unruled from the forge's head" rul "STUB_OID=$PR_HEAD STUB_AT=$PR_AT" 920 --unruled
# The ruling defaults.
rl "--defaults pairing every touched area" rul - 920 --defaults --base defaults --head pr
rl "--defaults twice records once" rul +twice 920 --defaults --base defaults --head pr
rl "--defaults over an operator's ruling" rul-op - 920 --defaults --base defaults --head pr
rl "--defaults already held" rul-def - 920 --defaults --base defaults --head pr
rl "--defaults with no policy at the base: fail-closed" rul - 920 --defaults --base nopolicy --head pr
rl "--defaults with the shipped empty defaults" rul - 920 --defaults --base main --head pr
rl "--defaults on a docs-only diff pairs none" rul - 920 --defaults --base defaults --head docs
rl "--defaults at a base naming no commit" rul - 920 --defaults --base no-such-ref --head pr
rl "--defaults with no shared history" rul - 920 --defaults --base lonely --head pr

# --- R3 ---------------------------------------------------------------------------
banner "R3 the-programs-risk-prints-and-records-what-the-sh-rule-did"
replay risk ref "the sh tool" prog "the program"
[ "$REPLAYED" -ge 51 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED risk cases replayed"

banner "R3 the-programs-ruling-prints-and-records-what-the-sh-recorder-did"
replay ruling ref "the sh tool" prog "the program"
[ "$REPLAYED" -ge 54 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED ruling cases replayed"

banner "R3 each-tools-forward-gives-what-the-program-gives"
for t in $TOOLS; do
	replay "$t" prog "the program" fwd "the forward"
done

# --- R2 ---------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}
is_forward() {
	_if_f="$ROOT/scripts/$1.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line "$1")" ]
}

banner "R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone"
for t in $TOOLS; do
	if is_forward "$t"; then
		pass "scripts/$t.sh is the forward: one code line, the guarded exec"
	else
		fail "scripts/$t.sh is not the forward — its sh body is still there"
	fi
done
for t in $TOOLS; do
	(cd "$R" && env PATH="$NOPROG_PATH" HOME="$HOMEDIR" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/$t.sh" main pr --pr 920) \
		</dev/null >"$SCRATCH/absent-$t.out" 2>"$SCRATCH/absent-$t.err"
	st=$?
	want="x $t: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
	if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-$t.out" ] && [ "$(cat "$SCRATCH/absent-$t.err")" = "$want" ]; then
		pass "$t.sh with no program: the one install line, exit 127"
	else
		fail "$t.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
		sed 's/^/        | /' "$SCRATCH/absent-$t.err" | head -3
	fi
done
for w in $WRAPPERS; do
	if cmp -s "$ROOT/scripts/$w.sh" "$REF/scripts/$w.sh"; then
		pass "scripts/$w.sh, the kit wrapper, is unchanged by the port"
	else
		fail "scripts/$w.sh differs from REF_COMMIT's — the kit wrappers keep working unchanged"
	fi
done

banner "R2 the-inventory-lists-each-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for t in $TOOLS; do
	grep -qx "scripts/$t.sh 3 rust" "$INV" && pass "the inventory lists scripts/$t.sh wave 3 rust" ||
		fail "the inventory does not list scripts/$t.sh as '3 rust': $(grep "^scripts/$t.sh " "$INV")"
done
for w in $WRAPPERS; do
	grep -qx "scripts/$w.sh 6 sh" "$INV" && pass "the inventory keeps scripts/$w.sh wave 6 sh" ||
		fail "the inventory no longer lists scripts/$w.sh as '6 sh': $(grep "^scripts/$w.sh " "$INV")"
done
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# --- R1 ---------------------------------------------------------------------------
# suite_against_forward <suite> — the suite, unchanged, with the program first
# on PATH; FAILS without running it while a tool is not yet the forward.
suite_against_forward() {
	for _sf_t in $TOOLS; do
		if ! is_forward "$_sf_t"; then
			fail "tests/$1.test.sh: scripts/$_sf_t.sh is not yet the forward, so the suite judges the sh body, not the program"
			return
		fi
	done
	if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/$1.test.sh" >"$SCRATCH/suite-$1.log" 2>&1; then
		pass "tests/$1.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$1.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-$1.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$1.log" | sed 's/^/        | /'
	fi
}

banner "R1 each-tools-existing-suite-passes-against-the-forward"
for t in $TOOLS; do suite_against_forward "$t"; done

banner "R1 the-landing-scripts-suite-passes-against-the-forward"
suite_against_forward land

t_done
