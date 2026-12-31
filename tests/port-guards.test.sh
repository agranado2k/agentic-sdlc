#!/bin/sh
# tests/port-guards.test.sh — wave 1's last port: the acceptance guard, the
# TDD pairing guard, its CI caller and the behavior-delta lister, moved into
# the program (PRD-18, T-118; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH TOOLS' LINES (port/R3). `agentic-sdlc
#   acceptance-guard`, `agentic-sdlc tdd-pairing-guard`, `agentic-sdlc
#   tdd-pairing-guard-ci` and `agentic-sdlc behavior-delta` take the sh tools'
#   arguments and environment and give their stdout, stderr and exit status
#   byte for byte. THE REFERENCE is each sh tool as it was before the port:
#   `scripts/` at REF_COMMIT (main, T-115 and T-194 landed, before T-118),
#   extracted with git into a scratch directory.
#
#   Each tool finds its helpers, its guards policy and the repository that
#   owns it from where ITS FILE lives, so each side runs from a fixture
#   repository of its own: two copies of one repository — the same commits,
#   the same ids — one holding the reference's `scripts/`, the other this
#   tree's, untracked beside the three policy files the fixture commits (the
#   guards policy, this tree's vocabulary policy and risk policy). The
#   program is run directly, AGENTIC_SDLC_SCRIPT naming the tool's file in
#   its copy, as the forward sets it. Each copy's own path is written `REPO`
#   in both streams before they are compared.
#
#   The fixture's branches are the bases and heads: held, approved, owed and
#   exempt tickets, every fail-closed cause the acceptance guard names, paired
#   and unpaired ranges, the list-only exemption and each way out of it, a
#   policy the branch loosened, a CI event payload with and without the
#   exemption label, and refactor commits that touch contract artifacts. Every
#   guards policy the fixture holds is comments, blanks and plain
#   assignments: one that runs a command is the policy-file parser's to
#   refuse (docs/specs/port.md, ruling 8), not this replay's.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/<tool>.sh`
#   gives what the program run directly gives, on the same cases.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `rust`, closes wave 1 and holds the tree;
#   the guards library stays sh, wave 4, for the lens slicer; the ticket's
#   fragment names each moved file, and the self-host suite reports each one
#   `unreleased:`.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each tool's own suite, the
#   guards demo, and the suites of the tools' remaining sh callers run,
#   unchanged, with the program first on PATH, once the four files are the
#   forward — so it is the program those suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no
# POLICY_BASE, GUARDS_CONFIG, BASE_SHA, HEAD_SHA or GITHUB_EVENT_PATH but the
# case's own, and git held below the scratch directory. The program is built
# here, from this tree, by tests/lib.sh's t_build_program: no cargo, or a
# failed build, FAILS every case naming why — never a skip. REF_COMMIT must be
# reachable: a shallow clone fails the reference banner, naming why. node must
# be on PATH: the CI caller's reference reads the event payload with it, and
# with none the label cases fail naming why.
#
# One banner per acceptance test, each named on T-118's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-guards.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=78833f3d3b028ee8c69f8a22e7441cfbedefb211
TOOLS="acceptance-guard tdd-pairing-guard tdd-pairing-guard-ci behavior-delta"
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

# hermetic <cmd…> — the command with this suite's environment: the program
# first on PATH, git never looking above the scratch directory, and only the
# case's own POLICY_BASE, GUARDS_CONFIG, TDD_PAIRING_GUARD_QUIET, BASE_SHA,
# HEAD_SHA and GITHUB_EVENT_PATH (CASE_PB, CASE_GC, CASE_QUIET, CASE_BASE,
# CASE_HEAD, CASE_EVENT).
hermetic() {
	[ -z "${CASE_PB:-}" ] || set -- POLICY_BASE="$CASE_PB" "$@"
	[ -z "${CASE_GC:-}" ] || set -- GUARDS_CONFIG="$CASE_GC" "$@"
	[ -z "${CASE_QUIET:-}" ] || set -- TDD_PAIRING_GUARD_QUIET="$CASE_QUIET" "$@"
	[ -z "${CASE_BASE:-}" ] || set -- BASE_SHA="$CASE_BASE" "$@"
	[ -z "${CASE_HEAD:-}" ] || set -- HEAD_SHA="$CASE_HEAD" "$@"
	[ -z "${CASE_EVENT:-}" ] || set -- GITHUB_EVENT_PATH="$CASE_EVENT" "$@"
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE -u GUARDS_CONFIG \
		-u TDD_PAIRING_GUARD_QUIET -u BASE_SHA -u HEAD_SHA -u GITHUB_EVENT_PATH \
		-u GIT_DIR -u GIT_WORK_TREE -u GITHUB_ACTIONS \
		PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh tools before the port --------------------------------
banner "Extract the sh tools as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	pass "scripts/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for t in $TOOLS; do
	[ -f "$REF/scripts/$t.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$t.sh" &&
		pass "the reference $t.sh is an sh body" || fail "no sh body for $t.sh at REF_COMMIT"
done
if command -v node >/dev/null 2>&1; then
	pass "node is on PATH, so the CI caller's reference reads the event payload"
else
	fail "node is not on PATH: the CI caller's reference cannot read an event payload's labels, so the label cases cannot be judged"
fi

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# ================================================================================
# The fixture: one repository, its branches the bases and heads
# ================================================================================
FX="$SCRATCH/fx"
mkdir -p "$FX"
git -C "$FX" init -q -b main
git -C "$FX" config user.name "Port Fixture"
git -C "$FX" config user.email "fixture@example.invalid"
git -C "$FX" config commit.gpgsign false
git -C "$FX" config core.hooksPath .git/no-such-hooks
fcommit() { git -C "$FX" add -A && git -C "$FX" commit -q --allow-empty -m "$1"; }
fsha() { git -C "$FX" rev-parse "$1"; }
fwrite() {
	mkdir -p "$(dirname "$FX/$1")"
	printf '%s' "$2" >"$FX/$1"
}
# on_branch <new> <from> <subject> <cmd…> — a branch off <from> with one
# commit, the command run in the fixture.
on_branch() {
	_ob_new=$1
	_ob_from=$2
	_ob_subj=$3
	shift 3
	git -C "$FX" checkout -q -b "$_ob_new" "$_ob_from"
	(cd "$FX" && "$@")
	fcommit "$_ob_subj"
}
# then_commit <subject> <cmd…> — one more commit on the branch checked out.
then_commit() {
	_tc_subj=$1
	shift
	(cd "$FX" && "$@")
	fcommit "$_tc_subj"
}

# ticket <id> <stage> <created|-> <approval commit|-|raw:<text>> <body> — a
# factory ticket file's text. `-` writes no created: or no tests: record;
# `raw:` writes the record lines as given.
ticket() {
	printf -- '---\nid: %s\ntype: ticket\ntitle: SECRET-TITLE do not print me\nstage: %s\n' "$1" "$2"
	[ "$3" = - ] || printf 'created: %s\n' "$3"
	case $4 in
	-) ;;
	raw:*) printf '%s\n' "${4#raw:}" ;;
	*) printf 'tests:\n  commit: "%s"\n  by: "SECRET-BY"\n  at: 2026-11-02\n' "$4" ;;
	esac
	printf -- '---\n\n# %s · SECRET-HEADING\n\n%s\n' "$1" "$5"
}
tk() { fwrite ".factory/items/$1/ticket.md" "$(ticket "$@")"; }

GUARDS_MAIN="# The fixture's guards policy: plain assignments only.
GUARD_SOURCE_RE='^src/'
GUARD_SOURCE_EXCLUDE_RE='^src/generated/'
GUARD_TEST_RE='^tests/'
GUARD_LIST_FILE='src/tools.sh'
GUARD_LIST_VAR='TOOLS'
GUARD_LIST_ENTRY_RE='^docs/[a-z]+\\.md\$'
BEHAVIOR_DELTA_SURFACES='API|^api/
Schema migrations|^db/migrations/|\\.sql\$
Executable specs|^features/'
BEHAVIOR_DELTA_FEATURE_RE='^features/'
"
OWED='Covers: report/R1, report/R2
Test-tier: report/R1 suite
Test-tier: report/R2 manual'
STAMP90='Covers: report/R3, report/R4
Test-tier: report/R3 suite
Test-tier: report/R4 manual
Accept-test: report/R3 tests/report.test.sh::totals by area
Accept-test: report/R3 tests/report.test.sh::empty window prints zero'
STAMP88='Covers: report/R5
Test-tier: report/R5 suite
Accept-test: report/R5 tests/other.test.sh::other case'

fwrite scripts/guards.config.sh "$GUARDS_MAIN"
cp "$ROOT/scripts/vocab.config.sh" "$FX/scripts/vocab.config.sh"
cp "$ROOT/scripts/risk.config.sh" "$FX/scripts/risk.config.sh"
fwrite .factory/project.yaml 'id: fixture
acceptance_tests_since: 2026-11-01
'
fwrite src/a.c 'int a;
'
fwrite src/tools.sh 'TOOLS="docs/one.md"
OTHER=1
'
fwrite tests/a.test 'test a
'
fwrite api/x.json '{"x": 1}
'
fwrite api/old.json '{"old": 1}
'
fwrite features/f.feature 'Feature: f
'
fwrite features/g.feature 'Feature: g
'
fwrite docs/one.md 'one
'
tk T-91 ready 2026-11-05 - "$OWED"
tk T-92 ready 2026-10-01 - "$OWED"
tk T-93 ready 2026-11-05 - 'Covers: report/R1
Test-tier: report/R1 manual'
tk T-94 ready 2026-11-05 - 'No stamp lines here.'
tk T-95 ready someday - "$OWED"
tk T-86 ready - - "$OWED"
fwrite .factory/items/T-96/ticket.md "$(ticket T-96 ready 2026-11-05 - "$OWED" | sed 's/$/\r/')"
tk T-98 ready 2026-11-05 - 'Covers: report/R1
Covers: report/R2
Test-tier: report/R1 suite'
tk T-99 ready 2026-11-05 - 'Covers: report/R1
Test-tier: report/R1 quantum'
tk T-85 ready 2026-11-05 - 'Covers: report/R1
Test-tier: report/R2 suite'
fcommit "chore: a factory project"
ROOTC=$(fsha HEAD)

# The approval commit: off main, never on it, holding both approved files.
git -C "$FX" checkout -q -b tests-approved
fwrite tests/report.test.sh 'test "totals by area"
test "empty window prints zero"
'
fwrite tests/other.test.sh 'test "other case"
'
fcommit "test: the approved acceptance tests"
APPROVAL=$(fsha HEAD)
git -C "$FX" checkout -q main
tk T-90 build 2026-11-02 "$APPROVAL" "$STAMP90"
tk T-88 ready 2026-11-03 "$APPROVAL" "$STAMP88"
tk T-97 done 2026-11-03 "$APPROVAL" "$STAMP90"
fcommit "chore: approve T-90's and T-88's tests"
git -C "$FX" update-ref refs/remotes/origin/main main

# --- the acceptance guard's branches ---
on_branch work main "test: bring in the approved tests" git checkout -q "$APPROVAL" -- tests/report.test.sh tests/other.test.sh
on_branch weaken work "test: weaken an assertion" sh -c 'printf "weakened\n" >>tests/report.test.sh'
on_branch rewrite weaken "chore: approve my own tests" sh -c "printf '%s\n' \"\$1\" >.factory/items/T-90/ticket.md" _ \
	"$(ticket T-90 build 2026-11-02 "$(fsha weaken)" "$STAMP90")"
on_branch edit-both work "test: edit both held files" sh -c 'printf "x\n" >>tests/report.test.sh && printf "y\n" >>tests/other.test.sh'
on_branch drop work "test: delete an approved file" git rm -q tests/report.test.sh
on_branch other main "feat: an unrelated change" sh -c 'printf "int b;\n" >src/b.c'
on_branch b-bad-record main "chore: a record with no by" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 "raw:tests:
  commit: \"$APPROVAL\"
  at: 2026-11-02" "$STAMP88")"
on_branch b-bad-commit main "chore: a record naming no commit here" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 deadbeefdeadbeefdeadbeefdeadbeefdeadbeef "$STAMP88")"
on_branch b-flow-record main "chore: a record not written field by field" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 "raw:tests: {commit: \"$APPROVAL\", by: x, at: y}" "$STAMP88")"
on_branch b-two-records main "chore: two records" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 "raw:tests:
  commit: \"$APPROVAL\"
  by: op
  at: 2026-11-02
tests:
  commit: \"$APPROVAL\"" "$STAMP88")"
on_branch b-bad-accept main "chore: an Accept-test line the checker refuses" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 "$APPROVAL" 'Covers: report/R5
Accept-test: report/R5 not a pin')"
on_branch b-absent-path main "chore: an approved path absent at the approval" sh -c "mkdir -p .factory/items/T-87 && printf '%s\n' \"\$1\" >.factory/items/T-87/ticket.md" _ \
	"$(ticket T-87 ready 2026-11-05 "$APPROVAL" 'Covers: report/R5
Accept-test: report/R5 tests/missing.test.sh::nowhere')"
on_branch b-bad-name main "chore: an item folder that is no ticket id" sh -c "mkdir -p '.factory/items/bad name' && printf '%s\n' \"\$1\" >'.factory/items/bad name/ticket.md'" _ \
	"$(ticket bad ready 2026-11-05 "$APPROVAL" "$STAMP88")"
on_branch b-no-guards main "chore: no guards policy" git rm -q scripts/guards.config.sh
on_branch b-bad-guards main "chore: a guards policy that does not parse" sh -c "printf 'if then\n' >>scripts/guards.config.sh"
on_branch b-no-manifest main "chore: not a factory project" git rm -q .factory/project.yaml
on_branch b-manifest-bad main "chore: no such date" sh -c "printf 'id: fixture\nacceptance_tests_since: 2026-02-30\n' >.factory/project.yaml"
on_branch b-no-date main "chore: no adoption date" sh -c "printf 'id: fixture\nacceptance_tests_since:\n' >.factory/project.yaml"
on_branch b-late-date main "chore: a later adoption date" sh -c "printf 'id: fixture\nacceptance_tests_since: \"2026-11-04\" # later\n' >.factory/project.yaml"

# --- the pairing guard's branches ---
LIST2='TOOLS="docs/one.md docs/two.md"
OTHER=1
'
on_branch p-src main "feat: source alone" sh -c 'printf "int a2;\n" >>src/a.c'
on_branch p-paired main "feat: source and test" sh -c 'printf "int a2;\n" >>src/a.c && printf "test a2\n" >>tests/a.test'
on_branch p-tests main "test: tests alone" sh -c 'printf "test a2\n" >>tests/a.test'
on_branch p-excluded main "feat: generated source" sh -c 'mkdir -p src/generated && printf "int g;\n" >src/generated/g.c'
on_branch p-rename main "refactor: move a source file" git mv src/a.c src/moved.c
on_branch p-delete main "chore: delete a source file" git rm -q src/a.c
on_branch p-docs main "docs: a note" sh -c 'printf "more\n" >>docs/one.md'
on_branch p-two main "feat: two sources" sh -c 'printf "int a2;\n" >>src/a.c && printf "int c;\n" >src/c.c'
on_branch p-list main "chore: list a new doc" sh -c "printf 'two\n' >docs/two.md && printf '%s' '$LIST2' >src/tools.sh"
on_branch p-list-removed main "chore: unlist a doc" sh -c "printf 'two\n' >docs/two.md && printf 'TOOLS=\"docs/two.md\"\nOTHER=1\n' >src/tools.sh"
on_branch p-list-notadded main "chore: list a doc the range does not add" sh -c "printf '%s' '$LIST2' >src/tools.sh"
on_branch p-list-other main "chore: list a doc and change another line" sh -c "printf 'two\n' >docs/two.md && printf 'TOOLS=\"docs/one.md docs/two.md\"\nOTHER=2\n' >src/tools.sh"
on_branch p-list-badentry main "chore: list a doc outside the entry pattern" sh -c "printf 'two\n' >docs/Two.md && printf 'TOOLS=\"docs/one.md docs/Two.md\"\nOTHER=1\n' >src/tools.sh"
on_branch p-loosen main "feat: loosen the rule and change source" sh -c "sed \"s/^GUARD_SOURCE_RE=.*/GUARD_SOURCE_RE=''/\" scripts/guards.config.sh >g.new && mv g.new scripts/guards.config.sh && printf 'int a2;\n' >>src/a.c"
on_branch p-notest main "feat: no test pattern" sh -c "sed \"s/^GUARD_TEST_RE=.*/GUARD_TEST_RE=''/\" scripts/guards.config.sh >g.new && mv g.new scripts/guards.config.sh && printf 'int a2;\n' >>src/a.c"
on_branch main-ahead main "feat: the base moved on" sh -c 'printf "int ahead;\n" >>src/a.c'
git -C "$FX" checkout -q --orphan stray
git -C "$FX" rm -rq --cached . >/dev/null
(cd "$FX" && find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +)
fwrite src/z.c 'int z;
'
fcommit "chore: unrelated history"

# --- the behavior-delta lister's branches ---
on_branch d-surfaces main "feat: touch every surface" sh -c '
	printf "{\"x\": 2}\n" >api/x.json
	mkdir -p db/migrations && printf "create table t;\n" >db/migrations/001.sql
	printf "test a2\n" >>tests/a.test
	printf "test b\n" >tests/b.test
	git mv api/old.json api/renamed.json
	printf "select 1;\n" >q.sql
	printf "int a2;\n" >>src/a.c'
on_branch d-none main "docs: no contract artifact" sh -c 'printf "more\n" >>docs/one.md'
on_branch d-unconf main "chore: no surfaces on the branch" sh -c "sed '/^BEHAVIOR_DELTA_SURFACES=/,/'\"'\"'\$/d' scripts/guards.config.sh >g.new && mv g.new scripts/guards.config.sh && printf '{\"x\": 3}\n' >api/x.json"
on_branch d-malformed main "chore: a malformed surface record" sh -c "sed \"s/^Executable specs|^features\\/'\$/Executable specs|^features\\/\\nno pipe here\\nEmpty regex|'/\" scripts/guards.config.sh >g.new && mv g.new scripts/guards.config.sh && printf '{\"x\": 4}\n' >api/x.json"
on_branch d-refactor main "refactor(api): tidy the handler" sh -c 'printf "{\"x\": 5}\n" >api/x.json'
then_commit "style: format the tests" sh -c 'printf "test a3\n" >>tests/a.test'
then_commit "refactor: move the old api" git mv api/old.json api/moved.json
then_commit "refactor: reword a scenario" sh -c 'printf "  Scenario: s\n" >>features/f.feature'
then_commit "feat(api): a new endpoint" sh -c 'printf "{}\n" >api/new.json'
then_commit "refactor!: drop a field" sh -c 'printf "{}\n" >api/x.json'
then_commit "Refactor everything" sh -c 'printf "{\"n\": 1}\n" >api/new.json'
then_commit "refactor: add a migration" sh -c 'mkdir -p db/migrations && printf "alter;\n" >db/migrations/002.sql'
then_commit "refactor: delete a spec" git rm -q features/g.feature
then_commit "style(tests): a new scenario" sh -c 'printf "Feature: h\n" >features/h.feature'
git -C "$FX" checkout -q -b d-side
then_commit "refactor: on a side branch" sh -c 'printf "{\"side\": 1}\n" >api/side.json'
git -C "$FX" checkout -q d-refactor
then_commit "docs: a note on the main line" sh -c 'printf "note\n" >>docs/one.md'
git -C "$FX" merge -q --no-ff -m "refactor: merge the side branch" d-side
git -C "$FX" checkout -q -f main

# The CI caller's event payloads.
printf '{"pull_request":{"number":7,"labels":[{"name":"bug"},{"name":"tdd-exempt"}]}}\n' >"$WORK/exempt.json"
printf '{"pull_request":{"number":7,"labels":[{"name":"bug"}]}}\n' >"$WORK/labelled.json"
printf '{"pull_request":{"number":7,"labels":[{"name":"tdd-exempt"}]\n' >"$WORK/broken.json"
printf '{"issue":{"labels":[{"name":"tdd-exempt"}]}}\n' >"$WORK/no-pr.json"
printf '{"pull_request":{"labels":[{"name":"TDD-EXEMPT"},{"title":"tdd-exempt"}]}}\n' >"$WORK/near.json"
# A guards policy outside every repository, and one more repository whose
# own guards policy the tools must refuse to read as theirs.
printf "GUARD_SOURCE_RE='^docs/'\nGUARD_TEST_RE='^tests/'\nBEHAVIOR_DELTA_SURFACES='Docs|^docs/'\n" >"$WORK/outside.config.sh"
OTHER="$SCRATCH/other"
mkdir -p "$OTHER/scripts"
git -C "$OTHER" init -q -b main
printf "GUARD_SOURCE_RE='^lib/'\nGUARD_TEST_RE='^spec/'\n" >"$OTHER/scripts/guards.config.sh"
git -C "$OTHER" -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false add -A
git -C "$OTHER" -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false commit -q -m "chore: another repository"
NOREPO="$SCRATCH/norepo"
mkdir -p "$NOREPO"

# The two copies: the same objects, each with one side's tools untracked
# beside the committed policy files.
for side in ref prog; do
	d="$SCRATCH/repo-$side"
	cp -R "$FX" "$d"
	if [ "$side" = ref ]; then src="$REF/scripts"; else src="$ROOT/scripts"; fi
	(cd "$src" && tar -cf - .) | (cd "$d/scripts" && tar -xf -)
	git -C "$d" checkout -q -f main -- scripts/guards.config.sh scripts/vocab.config.sh scripts/risk.config.sh
	git -C "$d" checkout -q -f main
done
REPO_REF="$SCRATCH/repo-ref"
REPO_PROG="$SCRATCH/repo-prog"

# run_to <prefix> <cwd> <cmd…> — run it in <cwd> with stdin from /dev/null,
# its streams kept byte for byte in <prefix>.out and <prefix>.err and its
# status in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	_rt_c=$2
	shift 2
	(cd "$_rt_c" && "$@") </dev/null >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# side_run <prefix> <ref|prog|fwd> <tool> <args…> — one run of the tool in its
# side's copy: CASE_BRANCH (main by default) checked out, every policy copy
# from an earlier run taken away, the cwd CASE_CWD names (repo, sub, other or
# norepo), then the copy's path written REPO in both streams.
side_run() {
	_sd_p=$1
	_sd_side=$2
	_sd_t=$3
	shift 3
	case $_sd_side in ref) _sd_r=$REPO_REF ;; *) _sd_r=$REPO_PROG ;; esac
	git -C "$_sd_r" checkout -q -f "${CASE_BRANCH:-main}"
	rm -rf "$_sd_r/.git/policy"
	case ${CASE_CWD:-repo} in
	repo) _sd_c=$_sd_r ;;
	sub) _sd_c=$_sd_r/src ;;
	other) _sd_c=$OTHER ;;
	norepo) _sd_c=$NOREPO ;;
	esac
	case $_sd_side in
	prog) run_to "$_sd_p" "$_sd_c" hermetic env AGENTIC_SDLC_SCRIPT="$_sd_r/scripts/$_sd_t.sh" "$BIN" "$_sd_t" "$@" ;;
	*) run_to "$_sd_p" "$_sd_c" hermetic sh "$_sd_r/scripts/$_sd_t.sh" "$@" ;;
	esac
	for _sd_f in "$_sd_p.out" "$_sd_p.err"; do
		sed "s#$_sd_r#REPO#g" "$_sd_f" >"$_sd_f.n" && mv "$_sd_f.n" "$_sd_f"
	done
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr and status.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status"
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
}

# pair <label> <tool> <args…> — the case through PAIR_A and PAIR_B, compared.
CASE_N=0
pair() {
	_pr_l=$1
	shift
	CASE_N=$((CASE_N + 1))
	side_run "$SCRATCH/case$CASE_N.a" "$PAIR_A" "$@"
	side_run "$SCRATCH/case$CASE_N.b" "$PAIR_B" "$@"
	if same_run "$SCRATCH/case$CASE_N.a" "$SCRATCH/case$CASE_N.b"; then
		pass "$1: $_pr_l (status $(cat "$SCRATCH/case$CASE_N.a.status"))"
	else
		differ "$1: $_pr_l" "$PAIR_AN" "$SCRATCH/case$CASE_N.a" "$PAIR_BN" "$SCRATCH/case$CASE_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
}

# with <assignments…> -- <pair args…> — one case with CASE_* set for it alone.
with() {
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		eval "$1"
		shift
	done
	shift
	pair "$@"
	unset CASE_PB CASE_GC CASE_QUIET CASE_BASE CASE_HEAD CASE_EVENT CASE_BRANCH CASE_CWD
}

M=$(fsha main)
W=$(fsha work)

# ================================================================================
# The cases
# ================================================================================
acceptance_cases() {
	REPLAYED=0
	g=acceptance-guard
	# check, judged from the base.
	with CASE_PB=main -- "check main work: the approved files unchanged" $g check main work
	with CASE_PB=main -- "check main weaken: one changed line, though two tests name the file" $g check main weaken
	with CASE_PB=main -- "check main rewrite: the base's record judges the branch's" $g check main rewrite
	with CASE_BRANCH=rewrite -- "check unset POLICY_BASE: the working tree's rewritten record" $g check main rewrite
	with CASE_BRANCH=weaken -- "check from the working tree, a held file changed" $g check main weaken
	with CASE_PB=main -- "check main edit-both: two changed lines, sorted" $g check main edit-both
	with CASE_PB=main -- "check work drop: a held file the head deletes" $g check work drop
	with CASE_PB=main -- "check main drop: absent at the base and the head" $g check main drop
	with CASE_PB=main -- "check main other: never brought in" $g check main other
	with CASE_PB=main -- "check by commit ids" $g check "$M" "$W"
	with CASE_PB=main CASE_CWD=sub -- "check from a subdirectory" $g check main weaken
	with CASE_PB=no-such-ref -- "check at a POLICY_BASE that names no commit" $g check main work
	for b in b-bad-record b-bad-commit b-flow-record b-two-records b-bad-accept b-absent-path b-no-guards b-bad-guards b-manifest-bad; do
		with CASE_PB=$b -- "check at $b fails closed" $g check main work
	done
	with CASE_PB=b-no-manifest -- "check at a base that lost the manifest fails closed" $g check main weaken
	with CASE_PB=b-no-manifest CASE_BRANCH=b-no-manifest -- "check in a checkout that is no factory project" $g check main weaken
	with CASE_BRANCH=b-no-manifest -- "held --base b-no-manifest in a checkout that is no factory project" $g held --base b-no-manifest
	with CASE_BRANCH=b-no-manifest -- "tests T-91 in a checkout that is no factory project" $g tests T-91 --base b-no-manifest
	with CASE_PB=b-no-date -- "check at a base with no adoption date" $g check main weaken
	with CASE_PB=b-bad-name -- "check at a base with an item folder that is no ticket id" $g check main weaken
	with CASE_BRANCH=b-bad-record -- "check from a working tree whose record is bad" $g check main work
	# held.
	for b in main work b-no-date b-bad-name; do
		with -- "held --base $b" $g held --base "$b"
	done
	for b in b-no-manifest b-bad-record b-bad-commit b-flow-record b-two-records b-bad-accept b-absent-path b-no-guards b-bad-guards b-manifest-bad no-such-ref; do
		with -- "held --base $b fails closed" $g held --base "$b"
	done
	# tests.
	for t in T-90 T-88 T-97 T-91 T-92 T-93 T-94 T-95 T-86 T-96 T-85; do
		with -- "tests $t --base main" $g tests "$t" --base main
	done
	for t in T-98 T-99 T-404; do
		with -- "tests $t --base main fails closed" $g tests "$t" --base main
	done
	with -- "tests T-91 --base b-no-date: no adoption date" $g tests T-91 --base b-no-date
	with -- "tests T-91 --base b-late-date: created after a quoted, commented date" $g tests T-91 --base b-late-date
	with -- "tests T-91 --base b-no-manifest: a base that lost the manifest" $g tests T-91 --base b-no-manifest
	with -- "tests T-91 --base b-manifest-bad" $g tests T-91 --base b-manifest-bad
	with -- "tests T-91 --base b-no-guards" $g tests T-91 --base b-no-guards
	with -- "tests T-87 --base b-bad-record" $g tests T-87 --base b-bad-record
	with -- "tests T-87 --base b-bad-accept" $g tests T-87 --base b-bad-accept
	with -- "tests T-91 at a base that names no commit" $g tests T-91 --base no-such-ref
	# Caller errors.
	with -- "no arguments" $g
	with -- "an unknown command" $g frobnicate
	with -- "check with one ref" $g check main
	with -- "check with a base that names no commit" $g check no-such-ref work
	with -- "check with a head that names no commit" $g check main no-such-ref
	with -- "check with a base spelled like an option" $g check --all work
	with -- "tests with no --base" $g tests T-90 main
	with -- "tests with a ticket id that climbs" $g tests ../x --base main
	with -- "tests with an empty ticket id" $g tests '' --base main
	with -- "held with no --base" $g held main
	with CASE_CWD=norepo -- "outside any git repository" $g held --base main
}

pairing_cases() {
	REPLAYED=0
	g=tdd-pairing-guard
	for h in p-src p-paired p-tests p-excluded p-rename p-delete p-docs p-two p-list p-list-removed p-list-notadded p-list-other p-list-badentry main stray; do
		with -- "main $h" $g main "$h"
	done
	with -- "main p-src by commit ids" $g "$M" "$(fsha p-src)"
	with -- "a label and a hint" $g main p-src --label pre-push --hint "Push the test too."
	with -- "the label and hint before the refs" $g --hint h --label l main p-two
	with CASE_BRANCH=p-loosen -- "a branch that loosens its own policy, read from the working tree" $g main p-loosen
	with CASE_BRANCH=p-loosen CASE_QUIET=1 -- "the same, quiet" $g main p-loosen
	with CASE_BRANCH=p-loosen CASE_PB=main -- "the same, judged by the base's policy" $g main p-loosen
	with CASE_BRANCH=p-notest -- "a policy with no test pattern" $g main p-notest
	with CASE_PB=b-no-guards -- "POLICY_BASE with no guards policy fails closed" $g main p-src
	with CASE_PB=b-bad-guards -- "POLICY_BASE with a guards policy that does not parse" $g main p-src
	with CASE_PB=no-such-ref -- "POLICY_BASE that names no commit" $g main p-src
	with CASE_PB=main CASE_GC=scripts/guards.config.sh -- "GUARDS_CONFIG naming the judging file, at the base" $g main p-src
	with CASE_GC="$WORK/outside.config.sh" -- "GUARDS_CONFIG outside the repository" $g main p-docs
	with CASE_PB=main CASE_GC="$WORK/outside.config.sh" -- "GUARDS_CONFIG outside the repository, POLICY_BASE set" $g main p-docs
	with CASE_GC="$WORK/no-such.config.sh" -- "GUARDS_CONFIG that does not exist" $g main p-src
	with CASE_CWD=other -- "standing in another repository" $g main HEAD
	with CASE_CWD=other CASE_PB=main -- "standing in another repository, POLICY_BASE set" $g main HEAD
	with CASE_CWD=sub -- "from a subdirectory" $g main p-src
	with -- "a base that cannot be diffed" $g no-such-ref p-src
	with -- "no arguments" $g
	with -- "one ref" $g main
	with -- "three refs" $g main p-src p-tests
	with -- "--label with no value" $g main p-src --label
	with -- "--hint with no value" $g main p-src --hint
	with -- "an unknown option" $g main p-src --verbose
	with CASE_CWD=norepo -- "outside any git repository" $g main p-src
}

ci_cases() {
	REPLAYED=0
	g=tdd-pairing-guard-ci
	with -- "no BASE_SHA and no HEAD_SHA" $g
	with CASE_BASE="$M" -- "no HEAD_SHA" $g
	with CASE_HEAD="$M" -- "no BASE_SHA" $g
	for h in p-src p-paired p-tests p-list p-list-other; do
		with CASE_BASE="$M" CASE_HEAD="$(fsha $h)" -- "main to $h" $g
	done
	with CASE_BASE="$(fsha main-ahead)" CASE_HEAD="$(fsha p-tests)" -- "a base that moved on: the merge base's range" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" CASE_EVENT="$WORK/exempt.json" -- "the exemption label" $g
	for e in labelled broken no-pr near; do
		with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" CASE_EVENT="$WORK/$e.json" -- "the $e payload is not exempt" $g
	done
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" CASE_EVENT="$WORK/absent.json" -- "a payload path with no file" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha stray)" -- "no merge base" $g
	with CASE_BASE=not-a-commit CASE_HEAD="$(fsha p-src)" -- "a BASE_SHA that names no commit" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" CASE_PB=b-no-guards -- "POLICY_BASE with no guards policy" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-loosen)" CASE_BRANCH=p-loosen CASE_PB=main -- "a loosened policy judged at the base" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-loosen)" CASE_BRANCH=p-loosen -- "a loosened policy read from the working tree" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" CASE_CWD=sub -- "from a subdirectory" $g
	with CASE_BASE="$M" CASE_HEAD="$(fsha p-src)" -- "arguments are ignored" $g extra args
}

delta_cases() {
	REPLAYED=0
	g=behavior-delta
	for h in d-surfaces d-none d-refactor main stray; do
		with CASE_BRANCH=$h -- "$h against main" $g main
	done
	with CASE_BRANCH=d-surfaces -- "d-surfaces against the default base" $g
	with CASE_BRANCH=d-refactor -- "d-refactor against work" $g work
	with CASE_BRANCH=d-refactor -- "d-refactor against a commit id" $g "$M"
	with CASE_BRANCH=d-unconf -- "a branch with no surfaces, read from the working tree" $g main
	with CASE_BRANCH=d-unconf CASE_PB=main -- "the same, judged by the base's surfaces" $g main
	with CASE_BRANCH=d-malformed -- "a malformed and an empty surface record" $g main
	with CASE_BRANCH=d-surfaces CASE_PB=b-no-guards -- "POLICY_BASE with no guards policy: every path a candidate" $g main
	with CASE_BRANCH=d-surfaces CASE_PB=b-bad-guards -- "POLICY_BASE with a guards policy that does not parse" $g main
	with CASE_BRANCH=d-surfaces CASE_PB=no-such-ref -- "POLICY_BASE that names no commit" $g main
	with CASE_BRANCH=d-surfaces CASE_GC="$WORK/outside.config.sh" -- "GUARDS_CONFIG outside the repository" $g main
	with CASE_BRANCH=d-surfaces CASE_GC="$WORK/no-such.config.sh" -- "GUARDS_CONFIG that does not exist" $g main
	with CASE_BRANCH=d-surfaces CASE_CWD=sub -- "from a subdirectory" $g main
	with CASE_BRANCH=d-surfaces -- "a base that names no commit" $g no-such-ref
	with CASE_BRANCH=d-surfaces -- "a second argument is ignored" $g main extra
	with CASE_CWD=other -- "standing in another repository" $g main
	with CASE_CWD=norepo -- "outside any git repository" $g main
}

# --- R3 ------------------------------------------------------------------------
PAIR_A=ref PAIR_AN="the sh tool" PAIR_B=prog PAIR_BN="the program"

banner "R3 the-programs-acceptance-guard-prints-the-sh-tools-lines-and-statuses"
acceptance_cases
[ "$REPLAYED" -ge 75 ] && pass "$REPLAYED acceptance-guard cases replayed" || fail "only $REPLAYED acceptance-guard cases replayed"

banner "R3 the-programs-tdd-pairing-guard-prints-the-sh-tools-lines-and-statuses"
pairing_cases
[ "$REPLAYED" -ge 40 ] && pass "$REPLAYED tdd-pairing-guard cases replayed" || fail "only $REPLAYED tdd-pairing-guard cases replayed"

banner "R3 the-programs-tdd-pairing-guard-ci-prints-the-sh-tools-lines-and-statuses"
ci_cases
[ "$REPLAYED" -ge 20 ] && pass "$REPLAYED tdd-pairing-guard-ci cases replayed" || fail "only $REPLAYED tdd-pairing-guard-ci cases replayed"

banner "R3 the-programs-behavior-delta-prints-the-sh-tools-lines-and-statuses"
delta_cases
[ "$REPLAYED" -ge 20 ] && pass "$REPLAYED behavior-delta cases replayed" || fail "only $REPLAYED behavior-delta cases replayed"

banner "R3 each-tools-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
acceptance_cases
pairing_cases
ci_cases
delta_cases

# --- R2 ------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# is_forward <tool> — 0 when the tool's file is its shebang, comments, blanks
# and the one forward line.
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
# With no program, each forward prints its install line and exits 127. It
# runs outside any repository, so an sh body still there stops at once.
for t in $TOOLS; do
	(cd "$NOREPO" && env -u BASE_SHA -u HEAD_SHA -u POLICY_BASE PATH="$NOPROG_PATH" HOME="$HOMEDIR" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/$t.sh" held --base main) \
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

banner "R2 the-inventory-lists-each-tool-rust-closes-wave-1-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for t in $TOOLS; do
	grep -qx "scripts/$t.sh 1 rust" "$INV" && pass "the inventory lists scripts/$t.sh wave 1 rust" ||
		fail "the inventory does not list scripts/$t.sh as '1 rust': $(grep "^scripts/$t.sh " "$INV")"
done
left=$(awk '!/^#/ && NF == 3 && $2 == "1" && $3 != "rust" { print $1 }' "$INV")
[ -z "$left" ] && pass "every wave 1 tool is listed rust: wave 1 is closed" ||
	fail "wave 1 is not closed — still sh: $(printf '%s\n' "$left" | tr '\n' ' ')"
grep -qx 'scripts/guards\.lib\.sh 4 rust' "$INV" &&
	pass "the guards library is wave 4's, ported with the lens slicer (T-122)" ||
	fail "the guards library is not listed '4 rust': $(grep '^scripts/guards\.lib\.sh ' "$INV")"
grep -q 'guards\.lib\.sh' "$ROOT/scripts/lens-slice.sh" &&
	pass "the lens slicer still names the guards library" ||
	fail "scripts/lens-slice.sh no longer names the guards library, which its base read wants beside it"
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

banner "R2 the-fragment-names-each-moved-file-and-self-host-reports-it-unreleased"
FRAG="$ROOT/.unreleased/T-118.md"
if [ -f "$FRAG" ]; then
	pass ".unreleased/T-118.md is there"
else
	fail ".unreleased/T-118.md is missing: the port moves four VERSION-listed files and lands unreleased (ADR-0053)"
fi
for t in $TOOLS; do
	grep -q "^  scripts/$t\.sh\$" "$ROOT/VERSION" || fail "scripts/$t.sh is no longer VERSION-listed"
	[ -f "$FRAG" ] && grep -qx "Moves: scripts/$t.sh" "$FRAG" &&
		pass "the fragment names scripts/$t.sh on a Moves: line" ||
		fail "the fragment has no 'Moves: scripts/$t.sh' line"
done
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
fi
for t in $TOOLS; do
	grep -q "unreleased: scripts/$t\.sh (" "$SCRATCH/suite-self-host.log" &&
		pass "the self-host suite reports scripts/$t.sh unreleased:" ||
		fail "the self-host suite does not report scripts/$t.sh unreleased:"
done

# --- R1 ------------------------------------------------------------------------
# suite_against_forward <suite file> — the suite, unchanged, with the program
# first on PATH; it judges the program only once every tool's file is the
# forward.
suite_against_forward() {
	for _sf_t in $TOOLS; do
		if ! is_forward "$_sf_t"; then
			fail "$1: scripts/$_sf_t.sh is not yet the forward, so the suite judges the sh body, not the program"
			return 0
		fi
	done
	_sf_log="$SCRATCH/suite-$(basename "$1").log"
	if env PATH="$WITHPROG_PATH" sh "$ROOT/$1" >"$_sf_log" 2>&1; then
		pass "$1 passes, unchanged, against the forward"
	else
		fail "$1 fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$_sf_log" | head -8 | sed 's/^/        | /'
		tail -3 "$_sf_log" | sed 's/^/        | /'
	fi
}

banner "R1 each-tools-own-suite-passes-against-the-forward"
for s in acceptance-guard acceptance-tripwires tdd-pairing-guard tdd-pairing-guard-ci behavior-delta; do
	suite_against_forward "tests/$s.test.sh"
done

banner "R1 the-guards-demo-passes-against-the-forward"
suite_against_forward tests/guards-demo.sh

banner "R1 each-remaining-callers-suite-passes-against-the-forward"
# The acceptance guard's `tests` step in /implement, and the lens slicer, the
# guards library's last sh sourcer.
for s in implement-deliver lens-slice; do
	suite_against_forward "tests/$s.test.sh"
done

t_done
