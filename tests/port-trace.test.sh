#!/bin/sh
# tests/port-trace.test.sh — wave 2: every trace subcommand the writer's
# port left in sh, and the open-run registry, moved into the program
# (PRD-18, T-119; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM'S READERS PRINT THE SH READERS' LINES (port/R3).
#   `agentic-sdlc trace show`, `show --kind`, `summary --by`, `export
#   [--csv]`, `verify`, `dir`, `id --check`, `record [--settled]` and `blob`
#   take the sh subcommands' arguments and give their stdout, stderr and exit
#   status byte for byte, and leave the trace directory as the sh subcommand
#   left it, byte for byte — the exits included: 1 verify's verdict, 2 a
#   caller error, 3 a SCHEMA the reader cannot judge. THE REFERENCE is
#   `scripts/trace.sh` as it was before the port: `scripts/` at REF_COMMIT
#   (main when this suite was drafted, before T-119), extracted with git, the current
#   tree's vocabulary policy copied beside it so both sides read the same
#   tokens. The program is run directly, AGENTIC_SDLC_SCRIPT set as the
#   forward sets it. Each trace policy the cases read — a small one, and the
#   kit's own twin with its price table, as the reference had it — is named
#   by TRACE_CONFIG (an export's `priced_at`, the moment it was read, is the
#   one value written out), and a policy line that is no assignment is refused, the
#   policy-file parser's line and exit 78, its command never run.
#
# - THE OUTCOME RECORDER WRITES THE SH RECORDER'S EVENTS (port/R3).
#   `agentic-sdlc trace outcomes` reads the same git history and the same
#   trace, and writes the same `merge.outcome` lines, once each line's `ts`
#   and `id` are blanked; a second run writes nothing.
#
# - THE RUN VERBS KEEP THE REGISTRY AND THE STACKS (port/R3). `begin`,
#   `begin --detached`, `end`, `end --unregistered`, `stack`, `stack --all`,
#   `runs`, `current` and `id` give the same output shape and exit status,
#   and leave the same registry entries, run stacks and event lines, once
#   run ids are numbered in the order they first appear and timestamps,
#   event ids and process ids are masked.
#
# - A TRACE WRITTEN BY THE PREVIOUS RELEASE READS THE SAME (port/R3). A
#   trace written by PREV_TAG's trace.sh and PREV_TAG's program — built here
#   from the tag — with a run still open on a stack and a detached run still
#   registered: the program gives PREV_TAG's own `verify` verdict, and the
#   reference's lines for every reader, and closes both runs as the
#   reference does.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/trace.sh`
#   gives what the program run directly gives, on the readers' cases and the
#   run verbs, called by an absolute path and by a relative one; every reader
#   calls the program (tests/trace-program.test.sh's R21, in which only emit
#   did, is retired).
#
# - THE SH FILE IS THE FORWARD (port/R2). scripts/trace.sh is its data
#   tables — one-line literal assignments — and one forward line, which ends
#   in ruling 5's exec, with no function (the operator's ruling on T-119); the
#   inventory lists it `2 rust`, holds the tree, and its forward rule accepts
#   that shape and still names a function body. With no program a reader or
#   an explicit subcommand prints the install line and exits 127, while a
#   hook's begin or emit on an unconfigured trace stays the reference's
#   silent no-op, exit 0.
#
# - THE TRACE'S SUITES PASS AGAINST THE FORWARD (port/R1). The trace's
#   suites, the hooks' trace suite, the push guard's and the outcome
#   recorder's run, unchanged, with the program first on PATH, once the file
#   is the forward.
#
# ONE FIXTURE CHECKOUT, ONE TRACE PATH. A run stack's name is keyed on the
# checkout the trace script lives in, and the registry names it, so every
# case runs with the script at FX/scripts/trace.sh in one fixture
# repository: FX/scripts holds the reference's scripts/ for a reference run
# and the current tree's for a program or forward run, moved into place
# before each run. Every run reads and writes the one trace directory TD,
# made afresh from the case's fixture trace before each side runs, so a
# message naming a path names the same path on both sides. Nothing here
# reads or writes the kit's trace.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, every
# agent-harness marker unset but a case's own, no TRACE_* but the case's, a
# scratch agents policy and lens-slice policy, and git held below the scratch
# directory. The programs are built here, this tree's by tests/lib.sh's
# t_build_program and PREV_TAG's from the tag: no cargo, or a failed build,
# FAILS every case naming why — never a skip. REF_COMMIT and PREV_TAG must be
# reachable: a shallow clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-119's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-trace.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=0f5e259dba48284c640bcc2e7759bd80c6efb91e
PREV_TAG=v1.0.0
BASE_PATH=$PATH
TAB=$(printf '\t')
# A run id's shape and a UTC timestamp's, spelled without interval braces.
D='[0-9]'
X='[0-9a-f]'
RUN_RE="$D$D$D$D$D$D$D${D}T$D$D$D$D$D${D}Z-$D$D*-$X$X$X$X$X$X$X$X"
TS_RE="$D$D$D$D-$D$D-$D${D}T$D$D:$D$D:$D${D}Z"
NL='
'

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
# RUN_PATH — the PATH a run takes: this tree's program first, unless a banner
# names PREV_TAG's.
RUN_PATH=$WITHPROG_PATH

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# hermetic <cmd…> — the command with this suite's environment: the program
# first on PATH, every agent-harness marker and TRACE_* unset, the scratch
# policies named, git never looking above the scratch directory. A case's own
# variables follow, through env, after it.
hermetic() {
	# shellcheck disable=SC2086
	env $(for _hm in $T_AGENT_MARKERS; do printf -- '-u %s ' "$_hm"; done) \
		-u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET -u TRACE_CONFIG -u TRACE_MODEL \
		-u TRACE_HARNESS -u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE -u AGENTS_CONFIG \
		-u LENS_SLICE_CONFIG -u GIT_DIR -u GIT_WORK_TREE -u AGENTS_TIER_QUIET \
		PATH="$RUN_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$CONF" TRACE_DIR="$TD" AGENTS_CONFIG="$AGCONF" LENS_SLICE_CONFIG="$LENS" "$@"
}

# --- the references: trace.sh before the port, and the previous release ----------
banner "Extract trace.sh as it was before the port, and build the previous release"
REFS="$SCRATCH/scripts.ref"
CURS="$SCRATCH/scripts.cur"
PREVS="$SCRATCH/scripts.prev"
mkdir -p "$SCRATCH/x.ref" "$SCRATCH/x.prev"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts VERSION | tar -x -C "$SCRATCH/x.ref"; then
	mv "$SCRATCH/x.ref/scripts" "$REFS"
	cp "$ROOT/scripts/vocab.config.sh" "$REFS/vocab.config.sh"
	pass "scripts/ at $REF_COMMIT, with this tree's vocabulary policy"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
	mkdir -p "$REFS"
fi
[ -f "$REFS/trace.sh" ] && ! grep -q 'exec agentic-sdlc' "$REFS/trace.sh" &&
	grep -q '^trace_show()' "$REFS/trace.sh" &&
	pass "the reference trace.sh is an sh body" || fail "no sh body for trace.sh at REF_COMMIT"
cp -R "$ROOT/scripts" "$CURS"
cp "$ROOT/scripts/vocab.config.sh" "$CURS/vocab.config.sh"

PREVBIN=/nonexistent/agentic-sdlc
PREV_SRC="$SCRATCH/prev-src"
if git -C "$ROOT" cat-file -e "$PREV_TAG^{commit}" 2>/dev/null && mkdir -p "$PREV_SRC" &&
	git -C "$ROOT" archive "$PREV_TAG" | tar -x -C "$PREV_SRC"; then
	cp -R "$PREV_SRC/scripts" "$PREVS"
	pass "the tree at $PREV_TAG, the previous release"
	# build.rs lists the kit's files with git, so the tree is made a repository.
	git -C "$PREV_SRC" init -q 2>/dev/null
	if CARGO_TARGET_DIR="$SCRATCH/prev-target" cargo build --release --quiet --bin agentic-sdlc \
		--manifest-path "$PREV_SRC/Cargo.toml" >"$SCRATCH/prev-build.log" 2>&1 &&
		[ -x "$SCRATCH/prev-target/release/agentic-sdlc" ]; then
		PREVBIN="$SCRATCH/prev-target/release/agentic-sdlc"
		pass "built $PREV_TAG's program"
	else
		fail "$PREV_TAG's program did not build: $(tail -5 "$SCRATCH/prev-build.log" | tr '\n' ' ')"
	fi
else
	fail "PREV_TAG $PREV_TAG is not in this clone — fetch the full history and the tags (fetch-depth: 0)"
	mkdir -p "$PREVS"
fi
PREVDIR="$SCRATCH/prevbin"
mkdir -p "$PREVDIR"
ln -s "$PREVBIN" "$PREVDIR/agentic-sdlc"
PREV_PATH="$PREVDIR:$NOPROG_PATH"
[ -f "$PREVS/trace.sh" ] && grep -q '^trace_show()' "$PREVS/trace.sh" &&
	pass "$PREV_TAG's trace.sh is an sh body" || fail "no sh body for trace.sh at $PREV_TAG"

# --- the policies -------------------------------------------------------------------
# The trace policy: numbered types and factory ids, a fix window, two priced
# models and a price table dated long ago, so a priced read advises. Every
# value is a literal, so a sourcing reader and a parsing one read the same.
CONF="$SCRATCH/trace-policy.sh"
cat >"$CONF" <<'EOF'
# The suite's trace policy. Last checked: 2026-01-05
TRACE_NUMBERED_TYPES='ticket pr prd'
TRACE_FACTORY_IDS='ticket=T prd=PRD'
TRACE_PRICES_STALE_DAYS='30'
TRACE_FIX_WINDOW_DAYS='30'
TRACE_PRICE_CLAUDE_OPUS_5_5='4,20,5,0.20'
TRACE_PRICE_CLAUDE_SONNET_5_5='3,15,3.75,0.30'
EOF
# The kit's own twin, price table and all, as the reference had it.
KITCONF="$SCRATCH/trace-kit-policy.sh"
cp "$REFS/trace.kit.config.sh" "$KITCONF" 2>/dev/null || : >"$KITCONF"
AGCONF="$SCRATCH/agents-policy.sh"
cp "$REFS/agents.kit.config.sh" "$AGCONF" 2>/dev/null || : >"$AGCONF"
# The review areas: security and simplicity read src/, test-hygiene tests/,
# pattern docs/; api-crud and reuse-dry read paths no landing touches.
LENS="$SCRATCH/lens-slice-policy.sh"
printf '%s\n' "LENS_SLICE_RULES='security ^src/" 'api-crud ^api/' 'pattern ^docs/' 'simplicity ^src/' 'reuse-dry ^none/' "test-hygiene ^tests/'" >"$LENS"
# The shipped trace policy beside the script, the same on both sides: the
# cases that name no TRACE_CONFIG find it there.
for _d in "$REFS" "$CURS"; do
	printf '%s\n' "# The fixture's shipped trace policy." "TRACE_DIR=''" "TRACE_NUMBERED_TYPES='pr'" "TRACE_FACTORY_IDS=''" >"$_d/trace.config.sh"
done

# --- the fixture checkout ------------------------------------------------------------
t_repo
FX=$REPO
TD="$SCRATCH/trace"
printf '%s\n' /scripts/ >>"$FX/.git/info/exclude"
cp "$SCRATCH/x.ref/VERSION" "$FX/VERSION" 2>/dev/null || printf 'shared-layer: 0.0.0\n' >"$FX/VERSION"
TODAY=$(date -u +%Y-%m-%d)
NOW="${TODAY}T00:00:01Z"
# put <path> <lines…> / land <message> [<body>] — the outcome recorder's
# fixture idiom: write a file, commit the tree, print the sha.
put() {
	_pu=$1
	shift
	mkdir -p "$(dirname "$FX/$_pu")"
	printf '%s\n' "$@" >"$FX/$_pu"
}
land() {
	git -C "$FX" add -A
	if [ $# -gt 1 ]; then git -C "$FX" commit -q -m "$1" -m "$2"; else git -C "$FX" commit -q -m "$1"; fi
	git -C "$FX" rev-parse HEAD
}
put src/a.sh a1 a2 a3
L101=$(land 'feat: one, long ago')
put tests/t.sh t1 t2
L102=$(land 'test: two, long ago')
put docs/d.md d1 d2
L103=$(land 'docs: three, long ago')
put src/b.sh b1 b2 b3
L201=$(land 'feat: b')
put src/b.sh b1 B2 b3
L202=$(land 'fix: b2 was wrong')
put tests/u.sh u1 u2
L203=$(land 'feat: u')
put tests/u.sh u2
L204=$(land 'revert: drop u1')
put src/c.sh c1
L205=$(land 'feat: c')
put .factory/items/T-301/ticket.md '---' 'id: T-301' 'qa:' '  outcome: fail' 'links:' '  pr: "#205"' '---' '' 'A ticket whose QA failed.'
put .factory/items/T-302/ticket.md '---' 'id: T-302' 'qa:' '  outcome: fail' 'links:' '  pr: "elsewhere"' '---'
put .factory/items/bad\ name/ticket.md '---' 'qa:' '  outcome: fail' '---'
land 'chore: the factory' >/dev/null
git -C "$FX" worktree add -q "$SCRATCH/wt" -b side 2>/dev/null
WT="$SCRATCH/wt"
t_repo
FOREIGN=$REPO
OUTSIDE="$SCRATCH/outside"
mkdir -p "$OUTSIDE"
# key <toplevel> — the name a run stack is keyed on: git's hash of the path.
key() { printf '%s' "$1" | git hash-object --stdin; }
FXKEY=$(key "$FX")
WTKEY=$(key "$WT")

# FX/scripts holds one side's scripts at a time; use_scripts moves them in.
SCRIPTS_IN=
use_scripts() {
	[ "$SCRIPTS_IN" = "$1" ] && return 0
	[ -z "$SCRIPTS_IN" ] || mv "$FX/scripts" "$SCRATCH/scripts.$SCRIPTS_IN"
	mv "$SCRATCH/scripts.$1" "$FX/scripts"
	SCRIPTS_IN=$1
}
SCRIPT="$FX/scripts/trace.sh"

# --- the fixture traces ---------------------------------------------------------------
TRACES="$SCRATCH/traces"
mkdir -p "$TRACES"
RA=20261101T090000Z-100-0000aaaa
RB=20261102T090000Z-101-0000bbbb
RO=20261101T080000Z-102-0000cccc
RE=20261101T080500Z-103-0000dddd
RL=20261101T081000Z-104-0000eeee
RG=20261101T081500Z-105-0000ffff
EV_N=0
# ev <trace> <ts> <kind> <envelope after kind, from its comma, or nothing> [<data body>]
ev() {
	EV_N=$((EV_N + 1))
	mkdir -p "$TRACES/$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-%d-0000abcd","kind":"%s"%s,"data":{%s}}\n' \
		"$2" "$(printf '%s' "$2" | tr -d ':-')" "$EV_N" "$3" "$4" "${5:-}" >>"$TRACES/$1/events/${2%%T*}.jsonl"
}
# clean <trace> — the readers' trace: two runs, spawns priced and unpriced, a
# note naming a subject only in its data, findings, verdicts, landings long ago
# and inside the fix window, a blob.
BLOB_BODY="$SCRATCH/blob-body"
printf 'a payload\nover two lines\n' >"$BLOB_BODY"
BLOB_HASH=$(git hash-object --stdin <"$BLOB_BODY")
clean() {
	mkdir -p "$TRACES/$1"
	printf '1\n' >"$TRACES/$1/SCHEMA"
	mkdir -p "$TRACES/$1/blobs/$(printf '%s' "$BLOB_HASH" | cut -c1-2)"
	cp "$BLOB_BODY" "$TRACES/$1/blobs/$(printf '%s' "$BLOB_HASH" | cut -c1-2)/$BLOB_HASH"
	ev "$1" 2026-11-01T09:00:00Z run.start ",\"skill\":\"implement\",\"subject\":\"ticket:T-07\",\"session\":\"s1\",\"run\":\"$RA\",\"tier\":\"implementer\",\"domain\":\"code\",\"harness\":\"claude-code\",\"model\":\"claude-opus-5-5\"" '"kit":"1.0.0"'
	ev "$1" 2026-11-01T09:01:00Z spawn ",\"skill\":\"implement\",\"subject\":\"ticket:T-07\",\"session\":\"s1\",\"run\":\"$RA\",\"tier\":\"reviewer\",\"domain\":\"code\",\"model\":\"claude-sonnet-5-5\",\"outcome\":\"dispatched\",\"reason\":\"a review\",\"tok_in\":1000,\"tok_out\":200,\"tok_cache_w\":50,\"tok_cache_r\":3000" '"tools":"Read,Grep"'
	ev "$1" 2026-11-01T09:02:00Z tdd.cycle ",\"subject\":\"ticket:T-07\",\"session\":\"s1\",\"run\":\"$RA\",\"outcome\":\"red\""
	ev "$1" 2026-11-01T09:03:00Z note ",\"subject\":\"ticket:#12\",\"related\":\"pr:#101 ticket:T-07\",\"outcome\":\"remark\",\"reason\":\"a note with a subject in its data\"" '"subject":"pr:#999","kind":"merge.land"'
	ev "$1" 2026-11-01T09:04:00Z spawn ",\"skill\":\"retro\",\"session\":\"s2\",\"tier\":\"mechanical\",\"model\":\"mystery-model\",\"outcome\":\"in-session\",\"tok_in\":10,\"tok_out\":5"
	ev "$1" 2026-11-01T09:05:00Z session.usage ",\"session\":\"s1\",\"model\":\"claude-opus-5-5\",\"outcome\":\"ok\",\"tok_in\":20000,\"tok_out\":4000,\"tok_cache_w\":100,\"tok_cache_r\":90000"
	ev "$1" 2026-11-01T09:06:00Z merge.land ",\"subject\":\"pr:#101\",\"outcome\":\"landed\",\"reason\":\"fixture\"" "\"merge_sha\":\"$L101\""
	ev "$1" 2026-11-01T09:07:00Z merge.land ",\"subject\":\"pr:#102\",\"outcome\":\"landed\",\"reason\":\"fixture\"" "\"merge_sha\":\"$L102\""
	ev "$1" 2026-11-01T09:08:00Z merge.land ",\"subject\":\"pr:#103\",\"outcome\":\"landed\",\"reason\":\"fixture\"" "\"merge_sha\":\"$L103\""
	ev "$1" 2026-11-02T09:00:00Z run.start ",\"skill\":\"review-pr\",\"subject\":\"pr:#101\",\"session\":\"s1\",\"run\":\"$RB\",\"parent\":\"$RA\",\"tier\":\"reviewer\""
	ev "$1" 2026-11-02T09:01:00Z finding.raise ",\"subject\":\"pr:#101\",\"session\":\"s1\",\"run\":\"$RB\",\"parent\":\"$RA\",\"outcome\":\"raised\"" '"id":"M-1","severity":"medium","agent":"pattern","where":"src/a.sh:1","posted":"yes"'
	ev "$1" 2026-11-02T09:02:00Z finding.raise ",\"subject\":\"pr:#101\",\"session\":\"s1\",\"run\":\"$RB\",\"parent\":\"$RA\",\"outcome\":\"raised\"" '"id":"L-2","severity":"low","agent":"test-hygiene","where":"tests/t.sh:2","posted":"yes"'
	ev "$1" 2026-11-02T09:03:00Z finding.triage ",\"subject\":\"pr:#101\",\"outcome\":\"accepted\"" '"id":"M-1","source":"local"'
	ev "$1" 2026-11-02T09:04:00Z finding.triage ",\"subject\":\"pr:#101\",\"outcome\":\"rejected\"" '"id":"L-2","source":"local"'
	ev "$1" 2026-11-02T09:05:00Z review.verdict ",\"subject\":\"pr:#101\",\"run\":\"$RB\",\"parent\":\"$RA\",\"outcome\":\"pass\"" '"axis":"1","lenses":"6","roster":"6"'
	ev "$1" 2026-11-02T09:06:00Z run.end ",\"skill\":\"review-pr\",\"run\":\"$RB\",\"parent\":\"$RA\",\"outcome\":\"ok\""
	ev "$1" 2026-11-02T09:07:00Z note ",\"subject\":\"pr:#101\",\"outcome\":\"payload\",\"blob\":\"$BLOB_HASH\""
	ev "$1" 2026-11-02T09:08:00Z run.end ",\"skill\":\"implement\",\"run\":\"$RA\",\"outcome\":\"ok\""
	for _cl in 201:"$L201" 202:"$L202" 203:"$L203" 204:"$L204" 205:"$L205"; do
		ev "$1" "$NOW" merge.land ",\"subject\":\"pr:#${_cl%%:*}\",\"outcome\":\"landed\",\"reason\":\"fixture\"" "\"merge_sha\":\"${_cl#*:}\""
	done
	ev "$1" "$NOW" finding.raise ",\"subject\":\"pr:#201\",\"outcome\":\"raised\"" '"id":"H-1","severity":"high","agent":"security","where":"src/b.sh:2","posted":"yes"'
	ev "$1" "$NOW" finding.triage ",\"subject\":\"pr:#201\",\"outcome\":\"rejected\"" '"id":"H-1","source":"local"'
}
clean clean
# damaged — the clean trace and five lines verify refuses: no JSON, an unknown
# kind, an outcome its kind does not declare, a raise with no id, a bad subject.
cp -R "$TRACES/clean" "$TRACES/damaged"
printf 'not a line of json\n' >>"$TRACES/damaged/events/2026-11-02.jsonl"
ev damaged 2026-11-02T10:00:00Z no.such.kind ",\"outcome\":\"x\""
ev damaged 2026-11-02T10:01:00Z pr.open ",\"subject\":\"pr:#7\",\"outcome\":\"sideways\""
ev damaged 2026-11-02T10:02:00Z finding.raise ",\"subject\":\"pr:#7\",\"outcome\":\"raised\"" '"severity":"low"'
ev damaged 2026-11-02T10:03:00Z note ",\"subject\":\"pr:007\",\"outcome\":\"remark\""
# schema3 — the clean trace, its SCHEMA naming a version no reader here reads,
# the reference (which reads 1) and the program (1 and 2, T-150) alike.
cp -R "$TRACES/clean" "$TRACES/schema3"
printf '3\n' >"$TRACES/schema3/SCHEMA"
# legacy — the clean trace with no SCHEMA file; bare — a directory and no events.
cp -R "$TRACES/clean" "$TRACES/legacy"
rm "$TRACES/legacy/SCHEMA"
mkdir -p "$TRACES/bare"
# runs — the run verbs' trace: R0 began before the registry and never ended,
# RE began and ended, RL is on the linked worktree's stack, RG is registered.
mkdir -p "$TRACES/runs/runs" "$TRACES/runs/current"
printf '1\n' >"$TRACES/runs/SCHEMA"
ev runs 2026-11-01T08:00:00Z run.start ",\"skill\":\"implement\",\"run\":\"$RO\",\"parent\":\"$RA\""
ev runs 2026-11-01T08:05:00Z run.start ",\"skill\":\"tdd\",\"run\":\"$RE\""
ev runs 2026-11-01T08:06:00Z run.end ",\"run\":\"$RE\",\"outcome\":\"ok\""
ev runs 2026-11-01T08:10:00Z run.start ",\"skill\":\"implement\",\"run\":\"$RL\""
ev runs 2026-11-01T08:15:00Z run.start ",\"skill\":\"dispatch\",\"run\":\"$RG\""
printf '%s\n' "$RL" >"$TRACES/runs/current/$WTKEY.runs"
printf '%s\n' "run=$RG" parent= session= "checkout=$FX" opened=detached pid=1 host=elsewhere.invalid started=2026-11-01T08:15:00Z >"$TRACES/runs/runs/$RG"

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# fresh_trace <fixture|-> — TD made afresh: a copy of the fixture, or absent.
fresh_trace() {
	rm -rf "$TD"
	[ "$1" = - ] || cp -R "$TRACES/$1" "$TD"
}

# snap <dir> — every path under it, sorted, and each file's bytes: the state a
# run leaves, for comparison.
snap() {
	if [ ! -d "$1" ]; then
		echo '(no directory)'
		return 0
	fi
	(cd "$1" && find . -print | LC_ALL=C sort | while IFS= read -r _sn_p; do
		if [ -f "$_sn_p" ]; then
			printf '== %s\n' "$_sn_p"
			cat "$_sn_p"
		else
			printf '== %s/\n' "$_sn_p"
		fi
	done)
}

# blank_events — each event line's ts and id written out, the two values that
# differ on every write.
blank_events() { sed 's/"ts":"[^"]*"/"ts":"TS"/; s/"id":"[^"]*"/"id":"ID"/'; }

# where <name> — a case's working directory.
where() {
	case $1 in
	fx) printf '%s\n' "$FX" ;;
	wt) printf '%s\n' "$WT" ;;
	out) printf '%s\n' "$OUTSIDE" ;;
	esac
}

# run_to <prefix> <cwd name> <env tokens|-> <cmd…> — run it with stdin from
# RUN_IN (or /dev/null), its streams kept byte for byte in <prefix>.out and
# <prefix>.err and its status in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	_rt_cwd=$(where "$2")
	_rt_env=$3
	shift 3
	[ "$_rt_env" = - ] && _rt_env=
	# shellcheck disable=SC2086 # the case's env tokens, split on purpose
	(cd "$_rt_cwd" && hermetic $_rt_env "$@") <"${RUN_IN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# The three ways to run a subcommand, each in the case's cwd with its env:
# ref — the reference trace.sh in FX/scripts; prog — the program directly, as
# the forward runs it, the current tree in FX/scripts; fwd — the current
# tree's trace.sh, as callers run it.
ref() {
	_rf_p=$1 _rf_c=$2 _rf_e=$3
	shift 3
	use_scripts ref
	run_to "$_rf_p" "$_rf_c" "$_rf_e" sh "$SCRIPT" "$@"
}
prog() {
	_pg_p=$1 _pg_c=$2 _pg_e=$3
	shift 3
	use_scripts cur
	run_to "$_pg_p" "$_pg_c" "$_pg_e" env AGENTIC_SDLC_SCRIPT="$SCRIPT" "$BIN" trace "$@"
}
fwd() {
	_fw_p=$1 _fw_c=$2 _fw_e=$3
	shift 3
	use_scripts cur
	run_to "$_fw_p" "$_fw_c" "$_fw_e" sh "$SCRIPT" "$@"
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -14; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr, status
# and trace.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" &&
		cmp -s "$1.tree" "$2.tree"
}

# differ <label> <a-name> <a> <b-name> <b> — the failure message for two runs.
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in out err; do
		cmp -s "$3.$_df_s" "$5.$_df_s" && continue
		echo "        $2 std$_df_s:"
		show "$3.$_df_s"
		echo "        $4 std$_df_s:"
		show "$5.$_df_s"
	done
	if ! cmp -s "$3.tree" "$5.tree"; then
		echo "        the trace each left differs:"
		diff "$3.tree" "$5.tree" | head -14 | sed 's/^/        | /'
	fi
}

# CASES — the readers' cases, one per line:
# <label><TAB><fixture|-><TAB><stdin file|-><TAB><cwd><TAB><env tokens|-><TAB><tree raw|ev><TAB><args…, TAB-separated>.
# An env token is VAR=value with no space in the value; `ev` compares the
# trace each side left with every event's ts and id blanked, `raw` as it is.
CASES="$SCRATCH/cases"
: >"$CASES"
case_add() {
	{
		printf '%s\t%s\t%s\t%s\t%s\t%s' "$1" "$2" "$3" "$4" "$5" "$6"
		shift 6
		for _ca_a in "$@"; do printf '\t%s' "$_ca_a"; done
		printf '\n'
	} >>"$CASES"
}

# --- the readers' cases -----------------------------------------------------------------
for f in clean damaged schema3 legacy; do
	case_add "show pr:#101 on the $f trace" "$f" - fx - raw show 'pr:#101'
	case_add "show --kind merge.land on the $f trace" "$f" - fx - raw show --kind merge.land
	case_add "summary on the $f trace" "$f" - fx - raw summary
	case_add "export on the $f trace" "$f" - fx - raw export
	case_add "export --csv on the $f trace" "$f" - fx - raw export --csv
	case_add "verify on the $f trace" "$f" - fx - raw verify
	case_add "record on the $f trace" "$f" - fx - raw record
	case_add "record --settled on the $f trace" "$f" - fx - raw record --settled
done
case_add "show a ticket by its factory id" clean - fx - raw show ticket:T-07
case_add "show a ticket by its number" clean - fx - raw show 'ticket:#12'
case_add "show a run: its events and its children's two ends" clean - fx - raw show "run:$RA"
case_add "show a session" clean - fx - raw show session:s1
case_add "show a subject with --kind" clean - fx - raw show 'pr:#101' --kind finding.raise
case_add "show a subject with --since" clean - fx - raw show 'pr:#101' --since 2026-11-02
case_add "show a subject with --since and --kind" clean - fx - raw show 'pr:#101' --since 2026-11-02 --kind run.end
case_add "show --kind with --since" clean - fx - raw show --kind merge.land --since "$TODAY"
case_add "show a subject nothing names" clean - fx - raw show 'pr:#4040'
case_add "show a subject only a data key names" clean - fx - raw show 'pr:#999'
case_add "show with no argument" clean - fx - raw show
case_add "show a malformed subject" clean - fx - raw show 'not a subject'
case_add "show a numbered type spelled another way" clean - fx - raw show pr:007
case_add "show an unknown kind" clean - fx - raw show --kind no.such
case_add "show --since with no date" clean - fx - raw show 'pr:#101' --since
case_add "show --since a date that is no date" clean - fx - raw show 'pr:#101' --since 2026-13
case_add "show --since alone" clean - fx - raw show --since 2026-11-01
case_add "show with an extra argument" clean - fx - raw show 'pr:#101' extra
for by in kind skill model session tier domain; do
	case_add "summary --by $by" clean - fx - raw summary --by "$by"
done
case_add "summary --since" clean - fx - raw summary --since 2026-11-02
case_add "summary --by model --since" clean - fx - raw summary --by model --since 2026-11-02
case_add "summary --by an axis that is none" clean - fx - raw summary --by colour
case_add "summary --by with no axis" clean - fx - raw summary --by
case_add "summary with an unknown argument" clean - fx - raw summary --csv
case_add "summary --by model, the kit's own price table" clean - fx "TRACE_CONFIG=$KITCONF" raw summary --by model
case_add "summary, the stale-price advice silenced" clean - fx TRACE_QUIET=1 raw summary --by model
case_add "export --since" clean - fx - raw export --since 2026-11-02
case_add "export --csv --since" clean - fx - raw export --csv --since 2026-11-02
case_add "export --csv, the kit's own price table" clean - fx "TRACE_CONFIG=$KITCONF" raw export --csv
case_add "export with an unknown argument" clean - fx - raw export --json
case_add "export --since a date that is no date" clean - fx - raw export --since yesterday
case_add "verify --since" clean - fx - raw verify --since 2026-11-02
case_add "verify --since, the damaged day left out" damaged - fx - raw verify --since "$TODAY"
case_add "verify with an unknown argument" clean - fx - raw verify --fix
case_add "verify, PATH only the program and the system directories" damaged - fx "PATH=$PROGDIR:/usr/bin:/bin" raw verify
case_add "verify a bare trace directory" bare - fx - raw verify
case_add "verify a trace directory that is absent" - - fx - raw verify
case_add "summary of a bare trace directory" bare - fx - raw summary
case_add "export of a trace directory that is absent" - - fx - raw export --csv
case_add "dir, an absolute directory" clean - fx - raw dir
case_add "dir, a relative directory, from the checkout" clean - fx TRACE_DIR=.trace-rel raw dir
case_add "dir, a relative directory, from a linked worktree" clean - wt TRACE_DIR=.trace-rel raw dir
case_add "dir, a relative directory, from outside any checkout" clean - out TRACE_DIR=.trace-rel raw dir
case_add "dir, with no TRACE_CONFIG: the policy beside the script" clean - fx TRACE_CONFIG= raw dir
case_add "show, with no TRACE_CONFIG: the policy beside the script" clean - fx TRACE_CONFIG= raw show ticket:T-07
case_add "dir, a TRACE_CONFIG that does not exist" clean - fx "TRACE_CONFIG=$SCRATCH/no-such-policy.sh" raw dir
case_add "id --check, a minted id" clean - fx - raw id --check "$RA"
case_add "id --check, a short random part" clean - fx - raw id --check 20261101T090000Z-100-0000aaa
case_add "id --check, upper-case hex" clean - fx - raw id --check 20261101T090000Z-100-0000AAAA
case_add "id --check, an empty id" clean - fx - raw id --check ''
case_add "id --check with no id" clean - fx - raw id --check
case_add "id with an unknown argument" clean - fx - raw id --mint
case_add "id --check with an extra argument" clean - fx - raw id --check "$RA" extra
case_add "record from outside any checkout" clean - out - raw record
case_add "record with an unknown argument" clean - fx - raw record --all
case_add "record --settled with an extra argument" clean - fx - raw record --settled --settled
case_add "record, a fix window that is no number" clean - fx "TRACE_CONFIG=$KITCONF" raw record
case_add "blob a file" clean - fx - raw blob "$BLOB_BODY"
case_add "blob standard input" clean "$BLOB_BODY" fx - raw blob -
case_add "blob a file already stored" clean - fx - raw blob "$BLOB_BODY"
case_add "blob a file into a trace directory that is absent" - - fx - raw blob "$BLOB_BODY"
case_add "blob an empty file" clean /dev/null fx - raw blob -
case_add "blob a file that does not exist" clean - fx - raw blob "$SCRATCH/no-such-file"
case_add "blob with no argument" clean - fx - raw blob
case_add "blob with two arguments" clean - fx - raw blob "$BLOB_BODY" "$BLOB_BODY"
case_add "outcomes: reverted, fixed and qa-failed written" clean - fx - ev outcomes
case_add "outcomes on a trace that already holds them" outcomes - fx - ev outcomes
case_add "outcomes from outside any checkout" clean - out - ev outcomes
case_add "outcomes with an argument" clean - fx - ev outcomes --dry-run
for sub in 'show pr:#101' summary export verify record 'record --settled' outcomes dir runs current 'stack .' 'blob -'; do
	# shellcheck disable=SC2086 # the subcommand and its argument, split on purpose
	case_add "$sub, unconfigured" clean - fx TRACE_DIR= raw $sub
	# shellcheck disable=SC2086
	case_add "$sub, unconfigured and quiet" clean - fx 'TRACE_DIR= TRACE_QUIET=1' raw $sub
done
case_add "no subcommand" clean - fx - raw
case_add "an unknown subcommand" clean - fx - raw frobnicate
case_add "emit, the writer, still the program's" clean - fx - ev emit kind=note subject=pr:#101 outcome=remark reason=after

# replay <runner-a> <name-a> <runner-b> <name-b> [<label filter>] — run every
# case through both runners, each on a fresh trace, and compare; the count in
# REPLAYED. <filter> keeps the cases whose label holds it.
replay() {
	_rp_a=$1 _rp_an=$2 _rp_b=$3 _rp_bn=$4 _rp_only=${5:-}
	REPLAYED=0
	_rp_n=0
	while IFS= read -r _rp_line; do
		_rp_n=$((_rp_n + 1))
		_rp_label=${_rp_line%%"$TAB"*}
		_rp_rest=${_rp_line#*"$TAB"}
		case $_rp_label in *"$_rp_only"*) ;; *) continue ;; esac
		_rp_fix=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		_rp_in=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		_rp_cwd=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		_rp_env=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		_rp_mask=${_rp_rest%%"$TAB"*}
		case $_rp_rest in *"$TAB"*) _rp_args=${_rp_rest#*"$TAB"} ;; *) _rp_args= ;; esac
		[ "$_rp_in" = - ] && _rp_in=/dev/null
		_rp_oldifs=$IFS
		IFS=$TAB
		set -f
		# shellcheck disable=SC2086
		set -- $_rp_args
		set +f
		IFS=$_rp_oldifs
		# An empty argument cannot survive the split: `''` in the table is one.
		_rp_argv=
		for _rp_x in "$@"; do
			[ "$_rp_x" = "''" ] && _rp_x=
			_rp_argv="$_rp_argv$(printf '%s' "$_rp_x" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/") "
		done
		eval "set -- $_rp_argv"
		for _rp_side in a b; do
			eval "_rp_run=\$_rp_$_rp_side"
			_rp_p="$SCRATCH/case$_rp_n.$_rp_side"
			fresh_trace "$_rp_fix"
			RUN_IN=$_rp_in "$_rp_run" "$_rp_p" "$_rp_cwd" "$_rp_env" "$@"
			# An export's priced_at is the moment it was read: written out.
			sed "s#,$TS_RE,/#,PRICED_AT,/#" "$_rp_p.out" >"$_rp_p.out.n" && mv "$_rp_p.out.n" "$_rp_p.out"
			# The program reads schema 2 too (T-150) and its refusal must say so:
			# the reference's, which names 1 alone, is rewritten to that.
			if [ "$_rp_run" = ref ]; then
				sed 's/ and this script reads 1 — / and this script reads 1 and 2 — /' "$_rp_p.err" >"$_rp_p.err.n" && mv "$_rp_p.err.n" "$_rp_p.err"
			fi
			if [ "$_rp_mask" = ev ]; then snap "$TD" | blank_events >"$_rp_p.tree"; else snap "$TD" >"$_rp_p.tree"; fi
		done
		if same_run "$SCRATCH/case$_rp_n.a" "$SCRATCH/case$_rp_n.b"; then
			pass "$_rp_label (status $(cat "$SCRATCH/case$_rp_n.a.status"))"
		else
			differ "$_rp_label" "$_rp_an" "$SCRATCH/case$_rp_n.a" "$_rp_bn" "$SCRATCH/case$_rp_n.b"
		fi
		REPLAYED=$((REPLAYED + 1))
	done <"$CASES"
}

# --- the fixture's sanity: the reference's own verdicts -----------------------------
banner "The fixture traces read as they should under the reference"
# The outcomes fixture: the clean trace after the reference's outcome recorder.
fresh_trace clean
ref "$SCRATCH/mk-outcomes" fx - outcomes
cp -R "$TD" "$TRACES/outcomes"
[ "$(cat "$SCRATCH/mk-outcomes.status")" = 0 ] &&
	[ "$(cat "$TRACES/outcomes/events/"*.jsonl | grep -c '"kind":"merge.outcome"')" = 3 ] &&
	pass "the reference's outcome recorder writes three outcomes on the clean trace" ||
	fail "the reference's outcome recorder did not write three outcomes: $(cat "$SCRATCH/mk-outcomes.err")"
for want in clean:0 damaged:1 schema3:3 legacy:0 runs:0 outcomes:0; do
	fresh_trace "${want%%:*}"
	ref "$SCRATCH/sanity" fx - verify
	[ "$(cat "$SCRATCH/sanity.status")" = "${want#*:}" ] &&
		pass "the reference's verify on the ${want%%:*} trace exits ${want#*:}" ||
		fail "the reference's verify on the ${want%%:*} trace exits $(cat "$SCRATCH/sanity.status"), not ${want#*:}: $(head -3 "$SCRATCH/sanity.err")"
done
fresh_trace clean
ref "$SCRATCH/sanity" fx - record
grep -q '^security: landings ' "$SCRATCH/sanity.out" && pass "the reference's record counts the security area's landings" ||
	fail "the reference's record printed no security row: $(head -3 "$SCRATCH/sanity.out") $(head -3 "$SCRATCH/sanity.err")"

# --- R3 ------------------------------------------------------------------------------
banner "R3 the-programs-trace-readers-print-the-sh-readers-lines-and-statuses"
replay ref "the sh reader" prog "the program"
[ "$REPLAYED" -ge 130 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED reader cases replayed"
# Exit 3 is the program's own answer, not only the reference's.
for sub in verify export 'export --csv' 'record --settled'; do
	fresh_trace schema3
	# shellcheck disable=SC2086
	prog "$SCRATCH/s3" fx - $sub
	[ "$(cat "$SCRATCH/s3.status")" = 3 ] && [ ! -s "$SCRATCH/s3.out" ] &&
		pass "the program's $sub on a SCHEMA it cannot judge: exit 3, nothing on stdout" ||
		fail "the program's $sub on SCHEMA 3 exits $(cat "$SCRATCH/s3.status"), not 3 with nothing on stdout"
done
fresh_trace damaged
prog "$SCRATCH/v1" fx - verify
[ "$(cat "$SCRATCH/v1.status")" = 1 ] && pass "the program's verify on the damaged trace: exit 1, the verdict" ||
	fail "the program's verify on the damaged trace exits $(cat "$SCRATCH/v1.status"), not 1"

banner "R3 the-program-reads-the-trace-policy-through-the-policy-parser"
BADPOL="$SCRATCH/trace-policy-runs.sh"
printf '%s\n' "TRACE_NUMBERED_TYPES='pr'" "touch $SCRATCH/the-policy-ran" >"$BADPOL"
want="x $BADPOL:2: not a comment, a blank or an assignment — a policy file is read, never run"
for sub in dir verify 'show pr:#101' summary runs; do
	fresh_trace clean
	rm -f "$SCRATCH/the-policy-ran"
	# shellcheck disable=SC2086
	prog "$SCRATCH/pp" fx "TRACE_CONFIG=$BADPOL" $sub
	if [ "$(cat "$SCRATCH/pp.status")" = 78 ] && [ ! -s "$SCRATCH/pp.out" ] &&
		[ "$(cat "$SCRATCH/pp.err")" = "$want" ] && [ ! -e "$SCRATCH/the-policy-ran" ]; then
		pass "$sub: a policy line that runs a command is refused, the parser's one line, exit 78, never run"
	else
		fail "$sub with a policy that runs a command: expected exit 78, nothing on stdout and the one line '$want' (got exit $(cat "$SCRATCH/pp.status"))"
		show "$SCRATCH/pp.err"
		[ -e "$SCRATCH/the-policy-ran" ] && echo "        and the policy's command ran"
	fi
done

# --- the run verbs -------------------------------------------------------------------
# A scenario is a list of steps run through one runner on one fresh trace;
# each step's stdout, stderr and status go to the side's log, and its stdout
# is left in ST_OUT for the next step to name a run by. After the last step
# the log gets the trace the scenario left. mask then numbers every run id
# in the order it first appears and writes out timestamps, event ids and
# process ids, so two sides that did the same thing read the same.
ST_RUNNER=
ST_LOG=
ST_N=0
st() {
	_st_label=$1 _st_cwd=$2 _st_env=$3
	shift 3
	ST_N=$((ST_N + 1))
	"$ST_RUNNER" "$SCRATCH/st" "$_st_cwd" "$_st_env" "$@"
	{
		printf '## %s\n' "$_st_label"
		cat "$SCRATCH/st.out"
		printf -- '-- stderr\n'
		cat "$SCRATCH/st.err"
		printf -- '-- status %s\n' "$(cat "$SCRATCH/st.status")"
	} >>"$ST_LOG"
	ST_OUT=$(cat "$SCRATCH/st.out")
	ST_FIRST=${ST_OUT%%"$NL"*}
}
mask() {
	blank_events | awk -v run="$RUN_RE" -v ts="$TS_RE" '
	{
		out = ""
		line = $0
		while (match(line, run)) {
			id = substr(line, RSTART, RLENGTH)
			if (!(id in seen)) seen[id] = "RUN" (++n)
			out = out substr(line, 1, RSTART - 1) seen[id]
			line = substr(line, RSTART + RLENGTH)
		}
		line = out line
		gsub(ts, "TS", line)
		sub(/^pid=[0-9]+$/, "pid=PID", line)
		print line
	}'
}

# scenario <name> <runner> <fixture|-> — run the scenario's steps on a fresh
# trace through the runner; its masked log in $SCRATCH/sc.<name>.<runner>.
scenario() {
	ST_RUNNER=$2
	ST_LOG="$SCRATCH/sc.$1.$2.raw"
	: >"$ST_LOG"
	fresh_trace "$3"
	"sc_$1"
	{
		printf '## the trace left\n'
		snap "$TD"
	} >>"$ST_LOG"
	mask <"$ST_LOG" >"$SCRATCH/sc.$1.$2"
}

# compare_scenario <name> <runner-a> <name-a> <runner-b> <name-b> <fixture|-> <label>
compare_scenario() {
	scenario "$1" "$2" "$6"
	scenario "$1" "$4" "$6"
	if cmp -s "$SCRATCH/sc.$1.$2" "$SCRATCH/sc.$1.$4"; then
		pass "$7: $(grep -c '^## ' "$SCRATCH/sc.$1.$2") steps, the same lines, statuses and trace"
	else
		fail "$7: $3 and $5 differ"
		diff "$SCRATCH/sc.$1.$2" "$SCRATCH/sc.$1.$4" | head -24 | sed 's/^/        | /'
	fi
}

# Nesting on one session's stack, read back every way, closed in order.
sc_nest() {
	E="TRACE_SESSION=sess-a"
	st "begin the outer run" fx "$E" begin implement subject=ticket:T-07 tier=implementer
	R1=$ST_FIRST
	st "current, one run" fx "$E" current
	st "begin a nested run" fx "$E TRACE_MODEL=claude-opus-5-5 TRACE_HARNESS=claude-code" begin tdd
	R2=$ST_FIRST
	st "current, the run and its parent" fx "$E" current
	st "stack of the checkout, this session" fx - stack "$FX" session=sess-a
	st "stack of the checkout, no session" fx - stack "$FX"
	st "stack --all of the checkout" fx - stack "$FX" --all
	st "stack --all of the linked worktree" fx - stack "$WT" --all
	st "runs" fx - runs
	st "runs, the nested run" fx - runs "$R2"
	st "runs, a run with no entry" fx - runs 20261101T090000Z-1-00000000
	st "runs, no run id" fx - runs not-an-id
	st "runs, two ids" fx - runs "$R1" "$R2"
	st "an emit inside the nested run" fx "$E" emit kind=note subject=pr:#101 outcome=remark reason=inside
	st "end the outer run first" fx "$E" end "$R1"
	st "a bare end" fx "$E" end
	st "end an empty run id" fx "$E" end ''
	st "end a run id that is no token" fx "$E" end 'a/b'
	st "end, another session" fx TRACE_SESSION=sess-b end "$R2"
	st "end the nested run" fx "$E" end "$R2" outcome=ok reason=green
	st "end the outer run, setting a kind" fx "$E" end "$R1" kind=note
	st "end the outer run" fx "$E" end "$R1" outcome=stopped reason=done
	st "end it again" fx "$E" end "$R1"
	st "runs, none open" fx - runs
	st "current, none open" fx "$E" current
}

# Detached runs: registered, on no stack, ended from anywhere.
sc_detached() {
	st "begin --detached" fx - begin --detached dispatch subject=pr:#101
	R1=$ST_FIRST
	st "runs, the detached run, its caller gone" fx - runs "$R1"
	st "current, the run named by TRACE_RUN" fx "TRACE_RUN=$R1" current
	st "current, TRACE_RUN set empty" fx TRACE_RUN= current
	st "current, TRACE_RUN and TRACE_PARENT" fx "TRACE_RUN=$R1 TRACE_PARENT=$RA" current
	st "begin a stack run" fx TRACE_SESSION=s9 begin implement
	R2=$ST_FIRST
	st "begin --detached inside it" fx TRACE_SESSION=s9 begin --detached review-pr
	R3=$ST_FIRST
	st "an emit naming the detached run takes its parent" fx "TRACE_RUN=$R3" emit kind=note subject=pr:#101 outcome=remark
	st "runs, three open" fx - runs
	st "end the detached run from the linked worktree" wt - end "$R3" outcome=ok
	st "end the first detached run, another session" fx TRACE_SESSION=other end "$R1" outcome=ok
	st "end the stack run" fx TRACE_SESSION=s9 end "$R2" outcome=ok
	st "begin --detached, unconfigured: an id and nothing written" fx TRACE_DIR= begin --detached dispatch
	st "begin, unconfigured: nothing printed" fx TRACE_DIR= begin implement
	st "id mints one" fx - id
	st "id, unconfigured" fx TRACE_DIR= id
	st "runs, none open" fx - runs
}

# A caller alive while its detached run is read: one live shell runs both
# begin and runs, so the entry's process is still there when runs reads it.
sc_alive() {
	case $ST_RUNNER in
	prog) _al_cmd="env AGENTIC_SDLC_SCRIPT=$SCRIPT $BIN trace" ;;
	*) _al_cmd="sh $SCRIPT" ;;
	esac
	# shellcheck disable=SC2016
	_al_real=$ST_RUNNER
	ST_RUNNER=raw
	st "begin --detached and runs, from one live shell" fx - sh -c "$_al_cmd begin --detached dispatch && $_al_cmd runs"
	ST_RUNNER=$_al_real
	R1=$ST_FIRST
	st "runs, the caller gone" fx - runs "$R1"
	st "end it" fx - end "$R1"
}
# raw — a step's command run as given, the scripts of the runner it stands in
# for already in place.
raw() {
	_rw_p=$1 _rw_c=$2 _rw_e=$3
	shift 3
	case $_al_real in ref) use_scripts ref ;; *) use_scripts cur ;; esac
	run_to "$_rw_p" "$_rw_c" "$_rw_e" "$@"
}

# The refusals: begin and end own kind, run, parent and data.kit.
sc_refusals() {
	st "begin with no skill" fx - begin
	st "begin a skill that is an option" fx - begin --verbose
	st "begin a skill that is an assignment" fx - begin skill=x
	st "begin setting kind" fx - begin implement kind=note
	st "begin setting run" fx - begin implement "run=$RA"
	st "begin setting parent" fx - begin implement "parent=$RA"
	st "begin setting data.kit" fx - begin implement data.kit=9
	st "begin setting skill" fx - begin implement skill=other
	st "begin a malformed subject" fx - begin implement subject=ticket:T-1
	st "begin an unknown field" fx - begin implement colour=red
	st "begin --detached with no skill" fx - begin --detached
	st "begin, a model that is no plain id" fx 'TRACE_MODEL=a&b' begin implement
	R1=$ST_FIRST
	st "end it" fx - end "$R1"
	st "begin with a session in its arguments" fx - begin implement session=sess-z
	R2=$ST_FIRST
	st "current reads that session's stack" fx TRACE_SESSION=sess-z current
	st "end it, naming the session" fx - end "$R2" session=sess-z
	st "end with no run open" fx - end "$RA"
	st "end --unregistered with no run" fx - end --unregistered
	st "stack with no directory" fx - stack
	st "stack a directory spelled as an option" fx - stack -x
	st "stack a directory spelled as a session" fx - stack session=a
	st "stack, a session that is no token" fx - stack "$FX" session=a/b
	st "stack, an unknown argument" fx - stack "$FX" --top
	st "stack, three arguments" fx - stack "$FX" --all extra
	st "stack of a directory in no checkout" fx - stack "$OUTSIDE"
	st "stack of another repository" fx - stack "$FOREIGN"
	st "stack of the checkout's git directory" fx - stack "$FX/.git"
	st "current with an argument" fx - current now
}

# The pointer file names the session a bare caller belongs to.
sc_pointer() {
	mkdir -p "$TD/current"
	printf 'sess-p\n' >"$TD/current/$FXKEY"
	st "begin, the session from the pointer" fx - begin implement
	R1=$ST_FIRST
	st "current, the pointer's session" fx - current
	st "stack, the pointer's session" fx - stack "$FX" session=sess-p
	st "current, TRACE_SESSION set empty: the per-toplevel stack" fx TRACE_SESSION= current
	st "end, the pointer's session" fx - end "$R1"
	printf 'a b\n' >"$TD/current/$FXKEY"
	st "begin, a pointer no show could match" fx - begin implement
	R2=$ST_FIRST
	st "end it" fx - end "$R2"
	chmod 000 "$TD/current/$FXKEY.runs" 2>/dev/null
	st "current, a stack that cannot be read" fx TRACE_SESSION= current
	st "stack, a stack that cannot be read" fx - stack "$FX"
	chmod 600 "$TD/current/$FXKEY.runs" 2>/dev/null
}

# end --unregistered: a run begun before the registry, and every run it refuses.
sc_unregistered() {
	st "end --unregistered with no reason" fx - end --unregistered "$RO"
	st "end --unregistered setting an outcome" fx - end --unregistered "$RO" outcome=ok reason=x
	st "end --unregistered, no run id" fx - end --unregistered not-an-id reason=x
	st "end --unregistered, a registered run" fx - end --unregistered "$RG" reason=x
	st "end --unregistered, an ended run" fx - end --unregistered "$RE" reason=x
	st "end --unregistered, a run on a live worktree's stack" fx - end --unregistered "$RL" reason=x
	st "end --unregistered, a run no run.start names" fx - end --unregistered 20261101T000000Z-9-00000000 reason=x
	st "runs, a detached entry from another host" fx - runs
	st "runs, its fields" fx - runs "$RG"
	st "stack of the linked worktree" fx - stack "$WT"
	st "end --unregistered, the run begun before the registry" fx - end --unregistered "$RO" reason=its-checkout-is-gone
	st "end --unregistered, it again" fx - end --unregistered "$RO" reason=again
	st "end --unregistered, unconfigured" fx TRACE_DIR= end --unregistered "$RO" reason=x
	st "end the registered run by name" fx - end "$RG" outcome=stopped
	st "show the run begun before the registry" fx - show "run:$RO"
}

banner "R3 the-programs-run-verbs-keep-the-sh-registry-and-stacks"
compare_scenario nest ref "the sh trace" prog "the program" - "a nested run on a session's stack"
compare_scenario detached ref "the sh trace" prog "the program" - "detached runs"
compare_scenario alive ref "the sh trace" prog "the program" - "a detached run whose caller is alive"
compare_scenario refusals ref "the sh trace" prog "the program" clean "begin, end, stack and current refusing"
compare_scenario pointer ref "the sh trace" prog "the program" - "the pointer file's session"
compare_scenario unregistered ref "the sh trace" prog "the program" runs "end --unregistered and the registry"

# --- the previous release ---------------------------------------------------------------
banner "R3 a-trace-written-by-the-previous-release-reads-the-same"
# Written by PREV_TAG's trace.sh and program, from FX: two runs nested and
# ended, a detached run left registered, a run left open on a stack, a blob,
# an outcome recorded.
fresh_trace -
RUN_PATH=$PREV_PATH
pwr() {
	_pw_env=$1
	shift
	use_scripts prev
	run_to "$SCRATCH/pw" fx "$_pw_env" sh "$SCRIPT" "$@"
	[ "$(cat "$SCRATCH/pw.status")" = 0 ] || PREV_BAD="$PREV_BAD|$* exited $(cat "$SCRATCH/pw.status"): $(head -2 "$SCRATCH/pw.err" | tr '\n' ' ')"
	PW_OUT=$(sed -n '1p' "$SCRATCH/pw.out")
}
PREV_BAD=
E=TRACE_SESSION=sess-prev
pwr "$E" begin implement subject=ticket:T-07 tier=implementer model=claude-opus-5-5
P1=$PW_OUT
pwr "$E" begin review-pr subject=pr:#101
P2=$PW_OUT
pwr "$E" emit kind=finding.raise subject=pr:#101 outcome=raised data.id=M-1 data.severity=medium data.agent=pattern data.where=src/a.sh:1
pwr "$E" emit kind=review.verdict subject=pr:#101 outcome=pass data.axis=1 data.lenses=6 data.roster=6
pwr "$E" emit kind=spawn subject=ticket:T-07 tier=reviewer model=claude-sonnet-5-5 outcome=dispatched tok_in=100 tok_out=20
pwr "$E" end "$P2" outcome=ok
pwr - begin --detached dispatch subject=pr:#102
P3=$PW_OUT
pwr "$E" emit kind=note subject=pr:#101 outcome=payload --blob "$BLOB_BODY"
pwr "$E" emit kind=merge.land subject=pr:#202 outcome=landed data.merge_sha="$L202"
pwr "$E" emit kind=merge.land subject=pr:#201 outcome=landed data.merge_sha="$L201"
pwr - outcomes
[ -z "$PREV_BAD" ] && [ -n "$P1" ] && [ -n "$P3" ] &&
	pass "$PREV_TAG wrote the trace: runs begun and ended, a detached run and a run left open, a blob, an outcome" ||
	fail "$PREV_TAG did not write its trace: ${PREV_BAD:-no run id printed}"
cp -R "$TD" "$TRACES/prev" 2>/dev/null || mkdir -p "$TRACES/prev"
# PREV_TAG's own verdict on what it wrote.
pwr - verify
PREV_VERDICT=$(cat "$SCRATCH/pw.status")
RUN_PATH=$WITHPROG_PATH
fresh_trace prev
prog "$SCRATCH/pv" fx - verify
[ "$(cat "$SCRATCH/pv.status")" = "$PREV_VERDICT" ] && [ "$PREV_VERDICT" = 0 ] &&
	pass "the program's verify gives $PREV_TAG's own verdict on its trace (exit $PREV_VERDICT)" ||
	fail "the program's verify exits $(cat "$SCRATCH/pv.status") on $PREV_TAG's trace, and $PREV_TAG's own verify $PREV_VERDICT"
: >"$CASES"
for sub in verify 'show ticket:T-07' "show run:$P1" 'show --kind merge.outcome' summary 'summary --by model' export 'export --csv' record 'record --settled' runs "runs $P3"; do
	# shellcheck disable=SC2086
	case_add "$sub on $PREV_TAG's trace" prev - fx - raw $sub
done
case_add "current on $PREV_TAG's trace: its open run" prev - fx "$E" raw current
case_add "stack of the checkout on $PREV_TAG's trace" prev - fx - raw stack "$FX" session=sess-prev
case_add "stack --all on $PREV_TAG's trace" prev - fx - raw stack "$FX" --all
case_add "end the detached run $PREV_TAG registered" prev - fx - ev end "$P3" outcome=ok
case_add "end the stack run $PREV_TAG left open" prev - fx "$E" ev end "$P1" outcome=ok
case_add "end --unregistered refuses $PREV_TAG's registered run" prev - fx - ev end --unregistered "$P3" reason=x
case_add "outcomes again on $PREV_TAG's trace: nothing to write" prev - fx - ev outcomes
case_add "blob the payload $PREV_TAG stored" prev - fx - raw blob "$BLOB_BODY"
replay ref "the sh trace" prog "the program"
[ "$REPLAYED" -ge 20 ] && pass "$REPLAYED cases replayed on $PREV_TAG's trace" || fail "only $REPLAYED cases replayed on $PREV_TAG's trace"

# --- the forward --------------------------------------------------------------------------
banner "R3 the-forward-gives-what-the-program-gives"
: >"$CASES"
case_add "show pr:#101" clean - fx - raw show 'pr:#101'
case_add "show --kind merge.land --since" clean - fx - raw show --kind merge.land --since 2026-11-02
case_add "summary --by model" clean - fx - raw summary --by model
case_add "export --csv" clean - fx - raw export --csv
case_add "verify, the damaged trace" damaged - fx - raw verify
case_add "verify, SCHEMA 3" schema3 - fx - raw verify
case_add "export, SCHEMA 3" schema3 - fx - raw export
case_add "record" clean - fx - raw record
case_add "record --settled" clean - fx - raw record --settled
case_add "dir, relative" clean - wt TRACE_DIR=.trace-rel raw dir
case_add "id --check" clean - fx - raw id --check "$RA"
case_add "blob standard input" clean "$BLOB_BODY" fx - raw blob -
case_add "outcomes" clean - fx - ev outcomes
case_add "runs on the previous release's trace" prev - fx - raw runs
case_add "a caller error" clean - fx - raw show
case_add "unconfigured" clean - fx TRACE_DIR= raw summary
replay prog "the program" fwd "the forward"
compare_scenario nest prog "the program" fwd "the forward" - "the forward: a nested run on a session's stack"
compare_scenario detached prog "the program" fwd "the forward" - "the forward: detached runs"
compare_scenario alive prog "the program" fwd "the forward" - "the forward: a detached run whose caller is alive"
compare_scenario unregistered prog "the program" fwd "the forward" runs "the forward: end --unregistered"
# Called as skills call it: `sh scripts/trace.sh`, relative, from the checkout.
rel() {
	_rl_p=$1 _rl_c=$2 _rl_e=$3
	shift 3
	use_scripts cur
	run_to "$_rl_p" "$_rl_c" "$_rl_e" sh scripts/trace.sh "$@"
}
relprog() {
	_rp2_p=$1 _rp2_c=$2 _rp2_e=$3
	shift 3
	use_scripts cur
	run_to "$_rp2_p" "$_rp2_c" "$_rp2_e" env AGENTIC_SDLC_SCRIPT=scripts/trace.sh "$BIN" trace "$@"
}
: >"$CASES"
case_add "relative: dir" clean - fx TRACE_DIR=.trace-rel raw dir
case_add "relative: show" clean - fx - raw show ticket:T-07
case_add "relative: record" clean - fx - raw record
case_add "relative: stack" clean - fx - raw stack .
replay relprog "the program" rel "the forward, called relatively"
compare_scenario nest relprog "the program" rel "the forward, called relatively" - "the forward, called relatively: a nested run"

# Every reader goes through the program now: tests/trace-program.test.sh's
# R21, in which only emit called it, is the arrangement this port retires.
CALLS="$SCRATCH/calls"
mkdir -p "$SCRATCH/shimbin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' "$CALLS" "$BIN" >"$SCRATCH/shimbin/agentic-sdlc"
chmod +x "$SCRATCH/shimbin/agentic-sdlc"
for sub in dir 'show pr:#101' summary verify runs; do
	: >"$CALLS"
	fresh_trace clean
	RUN_PATH="$SCRATCH/shimbin:$NOPROG_PATH"
	# shellcheck disable=SC2086
	fwd "$SCRATCH/shim" fx - $sub
	RUN_PATH=$WITHPROG_PATH
	grep -qx "trace $sub" "$CALLS" && pass "trace.sh $sub calls agentic-sdlc trace $sub" ||
		fail "trace.sh $sub did not call the program as 'trace $sub': $(tr '\n' '|' <"$CALLS")"
done

# --- R2 ------------------------------------------------------------------------------
# The forward's install note and its exec, as port.md ruling 5 spells them.
INSTALL_NOTE="x trace: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
FORWARD_EXEC='AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc trace "$@"'

# is_forward <file> — 0 when the file is the shebang, comments, blanks, the
# trace's data tables and one forward line (the operator's ruling on T-119):
# every code line but the last a one-line assignment of a literal —
# single-quoted, or a bare word with no expansion — which runs nothing; no
# function; and the last code line the forward, which prints the install note
# and exits 127 and ends in ruling 5's exec. Comments may follow it.
is_forward() {
	_if_f=$1
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	_if_last=$(printf '%s\n' "$_if_code" | tail -1)
	case $_if_last in *"$FORWARD_EXEC") ;; *) return 1 ;; esac
	case $_if_last in *"echo \"$INSTALL_NOTE\" >&2"*) ;; *) return 1 ;; esac
	case $_if_last in *'exit 127'*) ;; *) return 1 ;; esac
	printf '%s\n' "$_if_code" | grep -Eq '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)' && return 1
	printf '%s\n' "$_if_code" | sed '$d' | grep -Ev "^[A-Z_][A-Z0-9_]*=('[^']*'|[A-Za-z0-9_.:/-]*)\$" | grep -q . && return 1
	return 0
}

banner "R2 trace-sh-is-the-forward-and-its-sh-body-is-gone"
if is_forward "$ROOT/scripts/trace.sh"; then
	pass "scripts/trace.sh is the forward: its data tables and one forward line, no function"
else
	fail "scripts/trace.sh is not the forward — its sh body is still there ($(grep -c '^[a-z_]*()' "$ROOT/scripts/trace.sh") functions)"
fi
# absent <label> <env tokens> <args…> — run the tree's trace.sh with no
# program on PATH, into $SCRATCH/absent.*; ref_absent the same through the
# reference.
absent_run() {
	_ab_p=$1 _ab_e=$2
	shift 2
	[ "$_ab_e" = - ] && _ab_e=
	fresh_trace clean
	# shellcheck disable=SC2086
	(cd "$FX" && env -u TRACE_QUIET -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT PATH="$NOPROG_PATH" HOME="$HOMEDIR" \
		AGENTIC_SDLC_FEED=off TRACE_DIR="$TD" TRACE_CONFIG="$CONF" AGENTS_CONFIG="$AGCONF" GIT_CEILING_DIRECTORIES="$SCRATCH" \
		$_ab_e sh "$SCRIPT" "$@") </dev/null >"$_ab_p.out" 2>"$_ab_p.err"
	echo $? >"$_ab_p.status"
	snap "$TD" >"$_ab_p.tree"
}
# With no program, a reader and an explicit subcommand print the install note
# and exit 127, configured or not, writing nothing.
for c in '-|dir' '-|show pr:#101' '-|verify' '-|summary' '-|runs' '-|begin implement' '-|emit kind=note outcome=x' \
	'TRACE_DIR=|show pr:#101' 'TRACE_DIR=|verify'; do
	use_scripts cur
	# shellcheck disable=SC2086
	absent_run "$SCRATCH/absent" "${c%%|*}" ${c#*|}
	if [ "$(cat "$SCRATCH/absent.status")" = 127 ] && [ ! -s "$SCRATCH/absent.out" ] &&
		[ "$(cat "$SCRATCH/absent.err")" = "$INSTALL_NOTE" ] && [ "$(cat "$SCRATCH/absent.tree")" = "$(snap "$TRACES/clean")" ]; then
		pass "trace.sh ${c#*|} with no program (${c%%|*}): the one install line, exit 127, nothing written"
	else
		fail "trace.sh ${c#*|} with no program (${c%%|*}): expected exit 127, the one line '$INSTALL_NOTE' and the trace untouched (got exit $(cat "$SCRATCH/absent.status"))"
		sed 's/^/        | /' "$SCRATCH/absent.err" | head -3
	fi
done
# A hook's call on an unconfigured trace stays the no-op it was with no
# program: begin and emit exit 0, print nothing on stdout, and say on stderr
# what the reference said — nothing at all when TRACE_QUIET=1.
for c in 'TRACE_DIR=|begin implement' 'TRACE_DIR=|emit kind=note outcome=x' \
	'TRACE_DIR= TRACE_QUIET=1|begin implement' 'TRACE_DIR= TRACE_QUIET=1|emit kind=note outcome=x'; do
	use_scripts ref
	# shellcheck disable=SC2086
	absent_run "$SCRATCH/absent-ref" "${c%%|*}" ${c#*|}
	use_scripts cur
	# shellcheck disable=SC2086
	absent_run "$SCRATCH/absent" "${c%%|*}" ${c#*|}
	_ab_quiet=1
	case ${c%%|*} in *TRACE_QUIET=1*) [ -s "$SCRATCH/absent.err" ] && _ab_quiet=0 ;; esac
	if [ "$(cat "$SCRATCH/absent.status")" = 0 ] && [ ! -s "$SCRATCH/absent.out" ] && [ "$_ab_quiet" = 1 ] &&
		same_run "$SCRATCH/absent-ref" "$SCRATCH/absent"; then
		pass "trace.sh ${c#*|} with no program (${c%%|*}): exit 0, the reference's silence, nothing written"
	else
		differ "trace.sh ${c#*|} with no program (${c%%|*}), expected exit 0 and no stdout" "the sh trace" "$SCRATCH/absent-ref" "the forward" "$SCRATCH/absent"
	fi
done

banner "R2 the-inventory-lists-trace-sh-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
grep -qx 'scripts/trace.sh 2 rust' "$INV" && pass "the inventory lists scripts/trace.sh wave 2 rust" ||
	fail "the inventory does not list scripts/trace.sh as '2 rust': $(grep '^scripts/trace.sh ' "$INV")"
grep -qx 'scripts/trace.kit.sh 6 sh' "$INV" && cmp -s "$ROOT/scripts/trace.kit.sh" "$REFS/trace.kit.sh" &&
	pass "the kit wrapper stays sh, wave 6, unchanged from the reference" ||
	fail "scripts/trace.kit.sh is no longer the reference's, listed '6 sh' — its port is wave 6's, not this one's"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi
# The inventory's forward rule takes the trace's shape — its tables kept above
# one forward line — and still names an sh body: a fixture root holding only
# this tree's scripts/trace.sh, listed `2 rust`, then the same file with a
# function put back above its forward line.
INVFX="$SCRATCH/invfx"
inv_fixture() {
	rm -rf "$INVFX"
	mkdir -p "$INVFX/scripts"
	git -C "$INVFX" init -q -b main
	cp "$1" "$INVFX/scripts/trace.sh"
	printf '# a fixture inventory\n\nscripts/trace.sh 2 rust\n' >"$INVFX/scripts/port-inventory.kit.txt"
	git -C "$INVFX" add -A
}
inv_fixture "$ROOT/scripts/trace.sh"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$INVFX" 2>&1); then
	pass "the inventory's forward rule accepts trace.sh's shape: its tables and one forward line"
else
	fail "the inventory's forward rule does not accept this tree's trace.sh as a forward:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -4
fi
awk 'f == 0 && /exec agentic-sdlc trace/ { print "trace_dir() { :; }"; f = 1 } { print }' "$ROOT/scripts/trace.sh" >"$SCRATCH/trace-with-body.sh"
inv_fixture "$SCRATCH/trace-with-body.sh"
out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$INVFX" 2>&1)
st=$?
[ "$st" = 1 ] && printf '%s\n' "$out" | grep -qx 'sh-body: scripts/trace.sh' &&
	pass "and it still names a trace.sh with a function body above its forward line: sh-body, exit 1" ||
	fail "a trace.sh with a function body put back was not named sh-body (exit $st): $(printf '%s' "$out" | head -3 | tr '\n' '|')"

# --- R1 ------------------------------------------------------------------------------
banner "R1 the-trace-suites-pass-against-the-forward"
# tests/trace-program.test.sh is not among them: its R21, in which every
# subcommand but emit stayed sh, is retired by the operator's ruling on T-119,
# and the forward banner above holds the readers calling the program instead.
for s in trace trace-hooks trace-skills trace-prices outcome-recorder push-trace-guard; do
	if ! is_forward "$ROOT/scripts/trace.sh"; then
		fail "tests/$s.test.sh: scripts/trace.sh is not yet the forward, so the suite judges the sh body, not the program"
		continue
	fi
	if env PATH="$WITHPROG_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/$s.test.sh" >"$SCRATCH/suite-$s.log" 2>&1; then
		pass "tests/$s.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$s.test.sh fails against the forward:"
		grep -E '^ *(FAIL|not ok)' "$SCRATCH/suite-$s.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$s.log" | sed 's/^/        | /'
	fi
done

t_done
