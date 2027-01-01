#!/bin/sh
# tests/port-lens-slice.test.sh — wave 4 opens: the lens slicer and the guards
# library, its last sh sourcer's loader, move into the program (PRD-18, T-122;
# port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH SLICER'S LINES AND WRITES ITS SLICES (port/R3).
#   `agentic-sdlc lens-slice` takes the sh slicer's arguments, environment
#   and standard input and gives its stdout, stderr and exit status byte for
#   byte — and, in the slice form, writes the same files with the same bytes
#   under the out directory. THE REFERENCE is the sh slicer as it was before
#   the port: `scripts/` at REF_COMMIT (main, before T-122), extracted with
#   git into a scratch directory — the slicer, the guards library it sources
#   and the policy reader beside them.
#
#   The slicer finds its policy, its base read and the repository that owns
#   it from where ITS FILE lives, so each side runs from a fixture repository
#   of its own: two copies of one repository — the same commits, the same ids
#   — one holding the reference's `scripts/`, the other this tree's,
#   untracked beside the policy files the fixture commits (the slicer's
#   policy, a second judging policy and the risk policy). The program is run
#   directly, AGENTIC_SDLC_SCRIPT naming the slicer's file in its copy, as the
#   forward sets it. Each copy's own path is written `REPO` in both streams
#   before they are compared; the out directory is one path both sides write
#   to in turn, its files moved aside after each run.
#
#   The fixture's branches are the heads and bases: code-only, tests-only and
#   mixed diffs (a renamed, a deleted, a non-ASCII, a spaced and a bracketed
#   name among them), an empty diff, a base that moved on, no merge base, a
#   branch that narrows the slicer's policy, one whose policy names a lens off
#   the roster, one with a four-field record, one with no rules and one with
#   no policy at all; bases with no policy, a policy that does not parse and
#   a policy naming a lens off the roster. Every policy the fixture holds is
#   comments, blanks and plain assignments: one that runs a command is the
#   policy-file parser's to refuse (docs/specs/port.md, ruling 8), not this
#   replay's.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/lens-slice.sh`
#   gives what the program run directly gives, on the same cases.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The slicer's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5. The guards library stays a sourceable file (ruling Q2): each
#   function it defined before the port is one function forward, and nothing
#   else in it runs a command. The inventory lists both `rust`, wave 4, and
#   holds the tree; the ticket's fragment names each moved file, and the
#   self-host suite reports each one `unreleased:`.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). The slicer's own suite —
#   its fail-closed cases among them — the suites that source or copy the
#   guards library, and the suites of the slicer's remaining callers run,
#   unchanged, with the program first on PATH, once both files are the
#   forward — so it is the program those suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no
# POLICY_BASE or LENS_SLICE_CONFIG but the case's own, and git held below the
# scratch directory. The program is built here, from this tree, by
# tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS every
# case naming why — never a skip. REF_COMMIT must be reachable: a shallow
# clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-122's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-lens-slice.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=9d6e56184f496317639f4bb80180756434e480ad
LIB_FNS="guards_load_config policy_at_base policy_value guards_load_policy"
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
# case's own POLICY_BASE and LENS_SLICE_CONFIG (CASE_PB, CASE_LC).
hermetic() {
	[ -z "${CASE_PB:-}" ] || set -- POLICY_BASE="$CASE_PB" "$@"
	[ -z "${CASE_LC:-}" ] || set -- LENS_SLICE_CONFIG="$CASE_LC" "$@"
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u POLICY_BASE -u LENS_SLICE_CONFIG -u GUARDS_CONFIG \
		-u GIT_DIR -u GIT_WORK_TREE -u GITHUB_ACTIONS \
		PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh slicer before the port -------------------------------
banner "Extract the sh slicer and its library as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	pass "scripts/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for f in lens-slice.sh guards.lib.sh; do
	[ -f "$REF/scripts/$f" ] && ! grep -q 'agentic-sdlc' "$REF/scripts/$f" &&
		pass "the reference $f is an sh body" || fail "no sh body for $f at REF_COMMIT"
done

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# ================================================================================
# The fixture: one repository, its branches the heads and bases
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

NARROW="# The branch's narrowed policy: security reads nothing.
LENS_SLICE_RULES='security ^nothing/'
"
TYPO="LENS_SLICE_RULES='securty ^\\.githooks/
test-hygiene ^tests/'
"
LONG="LENS_SLICE_RULES='security ^\\.githooks/ x extra'
"
EMPTY="# No rules: every lens reads the whole diff.
LENS_SLICE_RULES=''
"

# main: one file in every lane, so a branch modifies more than it adds.
mkdir -p "$FX/scripts"
cp "$ROOT/scripts/lens-slice.config.sh" "$FX/scripts/lens-slice.config.sh"
cp "$ROOT/scripts/risk.config.sh" "$FX/scripts/risk.config.sh"
fwrite scripts/narrow.config.sh "LENS_SLICE_RULES='security ^docs/
test-hygiene ^tests/'
"
fwrite policies/local.sh "LENS_SLICE_RULES='test-hygiene ^docs/'
"
fwrite bare.sh "LENS_SLICE_RULES='pattern ^tests/'
"
fwrite .githooks/pre-push 'exit 0
'
fwrite adapters/a/hook.sh 'echo hook
'
fwrite bootstrap.sh 'echo boot
'
fwrite build.rs 'fn main() {}
'
fwrite src/main.rs 'fn main() {}
'
fwrite src/tests/mod.rs 'fn m() {}
'
fwrite tests/tool.test.sh 'sh tool
'
fwrite tests/fixtures/run.jsonl '{"a":1}
'
fwrite docs/guide.md 'guide
'
fwrite docs/a1.md 'one
'
fwrite 'docs/a[1].md' 'bracket
'
fwrite docs/old.md 'old
'
fwrite docs/r1.md 'renamed, unchanged
'
fwrite .agents/skills/x/SKILL.md 'Do the thing.
'
fcommit "chore: one file in every lane"

on_branch d-code main "feat: code" sh -c '
	printf "exit 1\n" >.githooks/pre-push
	printf "echo hooked\n" >adapters/a/hook.sh
	printf "echo booted\n" >bootstrap.sh
	printf "x\n" >bootstrapxsh
	printf "fn main() { () }\n" >src/main.rs
	printf "fn main() { () }\n" >build.rs
	printf "Do it twice.\n" >.agents/skills/x/SKILL.md'
on_branch d-tests main "test: tests" sh -c '
	printf "sh tool --flag\n" >tests/tool.test.sh
	printf "{\"a\":2}\n" >tests/fixtures/run.jsonl
	printf "fn m() { assert!(true) }\n" >src/tests/mod.rs
	mkdir -p src/trace && printf "fn t() {}\n" >src/trace/tests.rs
	printf "fn c() {}\n" >src/contests.rs
	printf "fn p() {}\n" >tests/probe.rs'
on_branch d-mixed main "feat: mixed" sh -c '
	printf "exit 2\n" >.githooks/pre-push
	printf "sh tool three\n" >tests/tool.test.sh
	printf "{\"a\":3}\n" >tests/fixtures/run.jsonl
	printf "guide, revised\n" >docs/guide.md
	printf "one, changed\n" >docs/a1.md
	printf "bracket, changed\n" >"docs/a[1].md"
	printf "accent\n" >"docs/café.md"
	printf "spaced\n" >"docs/with space.md"
	printf "{\"b\":1}\n" >docs/log.jsonl
	git rm -q docs/old.md
	git mv docs/r1.md docs/r2.md'
on_branch d-narrow main "feat: narrow security and change a hook" sh -c "
	printf '%s' \"\$1\" >scripts/lens-slice.config.sh
	printf 'exit 3\n' >.githooks/pre-push
	printf 'guide, narrowed\n' >docs/guide.md" _ "$NARROW"
on_branch d-typo main "chore: a lens off the roster" sh -c "
	printf '%s' \"\$1\" >scripts/lens-slice.config.sh
	printf 'exit 4\n' >.githooks/pre-push" _ "$TYPO"
on_branch d-long main "chore: a four-field record" sh -c "
	printf '%s' \"\$1\" >scripts/lens-slice.config.sh
	printf 'exit 5\n' >.githooks/pre-push" _ "$LONG"
on_branch d-empty main "chore: no rules" sh -c "
	printf '%s' \"\$1\" >scripts/lens-slice.config.sh
	printf 'exit 6\n' >.githooks/pre-push
	printf 'sh tool six\n' >tests/tool.test.sh" _ "$EMPTY"
on_branch d-nopolicy main "chore: no policy at all" sh -c '
	git rm -q scripts/lens-slice.config.sh
	printf "exit 7\n" >.githooks/pre-push
	printf "guide, seven\n" >docs/guide.md'
on_branch b-no-policy main "chore: the base loses its policy" git rm -q scripts/lens-slice.config.sh
on_branch b-bad-policy main "chore: a policy that does not parse" sh -c "printf 'if then\n' >>scripts/lens-slice.config.sh"
on_branch b-typo-policy main "chore: the base names a lens off the roster" sh -c "
	printf '%s' \"\$1\" >scripts/lens-slice.config.sh" _ "$TYPO"
on_branch main-ahead main "chore: main moves on" sh -c 'printf "guide, ahead\n" >docs/guide.md'
git -C "$FX" checkout -q --orphan stray
git -C "$FX" rm -rq --cached . >/dev/null
fwrite stray.txt 'unrelated
'
git -C "$FX" add stray.txt
git -C "$FX" commit -q -m "chore: unrelated history"
git -C "$FX" clean -fdq
git -C "$FX" checkout -q -f main

# Policies outside every repository.
printf "LENS_SLICE_RULES='security ^docs/\ntest-hygiene ^tests/'\n" >"$WORK/outside.sh"
printf '' >"$WORK/empty.sh"
printf '%s' "$TYPO" >"$WORK/typo.sh"
printf '%s' "$LONG" >"$WORK/long.sh"
printf "LENS_SLICE_RULES='security \\\\[1'\n" >"$WORK/bracket.sh"
printf "LENS_SLICE_RULES='pattern with[ ]space'\n" >"$WORK/space.sh"
printf "LENS_SLICE_RULES='reuse-dry \\\\.md\$  ^docs/a'\n" >"$WORK/exclude.sh"
# The paths --areas reads, and one more set with blanks, a tab and a non-ASCII name.
printf 'scripts/a.sh\ntests/a.test.sh\ntests/fixtures/x.jsonl\ndocs/g.md\nsrc/main.rs\nsrc/tests/mod.rs\n' >"$WORK/paths"
printf '\ndocs/café.md\n\n.githooks/pre-push\ndocs/with space.md\ndocs/tab\there.md\n' >"$WORK/odd-paths"
: >"$WORK/no-paths"
# One more repository whose own lens-slice policy the slicer must refuse to
# read as its own at a base.
OTHER="$SCRATCH/other"
mkdir -p "$OTHER/scripts"
git -C "$OTHER" init -q -b main
printf "LENS_SLICE_RULES='security ^lib/'\n" >"$OTHER/scripts/lens-slice.config.sh"
printf 'lib\n' >"$OTHER/lib.txt"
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
	git -C "$d" checkout -q -f main -- scripts/lens-slice.config.sh scripts/narrow.config.sh scripts/risk.config.sh
	git -C "$d" checkout -q -f main
done
REPO_REF="$SCRATCH/repo-ref"
REPO_PROG="$SCRATCH/repo-prog"
OUTD="$SCRATCH/slices"

# run_to <prefix> <cwd> <cmd…> — run it in <cwd> with stdin from CASE_STDIN
# (/dev/null by default), its streams kept byte for byte in <prefix>.out and
# <prefix>.err and its status in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	_rt_c=$2
	shift 2
	(cd "$_rt_c" && "$@") <"${CASE_STDIN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# side_run <prefix> <ref|prog|fwd> <args…> — one run of the slicer in its
# side's copy: CASE_BRANCH (main by default) checked out, every policy copy
# from an earlier run taken away, the out directory emptied, the cwd CASE_CWD
# names (repo, sub, other or norepo); then the copy's path written REPO in
# both streams and the out directory moved to <prefix>.dir.
side_run() {
	_sd_p=$1
	_sd_side=$2
	shift 2
	case $_sd_side in ref) _sd_r=$REPO_REF ;; *) _sd_r=$REPO_PROG ;; esac
	git -C "$_sd_r" checkout -q -f "${CASE_BRANCH:-main}"
	git -C "$_sd_r" clean -fdq -e scripts/ 2>/dev/null
	rm -rf "$_sd_r/.git/policy" "$OUTD" "$_sd_p.dir"
	case ${CASE_CWD:-repo} in
	repo) _sd_c=$_sd_r ;;
	sub) _sd_c=$_sd_r/docs ;;
	other) _sd_c=$OTHER ;;
	norepo) _sd_c=$NOREPO ;;
	esac
	case $_sd_side in
	prog) run_to "$_sd_p" "$_sd_c" hermetic env AGENTIC_SDLC_SCRIPT="$_sd_r/scripts/lens-slice.sh" "$BIN" lens-slice "$@" ;;
	*) run_to "$_sd_p" "$_sd_c" hermetic sh "$_sd_r/scripts/lens-slice.sh" "$@" ;;
	esac
	for _sd_f in "$_sd_p.out" "$_sd_p.err"; do
		sed "s#$_sd_r#REPO#g" "$_sd_f" >"$_sd_f.n" && mv "$_sd_f.n" "$_sd_f"
	done
	if [ -d "$OUTD" ]; then mv "$OUTD" "$_sd_p.dir"; fi
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr and
# status, and wrote the same files with the same bytes (or neither wrote any).
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" || return 1
	if [ -d "$1.dir" ] || [ -d "$2.dir" ]; then
		[ -d "$1.dir" ] && [ -d "$2.dir" ] && diff -r "$1.dir" "$2.dir" >/dev/null 2>&1
	fi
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
	if [ -d "$3.dir" ] || [ -d "$5.dir" ]; then
		if [ -d "$3.dir" ] && [ -d "$5.dir" ]; then
			diff -rq "$3.dir" "$5.dir" 2>&1 | head -6 | sed 's/^/        files: /'
		else
			echo "        files: only one side wrote the out directory"
		fi
	fi
}

# pair <label> <args…> — the case through PAIR_A and PAIR_B, compared.
CASE_N=0
pair() {
	_pr_l=$1
	shift
	CASE_N=$((CASE_N + 1))
	side_run "$SCRATCH/case$CASE_N.a" "$PAIR_A" "$@"
	side_run "$SCRATCH/case$CASE_N.b" "$PAIR_B" "$@"
	if same_run "$SCRATCH/case$CASE_N.a" "$SCRATCH/case$CASE_N.b"; then
		pass "$_pr_l (status $(cat "$SCRATCH/case$CASE_N.a.status"))"
	else
		differ "$_pr_l" "$PAIR_AN" "$SCRATCH/case$CASE_N.a" "$PAIR_BN" "$SCRATCH/case$CASE_N.b"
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
	unset CASE_PB CASE_LC CASE_BRANCH CASE_CWD CASE_STDIN
}

M=$(fsha main)

# ================================================================================
# The cases
# ================================================================================
slice_cases() {
	REPLAYED=0
	# The working tree's policy: the shipped one, over each diff.
	for h in d-code d-tests d-mixed main; do
		with CASE_BRANCH=$h -- "$h against main, the shipped policy" main "$OUTD"
	done
	with CASE_BRANCH=d-mixed -- "a base that moved on: the merge base's range" main-ahead "$OUTD"
	with CASE_BRANCH=d-mixed -- "the base by commit id" "$M" "$OUTD"
	with CASE_BRANCH=stray -- "no merge base" main "$OUTD"
	with CASE_BRANCH=d-mixed -- "a base that names no commit" no-such-ref "$OUTD"
	with CASE_BRANCH=d-mixed CASE_CWD=sub -- "from a subdirectory" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_CWD=sub -- "from a subdirectory, a relative out directory" main slices-here
	# Overrides.
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/outside.sh" -- "LENS_SLICE_CONFIG outside the repository" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC=policies/local.sh -- "LENS_SLICE_CONFIG relative, inside the repository" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC=bare.sh -- "a bare LENS_SLICE_CONFIG name is read from the cwd" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/no-such.sh" -- "LENS_SLICE_CONFIG that does not exist" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/empty.sh" -- "an empty policy: no rules, every lens the whole diff" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/typo.sh" -- "a lens off the roster is refused" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/long.sh" -- "a four-field record is refused" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/bracket.sh" -- "a bracketed name matched literally" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/space.sh" -- "an ERE spelling a space" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_LC="$WORK/exclude.sh" -- "an include and an exclude" main "$OUTD"
	# The branch's own policy, read from the working tree.
	for h in d-narrow d-typo d-long d-empty d-nopolicy; do
		with CASE_BRANCH=$h -- "$h, its policy read from the working tree" main "$OUTD"
	done
	# POLICY_BASE: the base's policy judges.
	with CASE_BRANCH=d-narrow CASE_PB=main -- "a narrowed policy judged at the base" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB="$M" -- "the same, POLICY_BASE a commit id" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC=scripts/lens-slice.config.sh -- "an override naming the judging file, at the base" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC=scripts/narrow.config.sh -- "an override naming another judging file, at the base" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC=policies/local.sh -- "an override inside the repository but not judged: read as given" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC="$WORK/outside.sh" -- "an override outside the repository: read as given" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC="$WORK/typo.sh" -- "an outside override that is refused" main "$OUTD"
	with CASE_BRANCH=d-narrow CASE_PB=main CASE_LC="$WORK/no-such.sh" -- "an outside override that does not exist" main "$OUTD"
	with CASE_BRANCH=d-typo CASE_PB=main -- "a branch's refused policy, judged by the base's" main "$OUTD"
	with CASE_BRANCH=d-nopolicy CASE_PB=main -- "a branch with no policy, judged by the base's" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_PB=b-no-policy -- "a base with no policy fails closed" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_PB=b-bad-policy -- "a base whose policy does not parse fails closed" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_PB=no-such-ref -- "a POLICY_BASE that names no commit fails closed" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_PB=b-typo-policy -- "a base whose policy names a lens off the roster" main "$OUTD"
	with CASE_BRANCH=d-mixed CASE_PB=main CASE_CWD=sub -- "POLICY_BASE from a subdirectory" main "$OUTD"
	with CASE_CWD=other CASE_PB=main -- "standing in another repository, no override: fails closed" main "$OUTD"
	with CASE_CWD=other CASE_PB=main CASE_LC="$OTHER/scripts/lens-slice.config.sh" -- "crossing repositories on purpose" main "$OUTD"
	with CASE_CWD=other -- "standing in another repository, POLICY_BASE unset" main "$OUTD"
	with CASE_CWD=norepo -- "outside any git repository" main "$OUTD"
	with CASE_CWD=norepo CASE_PB=main -- "outside any git repository, POLICY_BASE set" main "$OUTD"
	# Caller errors.
	with -- "no arguments"
	with -- "one argument" main
	with -- "three arguments" main "$OUTD" extra
}

areas_cases() {
	REPLAYED=0
	with CASE_STDIN="$WORK/paths" -- "--areas, the shipped policy" --areas
	with CASE_STDIN="$WORK/odd-paths" -- "--areas, blank lines, a tab, a space and a non-ASCII name" --areas
	with CASE_STDIN="$WORK/no-paths" -- "--areas with nothing on stdin" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/outside.sh" -- "--areas, an override" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/exclude.sh" -- "--areas, an include and an exclude" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/empty.sh" -- "--areas, no rules" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/typo.sh" -- "--areas refuses a lens off the roster" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/long.sh" -- "--areas refuses a four-field record" --areas
	with CASE_STDIN="$WORK/paths" CASE_LC="$WORK/no-such.sh" -- "--areas, an override that does not exist" --areas
	with CASE_STDIN="$WORK/paths" CASE_BRANCH=d-narrow -- "--areas, the branch's narrowed policy" --areas
	with CASE_STDIN="$WORK/paths" CASE_BRANCH=d-nopolicy -- "--areas, no policy file" --areas
	with CASE_STDIN="$WORK/paths" CASE_BRANCH=d-narrow CASE_PB=main -- "--areas never reads a base" --areas
	with CASE_STDIN="$WORK/paths" CASE_PB=no-such-ref -- "--areas ignores a POLICY_BASE that names no commit" --areas
	with CASE_STDIN="$WORK/paths" CASE_CWD=norepo -- "--areas outside any git repository" --areas
	with CASE_STDIN="$WORK/paths" -- "--areas takes no argument" --areas extra
	with CASE_STDIN="$WORK/paths" -- "--areas after a base" main --areas
}

# --- R3 ------------------------------------------------------------------------
PAIR_A=ref PAIR_AN="the sh slicer" PAIR_B=prog PAIR_BN="the program"

banner "R3 the-programs-lens-slice-prints-the-sh-slicers-lines-and-writes-its-slices"
slice_cases
[ "$REPLAYED" -ge 48 ] && pass "$REPLAYED slice cases replayed" || fail "only $REPLAYED slice cases replayed"

banner "R3 the-programs-lens-slice-areas-prints-the-sh-slicers-lines"
areas_cases
[ "$REPLAYED" -ge 16 ] && pass "$REPLAYED --areas cases replayed" || fail "only $REPLAYED --areas cases replayed"

banner "R3 the-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
slice_cases
areas_cases

# --- R2 ------------------------------------------------------------------------
NOTE_TAIL="the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"

# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: $NOTE_TAIL\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# fn_forward_line <fn> — one function forward of the guards library (ruling Q2),
# spelled as scripts/port-inventory.kit.sh reads it.
fn_forward_line() {
	printf '%s\n' "$1() { command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x guards.lib: $NOTE_TAIL\" >&2; return 127; }; agentic-sdlc guards-lib $1 \"\$@\"; }"
}

# slicer_is_forward — 0 when the slicer's file is its shebang, comments,
# blanks and the one forward line.
slicer_is_forward() {
	_if_f="$ROOT/scripts/lens-slice.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line lens-slice)" ]
}

# library_is_forward — 0 when every function the library defined before the
# port is one function forward line in it, and no other line defines a function.
library_is_forward() {
	_lf_f="$ROOT/scripts/guards.lib.sh"
	[ -f "$_lf_f" ] || return 1
	for _lf_fn in $LIB_FNS; do
		grep -qxF "$(fn_forward_line "$_lf_fn")" "$_lf_f" || return 1
	done
	_lf_defs=$(grep -cE '^[A-Za-z_][A-Za-z0-9_]*\(\)' "$_lf_f")
	[ "$_lf_defs" = "$(printf '%s\n' $LIB_FNS | wc -l | tr -d ' ')" ]
}

banner "R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone"
if slicer_is_forward; then
	pass "scripts/lens-slice.sh is the forward: one code line, the guarded exec"
else
	fail "scripts/lens-slice.sh is not the forward — its sh body is still there"
fi
if library_is_forward; then
	pass "scripts/guards.lib.sh is a function forward: one line per function it defined ($LIB_FNS)"
else
	fail "scripts/guards.lib.sh is not the function forward — its sh body is still there (want one forward line each for: $LIB_FNS)"
fi
# With no program, the slicer prints its install line and exits 127. It runs
# outside any repository, so an sh body still there stops at once.
(cd "$NOREPO" && env -u POLICY_BASE -u LENS_SLICE_CONFIG PATH="$NOPROG_PATH" HOME="$HOMEDIR" \
	GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/lens-slice.sh" main "$SCRATCH/absent-out") \
	</dev/null >"$SCRATCH/absent-slicer.out" 2>"$SCRATCH/absent-slicer.err"
st=$?
want="x lens-slice: $NOTE_TAIL"
if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-slicer.out" ] && [ "$(cat "$SCRATCH/absent-slicer.err")" = "$want" ]; then
	pass "lens-slice.sh with no program: the one install line, exit 127"
else
	fail "lens-slice.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
	sed 's/^/        | /' "$SCRATCH/absent-slicer.err" | head -3
fi
# With no program, each library function, sourced, says the same and returns 127.
for fn in $LIB_FNS; do
	(cd "$NOREPO" && env -u POLICY_BASE -u GUARDS_CONFIG PATH="$NOPROG_PATH" HOME="$HOMEDIR" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off \
		sh -c '. "$1" && "$2" "$3"; echo "returned $?"' _ "$ROOT/scripts/guards.lib.sh" "$fn" "$NOREPO") \
		</dev/null >"$SCRATCH/absent-$fn.out" 2>"$SCRATCH/absent-$fn.err"
	want="x guards.lib: $NOTE_TAIL"
	if [ "$(cat "$SCRATCH/absent-$fn.out")" = "returned 127" ] && [ "$(cat "$SCRATCH/absent-$fn.err")" = "$want" ]; then
		pass "guards.lib.sh's $fn with no program: the one install line, return 127"
	else
		fail "guards.lib.sh's $fn with no program: expected return 127 and the one line '$want' (got: $(tr '\n' ' ' <"$SCRATCH/absent-$fn.out"))"
		sed 's/^/        | /' "$SCRATCH/absent-$fn.err" | head -3
	fi
done

banner "R2 the-inventory-lists-each-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for f in lens-slice.sh guards.lib.sh; do
	grep -qx "scripts/$f 4 rust" "$INV" && pass "the inventory lists scripts/$f wave 4 rust" ||
		fail "the inventory does not list scripts/$f as '4 rust': $(grep "^scripts/$f " "$INV")"
done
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
FRAG="$ROOT/.unreleased/T-122.md"
if [ -f "$FRAG" ]; then
	pass ".unreleased/T-122.md is there"
else
	fail ".unreleased/T-122.md is missing: the port moves two VERSION-listed files and lands unreleased (ADR-0053)"
fi
for f in lens-slice.sh guards.lib.sh; do
	grep -q "^  scripts/$f\$" "$ROOT/VERSION" || fail "scripts/$f is no longer VERSION-listed"
	[ -f "$FRAG" ] && grep -qx "Moves: scripts/$f" "$FRAG" &&
		pass "the fragment names scripts/$f on a Moves: line" ||
		fail "the fragment has no 'Moves: scripts/$f' line"
done
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
	tail -3 "$SCRATCH/suite-self-host.log" | sed 's/^/        | /'
fi
for f in lens-slice.sh guards.lib.sh; do
	grep -q "unreleased: scripts/$f (" "$SCRATCH/suite-self-host.log" &&
		pass "the self-host suite reports scripts/$f unreleased:" ||
		fail "the self-host suite does not report scripts/$f unreleased:"
done

# --- R1 ------------------------------------------------------------------------
# suite_against_forward <suite file> — the suite, unchanged, with the program
# first on PATH; it judges the program only once both files are the forward.
suite_against_forward() {
	if ! slicer_is_forward; then
		fail "$1: scripts/lens-slice.sh is not yet the forward, so the suite judges the sh body, not the program"
		return 0
	fi
	if ! library_is_forward; then
		fail "$1: scripts/guards.lib.sh is not yet the function forward, so the suite judges the sh body, not the program"
		return 0
	fi
	_sf_log="$SCRATCH/suite-$(basename "$1").log"
	if env PATH="$WITHPROG_PATH" sh "$ROOT/$1" >"$_sf_log" 2>&1; then
		pass "$1 passes, unchanged, against the forward"
	else
		fail "$1 fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$_sf_log" | head -8 | sed 's/^/        | /'
		tail -3 "$_sf_log" | sed 's/^/        | /'
	fi
}

banner "R1 the-slicers-own-suite-passes-against-the-forward"
# Its fail-closed cases among them: a base with no policy, a base that names
# no commit, a foreign repository's base.
suite_against_forward tests/lens-slice.test.sh

banner "R1 each-suite-that-sources-the-guards-library-passes-against-the-forward"
# The pairing guard's suite sources the library and calls its loader; the
# vocabulary checker's, the check-table reader's and the acceptance
# tripwires' copy it beside the tool they drive.
for s in tdd-pairing-guard vocab check-table acceptance-tripwires; do
	suite_against_forward "tests/$s.test.sh"
done

banner "R1 each-remaining-callers-suite-passes-against-the-forward"
# The review's coordinator runs the slicer; the risk rule, the ruling
# recorder and the trace's outcome recorder read --areas.
for s in review-pr-output risk ruling outcome-recorder; do
	suite_against_forward "tests/$s.test.sh"
done

t_done
