#!/bin/sh
# tests/port-land.test.sh — wave 3's last port: the landing script, with the
# lane's policy reading, moved into the program (PRD-18, T-121; port/R1,
# port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM DOES WHAT THE SH TOOL DID (port/R3). `agentic-sdlc land-kit`
#   — the subcommand ruling 5 gives `scripts/land.kit.sh` — takes the sh
#   tool's arguments and environment and gives its stdout, stderr and exit
#   status byte for byte, AND the same side effects: the same forge calls in
#   the same order (the stub forge's argv log and the bodies it was sent),
#   the same trace events (each line with its time, id, run and session
#   taken out), and the same throwaway worktrees left (none). THE REFERENCE
#   is the sh tool as it was before the port: `scripts/` at REF_COMMIT,
#   extracted with git into a scratch directory.
#
#   The forge is never real. Both sides run against the stub `gh` and the
#   stub `git` of tests/land.test.sh, lifted out of that suite as it was at
#   REF_COMMIT, so the two suites answer from one forge; and the lane's policy
#   reader and risk rule are that suite's stubs too, so the lane's reads are
#   logged beside the forge's calls. Each side runs from a kit copy of its
#   own — a repository holding that side's `scripts/` (every policy file this
#   tree's, so only the tools differ), committed once — whose path, scratch
#   directory and trace directory are written `SIDE` before the streams and
#   logs are compared. Every case starts from an empty trace, seeded the same
#   on both sides, an empty forge log and no knobs but its own.
#
#   The cases are the landing script's: every usage error and refusal, the
#   UNKNOWN merge state read again, a landing with and without the trace, a
#   train's, a factory ticket's and a ticketless one, a rejected merge, a red
#   base, a release tagged and one left untagged, the shared-layer check and
#   its fragment allowance, the /implement line, the verifier's word; and the
#   lane's: a landing, every hold, an escape handled by a revert and by a fix
#   ticket, and the sweep. Each lane policy the replay reads is comments,
#   blanks and plain assignments, or names an earlier assignment of its own:
#   what sh and the policy-file parser both read the same way.
#
# - THE LANE READS ITS POLICY THROUGH THE PARSER (port/R3, the ticket's second
#   behaviour; docs/specs/port.md, rulings 6 to 8). The one place the program
#   is NOT the sh tool: the sh tool SOURCED the copy of the lane policy the
#   policy reader gave it, so a command in it ran and its assignment counted.
#   The program reads that copy through `agentic-sdlc policy-values`: a line
#   the parser refuses is a policy that cannot be read, so the lane holds
#   `closed` (runtime/R83), and the command never runs. The banner proves the
#   difference is real: on the same case the sh reference opens the lane and
#   runs the command.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/land.kit.sh`
#   gives what the program run directly gives, on the same cases; and
#   `agentic-sdlc land`, the name the ticket gives the landing script, gives
#   what `agentic-sdlc land-kit` gives.
#
# - THE SH FILE IS THE FORWARD (port/R2). Its shebang, comments, blanks and the
#   one guarded exec line of ruling 5; the inventory lists it `3 rust`, wave 3
#   closed, and holds the tree. The landing script is kit-only — no VERSION
#   files: entry names it — so the port moves no listed path on its own: any
#   fragment the porting diff carries names only listed paths, and the
#   self-host suite stays green.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). tests/land.test.sh and the
#   risk rule's suite run, unchanged, with the program first on PATH, once the
#   file is the forward. tests/land.test.sh's section 15 reads the trace
#   kinds the landing script asks for out of its sh CODE (ADR-0019), comments
#   skipped, which a one-line forward cannot carry; those four named checks
#   are the only failures this banner allows, and every other check of that
#   suite must pass — its other checks on the file's text read comments too,
#   so the forward's comments must carry what they look for. (T-121's acceptance asks for
#   the suite "unchanged" AND the file a forward: both cannot hold for those
#   checks. This is the narrowest reading that can pass, for the operator to
#   rule on.)
#
# HERMETIC. Every run is `env -i`: PATH (the stubs, then the program, then
# this machine's PATH with any installed agentic-sdlc taken out), a scratch
# HOME and TMPDIR, AGENTIC_SDLC_FEED=off, git held below the scratch
# directory, and the stubs' knobs. The program is built here, from this
# tree, by tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS
# every case naming why — never a skip. REF_COMMIT must be reachable: a
# shallow clone fails the reference banner, naming why. jq must be on PATH:
# the stub forge answers with it.
#
# One banner per acceptance test, each named on T-121's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-land.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=dcf68f8b7c64b07c789da8c6c5b2c6434aa2c664
TOOL=land.kit
SUB=land-kit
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
mkdir -p "$HOMEDIR"
REAL_GIT=$(command -v git)
# RUN_BOUND — each landing run is bounded, so a run that hangs is a failed
# case (status 124), never a hung suite.
RUN_BOUND=
! command -v timeout >/dev/null 2>&1 || RUN_BOUND="timeout 120"

# --- the reference: the sh tool before the port ---------------------------------
banner "Extract the landing script as it was before the port, and its suite's stub forge"
REF="$SCRATCH/ref-tree"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts tests/land.test.sh | tar -x -C "$REF"; then
	pass "scripts/ and tests/land.test.sh at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
[ -f "$REF/scripts/land.kit.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/land.kit.sh" &&
	pass "the reference land.kit.sh is an sh body" || fail "no sh body for scripts/land.kit.sh at REF_COMMIT"
command -v jq >/dev/null 2>&1 && pass "jq is on PATH, so the stub forge can answer" ||
	fail "jq is not on PATH: the stub forge answers the landing script's --jq programs with it"

# lift <heredoc opener> <out> — one heredoc of the reference land.test.sh,
# byte for byte, into <out>, made executable.
lift() {
	awk -v want="$1" '$0 == want { f = 1; next } f && $0 == "EOF" { exit } f' "$REF/tests/land.test.sh" >"$2"
	chmod +x "$2"
	[ -s "$2" ] && pass "lifted $(basename "$2") from the reference suite" ||
		fail "could not lift $(basename "$2") from tests/land.test.sh at REF_COMMIT ($1)"
}
STUBS="$SCRATCH/stubs"
LANESTUBS="$SCRATCH/lanestubs"
mkdir -p "$STUBS" "$LANESTUBS"
lift "cat >\"\$STUBDIR/gh\" <<'EOF'" "$STUBS/gh"
lift "cat >\"\$STUBDIR/git\" <<'EOF'" "$STUBS/git"
lift "cat >\"\$LANEKIT/scripts/policy.sh\" <<'EOF'" "$LANESTUBS/policy.sh"
lift "cat >\"\$LANEKIT/scripts/risk.sh\" <<'EOF'" "$LANESTUBS/risk.sh"

# --- the lane's fixtures, shared by both sides ---------------------------------
LANE_FIX="$SCRATCH/lane-policies"
mkdir -p "$LANE_FIX"
printf "# the kit's lane policy, open\nLANE_OPERATOR='octocat'\nLANE_HOLD_PATTERNS='scripts/land.kit.sh .githooks/* adapters/claude-code/*'\n" >"$LANE_FIX/open"
printf "LANE_OPERATOR=''\n" >"$LANE_FIX/none"
printf "LANE_OPERATOR='octo cat; BAIT-POLICY'\n" >"$LANE_FIX/bad"
printf "LANE_OPERATOR='octocat'\nLANE_HOLD_PATTERNS='docs/*.md;BAIT-POLICY'\n" >"$LANE_FIX/badpat"
printf "LANE_OPERATOR='octocat'\n" >"$LANE_FIX/nopat"
printf "LANE_OPERATOR='-octocat'\n" >"$LANE_FIX/dash"
printf "LANE_OPERATOR='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'\n" >"$LANE_FIX/long"
# An operator named through an earlier assignment of the same file: sh and the
# parser both expand it (ruling 7).
printf "OP=octocat\nLANE_OPERATOR=\$OP\nLANE_HOLD_PATTERNS=\"docs/*.md \${OP}.txt\"\n" >"$LANE_FIX/selfref"
# Two the parser refuses and sh runs: a command substitution, and a command.
SENTINEL="$SCRATCH/sentinel"
printf 'LANE_OPERATOR="$(touch %s/cmdsub)octocat"\n' "$SENTINEL" >"$LANE_FIX/cmdsub"
printf "LANE_OPERATOR='octocat'\ntouch %s/cmdline\n" "$SENTINEL" >"$LANE_FIX/cmdline"
LANE_TICKET="$SCRATCH/lane-ticket.md"
printf '%s\n' 'BAIT-TICKET: Covers: none' 'Covers: runtime/R1' 'Test-tier: runtime/R1 suite' >"$LANE_TICKET"
lane_table() {
	printf '<!-- check-table -->\n| Requirement | Test tier | Result | Evidence |\n| --- | --- | --- | --- |\n'
	printf '| %s | %s | %s | %s |\n' "$@"
}
LANE_BODY="$SCRATCH/lane-body.md"
lane_table runtime/R1 suite pass 'tests/x.sh::a test@abcdef1' >"$LANE_BODY"
BODIES="$SCRATCH/bodies"
mkdir -p "$BODIES"
printf '%s\n' '<!-- implement: ticket=#77 tier=implementer -->' 'A body.' >"$BODIES/implement"
printf '%s\n' '<!-- implement: ticket=#77 tier=wizard -->' >"$BODIES/badtier"
{
	printf '%s\n' '<!-- implement: ticket=#77 tier=implementer -->' 'BAIT-BODY' '## Decision log' '' '<!-- decision-log -->'
	printf '%s\n' '| Decision | Surface | What was decided | Why |' '| --- | --- | --- | --- |' '| D-1 | scripts/x.sh | kept | one |' '| D-3 | scripts/z.sh | amended | one |' ''
	lane_table runtime/R1 suite pass 'tests/x.sh::a test@abcdef1'
} >"$BODIES/decisions"
lane_table runtime/R1 suite fail 'tests/x.sh::a test@abcdef1' >"$BODIES/failing"
: >"$BODIES/empty-ticket"
FACTORY_TICKET="$SCRATCH/factory-ticket.md"
printf -- '---\nid: T-90\ntype: ticket\nstage: build\n---\n\n# T-90\n\nCovers: runtime/R1\nTest-tier: runtime/R1 suite\n' >"$FACTORY_TICKET"
FRAGS="$SCRATCH/fragments"
mkdir -p "$FRAGS"
printf '# T-1\n\nMoves: scripts/shared.sh\n' >"$FRAGS/T-1.md"
printf '# T-2\n\nMoves: docs/unlisted.md\n' >"$FRAGS/T-2.md"
# The PR's checks and a base run as tests/land.test.sh's section 28 shapes
# them: two jobs that passed or were skipped, the third cancelled before a
# runner took it (no step) or after it ran (one step).
RUNS_UNRUN="$SCRATCH/runs-unrun.json"
RUNS_RAN="$SCRATCH/runs-ran.json"
for _rj in "$RUNS_UNRUN:[]" "$RUNS_RAN:[{\"name\": \"Set up job\"}]"; do
	cat >"${_rj%%:*}" <<JSON
{"status": "completed", "conclusion": "failure", "jobs": [
 {"databaseId": 71, "name": "docs gate", "status": "completed", "conclusion": "success", "steps": [{"name": "Set up job"}]},
 {"databaseId": 72, "name": "lint", "status": "completed", "conclusion": "skipped", "steps": []},
 {"databaseId": 73, "name": "parse", "status": "completed", "conclusion": "cancelled", "steps": ${_rj#*:}}]}
JSON
done
CHECKS_UNRUN="$SCRATCH/checks-unrun.json"
cat >"$CHECKS_UNRUN" <<'JSON'
[{"name": "docs gate", "bucket": "pass", "link": "https://github.com/o/r/actions/runs/901/job/71"},
 {"name": "lint", "bucket": "skipping", "link": "https://github.com/o/r/actions/runs/901/job/72"},
 {"name": "parse", "bucket": "cancel", "link": "https://github.com/o/r/actions/runs/901/job/73"}]
JSON
ESC_SHA=e5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca

# --- the two kit copies ----------------------------------------------------------
# mkkit <side> <scripts dir> — the side's kit: its scripts, this tree's
# policy files over them, the lane's stub policy reader and risk rule, and
# this tree's VERSION, committed once in a repository of its own.
mkkit() {
	_mk_d="$SCRATCH/$1"
	mkdir -p "$_mk_d/kit/scripts"
	(cd "$2" && tar -cf - .) | (cd "$_mk_d/kit/scripts" && tar -xf -)
	for _mk_p in "$ROOT"/scripts/*.config.sh; do cp "$_mk_p" "$_mk_d/kit/scripts/"; done
	cp "$LANESTUBS/policy.sh" "$LANESTUBS/risk.sh" "$_mk_d/kit/scripts/"
	cp "$ROOT/VERSION" "$_mk_d/kit/VERSION"
	"$REAL_GIT" -C "$_mk_d/kit" init -q -b main &&
		"$REAL_GIT" -C "$_mk_d/kit" -c user.name=k -c user.email=k@example.invalid -c commit.gpgsign=false add -A &&
		"$REAL_GIT" -C "$_mk_d/kit" -c user.name=k -c user.email=k@example.invalid -c commit.gpgsign=false \
			-c core.hooksPath=/nonexistent commit -q -m 'chore: the kit' ||
		fail "could not make the $1 kit a repository"
}
mkkit ref "$REF/scripts"
mkkit prog "$ROOT/scripts"

# --- one run ---------------------------------------------------------------------
# seed_one <side dir> <token> <PR> — one seeded event, through this tree's
# trace writer, into the side's trace.
seed_one() {
	_so_d=$1
	_so_t=$2
	_so_pr=$3
	set -- env -i PATH="$WITHPROG_PATH" HOME="$HOMEDIR" TRACE_DIR="$_so_d/trace" TRACE_QUIET=1 AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$ROOT/scripts/trace.kit.config.sh" sh "$ROOT/scripts/trace.sh" emit
	case $_so_t in
	iterate) "$@" kind=pr.iterate "subject=pr:#$_so_pr" outcome=stopped data.iteration=1 data.applied=0 data.rejected=0 data.escalated=0 reason=seeded ;;
	review) "$@" kind=review.verdict "subject=pr:#$_so_pr" outcome=pass data.axis=1 reason=seeded ;;
	review=*) "$@" kind=review.verdict "subject=pr:#$_so_pr" "outcome=${_so_t#review=}" data.axis=1 reason=seeded ;;
	verify=unavailable) "$@" kind=verify.verdict "subject=pr:#$_so_pr" outcome=unavailable data.via=broker reason=seeded ;;
	verify=*)
		# A disputed verifier blocked, with check-table pins it disputed.
		_so_n=0 _so_o=${_so_t#verify=}
		[ "$_so_o" != disputed ] || _so_n=2 _so_o=blocked
		"$@" kind=verify.verdict "subject=pr:#$_so_pr" "outcome=$_so_o" data.via=broker \
			data.reviewed=abcdef0123456789abcdef0123456789abcdef01 data.provider=anthropic data.rung=cross-provider "data.disputed=$_so_n" reason=seeded
		;;
	start=*) "$@" kind=ticket.start "subject=ticket:${_so_t#start=}" outcome=read reason=seeded ;;
	escape=*)
		"$@" kind=merge.land "subject=pr:#${_so_t#escape=}" outcome=landed data.via=lane "data.merge_sha=$ESC_SHA" data.method=merge reason=BAIT-LANDING &&
			"$@" kind=merge.outcome "subject=pr:#${_so_t#escape=}" outcome=qa-failed data.ticket=T-90 reason=BAIT-OUTCOME
		;;
	*) false ;;
	esac </dev/null >/dev/null 2>&1 || fail "could not seed $_so_t on pr:#$_so_pr"
}

# norm <side dir> <file> — the side's paths written SIDE, a mktemp name's
# random tail written X, and the clock's waited seconds written N.
norm() {
	sed -E -e "s#$1#SIDE#g" -e 's#(lane-escape|land-read|land)\.[A-Za-z0-9]{6,}#\1.X#g' \
		-e 's#waited [0-9]+s#waited Ns#g' -e 's#"waited":"[0-9]+"#"waited":"N"#g' "$2" >"$2.n" && mv "$2.n" "$2"
}

# side_run <prefix> <ref|prog|fwd|alias> <args…> — one run of the landing
# script in its side's kit, from a fresh state: an empty trace seeded with
# CASE_SEED's tokens on CASE_PR, an empty forge log, the knob file CASE_KNOBS
# names, CASE_ENV's assignments; then stdout, stderr, status, the forge log
# with the bodies it was sent, the trace's events and the worktrees left,
# each normalized, in <prefix>.out .err .status .log .trace .wt.
side_run() {
	_sr_p=$1
	_sr_m=$2
	shift 2
	case $_sr_m in ref) _sr_d="$SCRATCH/ref" ;; *) _sr_d="$SCRATCH/prog" ;; esac
	_sr_k="$_sr_d/kit"
	rm -rf "$_sr_d/trace" "$_sr_d/gitdir" "$_sr_d/tmp" "$SENTINEL"
	mkdir -p "$_sr_d/trace" "$_sr_d/gitdir" "$_sr_d/tmp" "$SENTINEL"
	: >"$_sr_d/gh.log"
	: >"$_sr_d/gh.log.bodies"
	cp "$CASE_KNOBS" "$_sr_d/gh.knobs"
	for _sr_t in ${CASE_SEED-iterate review verify=pass}; do seed_one "$_sr_d" "$_sr_t" "${CASE_PR:-0}"; done
	_sr_trace="TRACE_DIR=$_sr_d/trace"
	[ "${CASE_TRACE:-on}" = on ] || _sr_trace="TRACE_CONFIG=$_sr_k/scripts/trace.config.sh"
	case $_sr_m in
	prog) set -- env AGENTIC_SDLC_SCRIPT="$_sr_k/scripts/land.kit.sh" "$BIN" "$SUB" "$@" ;;
	alias) set -- env AGENTIC_SDLC_SCRIPT="$_sr_k/scripts/land.kit.sh" "$BIN" land "$@" ;;
	*) set -- sh "$_sr_k/scripts/land.kit.sh" "$@" ;;
	esac
	# shellcheck disable=SC2086 # CASE_ENV is assignment words, split on purpose
	(cd "$_sr_k" && $RUN_BOUND env -i PATH="$STUBS:$WITHPROG_PATH" HOME="$HOMEDIR" TMPDIR="$_sr_d/tmp" "$_sr_trace" \
		STUB_LOG="$_sr_d/gh.log" STUB_KNOBS="$_sr_d/gh.knobs" STUB_GIT_DIR="$_sr_d/gitdir" STUB_BASE_TREE="$_sr_k" \
		STUB_DEFAULT_ISSUE="$LANE_TICKET" STUB_DEFAULT_BODY="$LANE_BODY" LANE_FIX="$LANE_FIX" REAL_GIT="$REAL_GIT" \
		LAND_ROOT_CHECKOUT="$_sr_d/no-root" LAND_POLL_SECONDS=0 AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 ${CASE_ENV:-} "$@") \
		</dev/null >"$_sr_p.out" 2>"$_sr_p.err"
	echo $? >"$_sr_p.status"
	{ cat "$_sr_d/gh.log"; echo '--- bodies'; cat "$_sr_d/gh.log.bodies"; } >"$_sr_p.log"
	find "$_sr_d/trace" -type f -name '*.jsonl' | LC_ALL=C sort | while IFS= read -r _sr_f; do
		jq -c 'del(.ts, .id, .run, .parent, .session)' "$_sr_f"
	done >"$_sr_p.trace" 2>&1
	(cd "$_sr_d/gitdir" && find . | LC_ALL=C sort) >"$_sr_p.wt"
	(cd "$SENTINEL" && find . | LC_ALL=C sort) >"$_sr_p.ran"
	for _sr_f in out err log trace wt; do norm "$_sr_d" "$_sr_p.$_sr_f"; done
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }
SIDES="out err status log trace wt ran"
same_run() {
	for _sm_s in $SIDES; do cmp -s "$1.$_sm_s" "$2.$_sm_s" || return 1; done
}
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in $SIDES; do
		cmp -s "$3.$_df_s" "$5.$_df_s" && continue
		echo "        $2 $_df_s:"
		show "$3.$_df_s"
		echo "        $4 $_df_s:"
		show "$5.$_df_s"
	done
}

# lc <label> [STUB_*=v | CASE_*=v]… -- <args…> — one case through PAIR_A and
# PAIR_B, compared. STUB_* words are the forge's knobs for this case alone;
# CASE_SEED, CASE_PR (the first numeric argument by default), CASE_TRACE and
# CASE_ENV set the case's state.
CASE_N=0
lc() {
	_lc_l=$1
	shift
	CASE_N=$((CASE_N + 1))
	CASE_KNOBS="$SCRATCH/case$CASE_N.knobs"
	: >"$CASE_KNOBS"
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		case $1 in
		STUB_*=*) printf "%s='%s'\n" "${1%%=*}" "${1#*=}" >>"$CASE_KNOBS" ;;
		CASE_*=*) eval "${1%%=*}=\${1#*=}" ;;
		esac
		shift
	done
	shift
	if [ -z "${CASE_PR:-}" ]; then
		for _lc_a; do case $_lc_a in '' | *[!0-9]*) ;; *) CASE_PR=$_lc_a && break ;; esac; done
	fi
	side_run "$SCRATCH/case$CASE_N.a" "$PAIR_A" "$@"
	side_run "$SCRATCH/case$CASE_N.b" "$PAIR_B" "$@"
	if same_run "$SCRATCH/case$CASE_N.a" "$SCRATCH/case$CASE_N.b"; then
		pass "$_lc_l (status $(cat "$SCRATCH/case$CASE_N.a.status"))"
	else
		differ "$_lc_l" "$PAIR_AN" "$SCRATCH/case$CASE_N.a" "$PAIR_BN" "$SCRATCH/case$CASE_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
	unset CASE_SEED CASE_PR CASE_TRACE CASE_ENV
}

REL="STUB_VER_BEFORE=0.1.0"
REL2="STUB_VER_AFTER=0.2.0"

# ================================================================================
# The cases
# ================================================================================
refusal_cases() {
	REPLAYED=0
	lc "no arguments: usage, exit 2" CASE_SEED= --
	lc "a PR that is not a number" CASE_SEED= -- abc
	lc "an unknown flag" -- 120 --frob
	lc "--ticket with no value" -- 120 --ticket
	lc "--ticket that is neither an issue nor a factory id" -- 120 --ticket T-0x
	lc "--train with --unasked" -- 120 --train --unasked 'away'
	lc "--lane with --no-review" -- 120 --lane --no-review 'x'
	lc "--lane with --train" -- 120 --lane --train
	lc "--escapes with a PR" -- 120 --escapes
	lc "--escapes with --ticket" CASE_SEED= -- --escapes --ticket 7
	lc "LAND_JOB_READ_TRIES=0 refused before any forge call" CASE_ENV=LAND_JOB_READ_TRIES=0 -- 120
	lc "LAND_JOB_READ_TRIES=abc refused" CASE_ENV=LAND_JOB_READ_TRIES=abc -- 120
	lc "a red check" STUB_CHECKS_RC=1 -- 101
	lc "pending checks" STUB_CHECKS_RC=8 -- 107
	lc "a conflicting PR" STUB_MERGEABLE=CONFLICTING -- 102
	lc "a draft" STUB_DRAFT=true -- 103
	lc "a human's changes requested" STUB_REVIEW=CHANGES_REQUESTED -- 104
	lc "a PR behind its base" STUB_MSS=BEHIND -- 105
	lc "a PR already merged" STUB_PRSTATE=MERGED -- 106
	lc "a forge that does not answer for the PR" STUB_VIEW_RC=1 -- 110
	lc "a head the forge does not answer for" STUB_HEAD_RC=1 -- 111
	lc "a merge state UNKNOWN, then CLEAN: read again, then landed" "STUB_MSS_SEQ=UNKNOWN UNKNOWN CLEAN" CASE_ENV=LAND_POLL_TRIES=4 -- 112 --unasked away
	lc "a merge state UNKNOWN that never settles: refused naming the wait" STUB_MSS=UNKNOWN CASE_ENV=LAND_POLL_TRIES=2 -- 113
	lc "mergeability UNKNOWN that never settles" STUB_MERGEABLE=UNKNOWN CASE_ENV=LAND_POLL_TRIES=2 -- 114
	lc "no pr.iterate at the head: refused" CASE_SEED=review -- 115
	lc "no review.verdict at the head: refused" CASE_SEED=iterate -- 116
	lc "a blocked review is no review" "CASE_SEED=iterate review=blocked" -- 117
	lc "neither, one refusal naming both" CASE_SEED= -- 118
	lc "a head committed after the seeds: neither counts" STUB_HEAD_DATE=2999-01-01T00:00:00Z -- 119
	lc "a shared-layer file moved, no bump: refused" "STUB_PR_FILES=scripts/shared.sh docs/notes.md" -- 700
	lc "a shared-layer file moved, its diff unreadable" STUB_PR_DIFF_RC=1 -- 704
	lc "the head's VERSION unreadable" "STUB_PR_FILES=scripts/shared.sh" STUB_PR_HEAD_SHOW_RC=128 -- 705
	lc "a fragment naming an unlisted path refuses" "STUB_PR_FILES=scripts/shared.sh .unreleased/T-2.md" \
		STUB_HEAD_FRAGMENTS=.unreleased/T-2.md "STUB_FRAGMENT_DIR=$FRAGS" -- 706
	lc "a fragment the head cannot give refuses" "STUB_PR_FILES=scripts/shared.sh .unreleased/T-3.md" \
		STUB_HEAD_FRAGMENTS=.unreleased/T-3.md "STUB_FRAGMENT_DIR=$FRAGS" -- 707
	lc "a bump whose head still holds a fragment refuses" "STUB_PR_FILES=VERSION UPDATING.md .unreleased/T-1.md" \
		STUB_PR_VER_HEAD=0.2.0 STUB_HEAD_FRAGMENTS=.unreleased/T-1.md "STUB_FRAGMENT_DIR=$FRAGS" -- 708
}

landing_cases() {
	REPLAYED=0
	lc "a green PR lands, unasked with no terminal" -- 120
	lc "a green PR lands, --unasked with a reason" -- 121 --unasked 'the operator is away'
	lc "the forge's answers bottom-up" STUB_ORDER=reversed -- 122
	lc "no iteration and no review, both overridden with reasons" CASE_SEED= -- 123 --no-iteration 'a diary stamp' --no-review 'prose only'
	lc "the trace unconfigured: the merge unchanged, nothing recorded" CASE_SEED= CASE_TRACE=off -- 124
	lc "--train: via=train, no verdict asked" -- 125 --train
	lc "--ticket 55" -- 126 --ticket 55
	lc "--ticket T-90, a factory ticket the trace saw started" "CASE_SEED=iterate review verify=pass start=T-90" -- 127 --ticket T-90
	lc "--ticket T-91, a factory ticket nobody started" -- 128 --ticket T-91
	lc "no closing reference and no --ticket" STUB_TICKET= -- 129
	lc "the /implement line in the body" "STUB_BODY_FILE=$BODIES/implement" -- 130
	lc "an /implement line whose tier the checker refuses" "STUB_BODY_FILE=$BODIES/badtier" -- 131
	lc "a blocked verifier at the head is recorded, and lands" "CASE_SEED=iterate review verify=blocked" -- 132
	lc "no verifier at the head" "CASE_SEED=iterate review" -- 133
	lc "the merge the forge rejects: stopped, exit 1" STUB_MERGE_RC=1 -- 134
	lc "a red base workflow, untagged: exit 1" STUB_WATCH_RC=1 -- 135
	lc "no merge commit named: workflows unknown, exit 1" STUB_SHA= -- 136
	lc "no run within the wait" STUB_RUNS= -- 137
	lc "a run that shows late" STUB_RUNS= STUB_RUNS_LATE=902 -- 138
	lc "a release red on its push, green on its re-run: tagged and landed" $REL $REL2 STUB_WATCH_RC=1 STUB_WATCH_RC_AFTER=0 -- 190
	lc "a release whose re-run is refused as already running" $REL $REL2 STUB_WATCH_RC=1 STUB_RERUN_RC=1 \
		"STUB_RERUN_ERR=run 901 is already running" -- 191
	lc "a release whose tag cannot be made: merged, not landed" $REL $REL2 STUB_TAG_RC=1 -- 192
	lc "a release whose tag cannot be pushed" $REL $REL2 STUB_PUSH_RC=1 -- 193
	lc "a release whose tag origin already holds on the merge commit" $REL $REL2 \
		STUB_REMOTE_TAG=abcdef0123456789abcdef0123456789abcdef01 -- 194
	lc "a release whose tag names another commit" $REL $REL2 STUB_REMOTE_TAG=9999999999999999999999999999999999999999 -- 195
	lc "the shared layer moved with its bump" "STUB_PR_FILES=scripts/shared.sh VERSION UPDATING.md" STUB_PR_VER_HEAD=0.2.0 -- 701
	lc "the shared layer moved under a fragment naming it" "STUB_PR_FILES=scripts/shared.sh .unreleased/T-1.md" \
		STUB_HEAD_FRAGMENTS=.unreleased/T-1.md "STUB_FRAGMENT_DIR=$FRAGS" -- 702
	lc "no listed path moved" "STUB_PR_FILES=docs/notes.md README.md" -- 703
	lc "a check no runner took, beside one that passed: neutral" STUB_CHECKS_RC=1 "STUB_CHECKS_JSON=$CHECKS_UNRUN" \
		"STUB_RUN_JSON=$RUNS_UNRUN" -- 139
	lc "a check that ran and was cancelled: refused" STUB_CHECKS_RC=1 "STUB_CHECKS_JSON=$CHECKS_UNRUN" \
		"STUB_RUN_JSON=$RUNS_RAN" -- 142
	lc "a base run red only by a job no runner took: green" STUB_WATCH_RC=1 "STUB_RUN_JSON=$RUNS_UNRUN" -- 143
	lc "a base run red by a job that ran: red, exit 1" STUB_WATCH_RC=1 "STUB_RUN_JSON=$RUNS_RAN" -- 144
	lc "a base job stuck in progress after its run ended" "STUB_STALL=71 kit-ci / build" -- 140
	lc "a stuck job stuck again after its re-run: a stop" "STUB_STALL=71 kit-ci / build" "STUB_STALL_AFTER=71 kit-ci / build" -- 141
	lc "a stuck job whose re-run is refused" "STUB_STALL=71 kit-ci / build" STUB_RERUN_RC=1 -- 145
}

lane_cases() {
	REPLAYED=0
	lc "the lane lands a low-risk PR" STUB_LANE=open "STUB_BODY_FILE=$BODIES/decisions" -- 9101 --lane
	lc "the lane with --ticket T-90 at the base" STUB_LANE=open "STUB_FACTORY_TICKET=$FACTORY_TICKET" -- 9102 --lane --ticket T-90
	lc "a lane policy naming no operator: closed" STUB_LANE=none -- 9103 --lane
	lc "an operator that is no forge login: closed" STUB_LANE=bad -- 9104 --lane
	lc "an operator with a leading hyphen: closed" STUB_LANE=dash -- 9105 --lane
	lc "an operator of 40 characters: closed" STUB_LANE=long -- 9106 --lane
	lc "the policy reader failing closed: closed" STUB_LANE=fail -- 9107 --lane
	lc "an operator named through the file's own earlier name" STUB_LANE=selfref -- 9108 --lane
	lc "a hold pattern list that is no list" STUB_LANE=badpat "STUB_PR_FILES=docs/a.md" -- 9109 --lane
	lc "no hold patterns" STUB_LANE=nopat "STUB_PR_FILES=.githooks/pre-push" -- 9110 --lane
	lc "this checkout's risk rule drifted from the base's" STUB_LANE=open STUB_DRIFT=risk.sh -- 9111 --lane
	lc "this checkout's landing script drifted from the base's" STUB_LANE=open STUB_DRIFT=land.kit.sh -- 9112 --lane
	lc "the base cannot give its copies: drift" STUB_LANE=open STUB_DRIFT=gone -- 9113 --lane
	lc "a judging file in the diff: path" STUB_LANE=open STUB_TOUCHED=1 -- 9114 --lane
	lc "the policy reader failing closed on the diff: path" STUB_LANE=open STUB_TOUCHED=3 -- 9115 --lane
	lc "a path the hold patterns select: path" STUB_LANE=open "STUB_PR_FILES=.githooks/pre-push" -- 9116 --lane
	lc "a VERSION-listed path: path" STUB_LANE=open "STUB_PR_FILES=scripts/shared.sh .unreleased/T-1.md" \
		STUB_HEAD_FRAGMENTS=.unreleased/T-1.md "STUB_FRAGMENT_DIR=$FRAGS" -- 9117 --lane
	lc "a red base head: base-red" STUB_LANE=open "STUB_BASE_RUNS=success failure" -- 9118 --lane
	lc "the base's runs unreadable: base-red" STUB_LANE=open STUB_BASE_RUNS_RC=1 -- 9119 --lane
	lc "a failing check-table row: check-table" STUB_LANE=open "STUB_BODY_FILE=$BODIES/failing" -- 9120 --lane
	lc "no ticket body: check-table" STUB_LANE=open "STUB_ISSUE_FILE=$BODIES/empty-ticket" -- 9121 --lane
	lc "the ticket unreadable: check-table" STUB_LANE=open STUB_ISSUE_RC=1 -- 9122 --lane
	lc "a disputed verifier: verifier disputed" STUB_LANE=open "CASE_SEED=iterate review verify=disputed" -- 9123 --lane
	lc "a blocked verifier with no disputed pin: verifier blocked" STUB_LANE=open "CASE_SEED=iterate review verify=blocked" -- 9132 --lane
	lc "an unavailable verifier: verifier unavailable" STUB_LANE=open "CASE_SEED=iterate review verify=unavailable" -- 9124 --lane
	lc "no verifier: verifier none" STUB_LANE=open "CASE_SEED=iterate review" -- 9125 --lane
	lc "a tripped switch: switch" STUB_LANE=open STUB_SWITCH=tripped -- 9126 --lane
	lc "a high effective risk: risk" STUB_LANE=open STUB_EFFECTIVE=high -- 9127 --lane
	lc "no effective line: risk" STUB_LANE=open STUB_EFFECTIVE= -- 9128 --lane
	lc "a refusal before the lane's checks: exit 2" STUB_LANE=open STUB_CHECKS_RC=1 -- 9129 --lane
	lc "the lane's merge, rejected: exit 1" STUB_LANE=open STUB_MERGE_RC=1 -- 9130 --lane
	lc "a base workflow failing after a lane landing: notice, exit 1" STUB_LANE=open STUB_WATCH_RC=1 STUB_NOTICE=9402 -- 9131 --lane
	lc "a lane landing's escape: a revert PR, a notice, then the PR lands" "CASE_SEED=iterate review verify=pass escape=9201" \
		STUB_LANE=open "STUB_PR_FILES=scripts/feature.sh" STUB_REVERT_PR=9301 STUB_NOTICE=9401 -- 9170 --lane
	lc "an escape whose revert does not apply: a fix ticket" "CASE_SEED=iterate review verify=pass escape=9202" \
		STUB_LANE=open STUB_REVERT_RC=1 STUB_FIX_TICKET=9501 STUB_NOTICE=9401 -- 9171 --lane
	lc "an escape whose revert PR cannot be opened: held escape" "CASE_SEED=iterate review verify=pass escape=9203" \
		STUB_LANE=open STUB_PR_CREATE_RC=1 -- 9172 --lane
	lc "the sweep on an open lane with nothing to handle" CASE_SEED= STUB_LANE=open -- --escapes
	lc "the sweep on a closed lane" CASE_SEED= STUB_LANE=none -- --escapes
	lc "the sweep handles an escape" "CASE_SEED=escape=9204" STUB_LANE=open STUB_REVERT_PR=9302 STUB_NOTICE=9403 -- --escapes
	lc "the sweep with no default branch to read" CASE_SEED= STUB_LANE=open STUB_REPO_RC=1 -- --escapes
}

# --- R3 ------------------------------------------------------------------------
PAIR_A=ref PAIR_AN="the sh tool" PAIR_B=prog PAIR_BN="the program"

banner "R3 the-programs-landing-script-refuses-as-the-sh-tool-does"
refusal_cases
[ "$REPLAYED" -ge 35 ] && pass "$REPLAYED refusal cases replayed" || fail "only $REPLAYED refusal cases replayed"

banner "R3 the-programs-landing-script-lands-tags-waits-and-records-as-the-sh-tool-does"
landing_cases
[ "$REPLAYED" -ge 30 ] && pass "$REPLAYED landing cases replayed" || fail "only $REPLAYED landing cases replayed"

banner "R3 the-programs-lane-holds-lands-and-handles-escapes-as-the-sh-tool-does"
lane_cases
[ "$REPLAYED" -ge 35 ] && pass "$REPLAYED lane cases replayed" || fail "only $REPLAYED lane cases replayed"

banner "R3 the-programs-lane-reads-its-policy-through-the-parser-at-the-base"
# The difference is real: the sh reference sources the copy, so the command
# runs and the lane opens; the program parses it, so the lane is closed and
# the command never runs.
for pol in cmdsub cmdline; do
	CASE_N=$((CASE_N + 1))
	CASE_KNOBS="$SCRATCH/case$CASE_N.knobs"
	printf "STUB_LANE='%s'\n" "$pol" >"$CASE_KNOBS"
	CASE_PR=9140
	side_run "$SCRATCH/case$CASE_N.ref" ref 9140 --lane
	side_run "$SCRATCH/case$CASE_N.prog" prog 9140 --lane
	unset CASE_PR
	r="$SCRATCH/case$CASE_N.ref"
	p="$SCRATCH/case$CASE_N.prog"
	if [ "$(cat "$r.status")" = 0 ] && [ "$(tail -n 1 "$r.out")" = 'lane: landed' ] && grep -qx "./$pol" "$r.ran"; then
		pass "$pol: the sh reference ran the policy's command and opened the lane — the case tells the two readings apart"
	else
		fail "$pol: the sh reference did not run the command and land (status $(cat "$r.status")): the case proves nothing"
	fi
	if [ "$(cat "$p.status")" = 4 ] && [ "$(cat "$p.out")" = 'lane: held closed' ]; then
		pass "$pol: the program holds closed, exit 4 — a policy the parser refuses cannot be read"
	else
		fail "$pol: the program did not hold closed with exit 4 (status $(cat "$p.status")):"
		show "$p.out"
		show "$p.err"
	fi
	grep -q '^ARGV: pr merge' "$p.log" && fail "$pol: the program asked the forge to merge" ||
		pass "$pol: the program asked the forge for no merge"
	grep -q "\"hold\":\"closed\"" "$p.trace" && pass "$pol: the program recorded its closed hold" ||
		fail "$pol: the program recorded no merge.land skipped with hold closed"
	if grep -q . "$p.ran"; then
		[ "$(cat "$p.ran")" = . ] && pass "$pol: the program never ran the policy's command" ||
			fail "$pol: the program ran a command from the lane policy: $(tr '\n' ' ' <"$p.ran")"
	else
		fail "$pol: no record of what ran"
	fi
	grep -qx "ARGV: policy read scripts/lane.kit.config.sh --base refs/remotes/origin/main" "$p.log" &&
		pass "$pol: the program took the copy from the policy reader, at origin's base" ||
		fail "$pol: the program did not read the lane policy through the policy reader at the base: $(grep 'ARGV: policy' "$p.log")"
done

banner "R3 the-landing-scripts-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
refusal_cases
landing_cases
lane_cases
# The ticket names the landing script `agentic-sdlc land`; ruling 5 names the
# forward's subcommand `land-kit`. Each gives what the other gives.
PAIR_A=prog PAIR_AN="agentic-sdlc land-kit" PAIR_B=alias PAIR_BN="agentic-sdlc land"
lc "land and land-kit: usage" CASE_SEED= --
lc "land and land-kit: a refusal" STUB_CHECKS_RC=1 -- 101
lc "land and land-kit: a landing" -- 120
lc "land and land-kit: a lane hold" STUB_LANE=none -- 9103 --lane

# --- R2 ------------------------------------------------------------------------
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

banner "R2 the-landing-scripts-file-is-the-forward-and-its-sh-body-is-gone"
if is_forward "$TOOL"; then
	pass "scripts/$TOOL.sh is the forward: one code line, the guarded exec of agentic-sdlc $SUB"
else
	fail "scripts/$TOOL.sh is not the forward — its sh body is still there"
fi
NOREPO="$SCRATCH/norepo"
mkdir -p "$NOREPO"
(cd "$NOREPO" && env -i PATH="$NOPROG_PATH" HOME="$HOMEDIR" GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off \
	sh "$ROOT/scripts/$TOOL.sh" 120) </dev/null >"$SCRATCH/absent.out" 2>"$SCRATCH/absent.err"
st=$?
want="x $TOOL: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent.out" ] && [ "$(cat "$SCRATCH/absent.err")" = "$want" ]; then
	pass "$TOOL.sh with no program: the one install line, exit 127"
else
	fail "$TOOL.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
	sed 's/^/        | /' "$SCRATCH/absent.err" | head -3
fi

banner "R2 the-inventory-lists-it-rust-closes-wave-3-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
grep -qx "scripts/$TOOL.sh 3 rust" "$INV" && pass "the inventory lists scripts/$TOOL.sh wave 3 rust" ||
	fail "the inventory does not list scripts/$TOOL.sh as '3 rust': $(grep "^scripts/$TOOL.sh " "$INV")"
left=$(awk '!/^#/ && NF == 3 && $2 == "3" && $3 != "rust" { print $1 }' "$INV")
[ -z "$left" ] && pass "every wave 3 tool is listed rust: wave 3 is closed" ||
	fail "wave 3 is not closed — still sh: $(printf '%s\n' "$left" | tr '\n' ' ')"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/port-inventory.test.sh" >"$SCRATCH/suite-port-inventory.log" 2>&1; then
	pass "tests/port-inventory.test.sh passes"
else
	fail "tests/port-inventory.test.sh fails:"
	tail -5 "$SCRATCH/suite-port-inventory.log" | sed 's/^/        | /'
fi

banner "R2 the-landing-script-is-kit-only-so-any-fragment-names-only-listed-paths-and-self-host-is-green"
# The landing script is no VERSION files: entry, and bootstrap strips it: the
# port moves no listed path of its own, so it owes no Moves: line — but a
# fragment the diff carries names listed paths only, and self-host is green.
awk '/^files:/ { f = 1; next } f && /^[a-z]/ { f = 0 } f { print $1 }' "$ROOT/VERSION" | grep -qx "scripts/$TOOL.sh" &&
	fail "scripts/$TOOL.sh is VERSION-listed: the port moves the shared layer and owes a Moves: line" ||
	pass "scripts/$TOOL.sh is not VERSION-listed"
grep -q "scripts/$TOOL\.sh" "$ROOT/bootstrap.sh" && sed -n '/^KIT_ONLY="/p' "$ROOT/bootstrap.sh" | grep -q "scripts/$TOOL\.sh" &&
	pass "bootstrap's KIT_ONLY list still strips scripts/$TOOL.sh" ||
	fail "scripts/$TOOL.sh is not on bootstrap's KIT_ONLY list"
FRAG="$ROOT/.unreleased/T-121.md"
if [ -f "$FRAG" ]; then
	bad=$(sed -n 's/^Moves: //p' "$FRAG" | while IFS= read -r m; do
		awk '/^files:/ { f = 1; next } f && /^[a-z]/ { f = 0 } f { print $1 }' "$ROOT/VERSION" | grep -qxF "$m" || echo "$m"
	done)
	[ -z "$bad" ] && pass ".unreleased/T-121.md names only VERSION-listed paths" ||
		fail ".unreleased/T-121.md names a path VERSION does not list: $bad"
else
	pass "no .unreleased/T-121.md: the port moves no listed path"
fi
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
fi

# --- R1 ------------------------------------------------------------------------
# suite_log <suite file> — the suite, unchanged, with the program first on
# PATH; 0 when it ran against the forward, 1 when the file is no forward yet.
suite_log() {
	if ! is_forward "$TOOL"; then
		fail "$1: scripts/$TOOL.sh is not yet the forward, so the suite judges the sh body, not the program"
		return 1
	fi
	SUITE_LOG="$SCRATCH/suite-$(basename "$1").log"
	env PATH="$WITHPROG_PATH" sh "$ROOT/$1" >"$SUITE_LOG" 2>&1
	SUITE_RC=$?
	return 0
}

banner "R1 the-landing-scripts-suite-passes-against-the-forward-but-for-its-checks-on-the-sh-text"
# The checks of tests/land.test.sh's section 15 read the trace kinds out of
# scripts/land.kit.sh's sh CODE, comments skipped: a one-line forward has
# none, so they cannot pass. Each is named by the start of its failure line,
# and nothing else of that suite may fail. (Its other checks on the file's
# text — the merge.land emitter and merge scan, the lane block markers, the
# policy reader's call, the base-red notice block, the knob in the header —
# read comments too, which a forward may carry, so they are not excused.)
TEXT_CHECKS="the script's reads read as
ADR-0019 and the records amending it do not name the landing script's read of: no show --kind read found
bait: a record that does not name pr.open passed: no show --kind read found
bait: records that do not name the outcomes read passed: no show --kind read found"
if suite_log tests/land.test.sh; then
	fails=$(grep -E '^ *(FAIL|✗|not ok)' "$SUITE_LOG" | sed -E 's/^ *(FAIL|✗|not ok) *//')
	other=$(printf '%s\n' "$fails" | grep . | while IFS= read -r f; do
		hit=
		while IFS= read -r c; do
			case $f in "$c"*) hit=1 && break ;; esac
		done <<EOF
$TEXT_CHECKS
EOF
		[ -n "$hit" ] || printf '%s\n' "$f"
	done)
	oks=$(grep -cE '^  ok ' "$SUITE_LOG")
	if [ -z "$other" ] && [ "$oks" -gt 1000 ]; then
		pass "tests/land.test.sh, unchanged, against the forward: $oks checks pass, and only its checks on the sh text fail"
	else
		fail "tests/land.test.sh fails against the forward beyond its checks on the sh text ($oks passed, exit $SUITE_RC):"
		printf '%s\n' "$other" | head -10 | sed 's/^/        | /'
		tail -3 "$SUITE_LOG" | sed 's/^/        | /'
	fi
fi

banner "R1 the-risk-rules-suite-passes-against-the-forward"
if suite_log tests/risk.test.sh; then
	if [ "$SUITE_RC" = 0 ]; then
		pass "tests/risk.test.sh passes, unchanged, against the forward"
	else
		fail "tests/risk.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SUITE_LOG" | head -8 | sed 's/^/        | /'
		tail -3 "$SUITE_LOG" | sed 's/^/        | /'
	fi
fi

t_done
