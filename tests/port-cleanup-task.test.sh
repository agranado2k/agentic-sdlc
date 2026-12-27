#!/bin/sh
# tests/port-cleanup-task.test.sh — wave 5's lifecycle tools moved into the
# program: the worktree cleanup, the task contract, the catalogue check and
# the node-ts adapter's two mutation-delta scripts (PRD-18, T-129; port/R1,
# port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM DOES WHAT THE SH TOOLS DID (port/R3). `agentic-sdlc
#   worktree-cleanup`, `task`, `catalogue`, `mutation-delta` and
#   `mutation-delta-ci` take the sh tools' arguments and environment and give
#   their stdout, stderr and exit status byte for byte — AND their side
#   effects: the worktrees, branches and remote branches left, the root
#   checkout's head and status, the task state file and its mode, the forge
#   calls made (a recording `gh` stub), the mutation runner's calls (recording
#   `npx` and `pnpm` stubs) and what is left in the temporary directory. THE
#   REFERENCE is each sh tool as it was before the port: `scripts/` and
#   `adapters/node-ts/mutation/` at REF_COMMIT (main, T-115 landed, before
#   T-129), extracted with git into a scratch directory.
#
#   These tools change what they run on, so no case shares a fixture: each
#   side of each case builds its own, from the same builder, with fixed commit
#   dates and identities, so both sides hold the same commits under the same
#   ids. Each side's tools live OUTSIDE its fixture (two copies of the same
#   layout, `tools-ref` and `tools-prog`), so neither copy shows up as an
#   untracked file in a baseline the task contract hashes. The program is run
#   directly, AGENTIC_SDLC_SCRIPT naming the tool's file in its copy, as the
#   forward sets it. Each fixture's path is written `FX` and each tools copy's
#   `TOOLS` in every stream and in the side-effect snapshot before compare.
#
#   No network: the fixture's `origin` is a bare repository beside it, `gh`
#   is a stub that answers a squash-merged branch and records every call, and
#   the mutation runner is a stub that writes a canned report. Every mutation
#   policy the fixture holds is plain assignments: one that runs a command is
#   the policy-file parser's to refuse (docs/specs/port.md, ruling 8), not
#   this replay's.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh <tool>` gives what
#   the program run directly gives, on the same cases.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5, its mode unchanged (the CI caller executes mutation-delta.sh
#   directly); the inventory lists each `5 rust` and holds the tree; the
#   ticket's fragment names each moved tool, and the self-host suite is green.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each tool's own suite, the
#   adapters demo, the kit's cleanup wrapper (unchanged, still sh, wave 6) and
#   the suites of the tools' remaining callers run, unchanged, with the
#   program first on PATH, once the five files are the forward — so it is the
#   program those suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME and TMPDIR,
# no TRACE_*, GITHUB_*, MUTATION_CONFIG or WORKTREE_CLEANUP_* but the case's
# own, the stubs first on PATH, and git held below the scratch directory. The
# program is built here, from this tree, by tests/lib.sh's t_build_program: no
# cargo, or a failed build, FAILS every case naming why — never a skip.
# REF_COMMIT must be reachable: a shallow clone fails the reference banner,
# naming why. node and jq must be on PATH: the mutation report is formatted by
# node and the CI caller reads its event with jq.
#
# One banner per acceptance test, each named on T-129's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-cleanup-task.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=c1931d57a216301a5898778f9afe3dee4987893d
CLEANUP=scripts/worktree-cleanup.sh
TASK=scripts/task.sh
CATALOGUE=scripts/catalogue.sh
DELTA=adapters/node-ts/mutation/mutation-delta.sh
DELTA_CI=adapters/node-ts/mutation/mutation-delta-ci.sh
TOOLS="$CLEANUP $TASK $CATALOGUE $DELTA $DELTA_CI"
WRAPPER=scripts/worktree-cleanup.kit.sh
BASE_PATH=$PATH

# stem <path> — the file name minus `.sh`; the subcommand is the same here.
stem() { basename "$1" .sh; }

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
cat >"$HOMEDIR/.gitconfig" <<'EOF'
[user]
	name = Port Fixture
	email = fixture@example.invalid
[commit]
	gpgsign = false
[tag]
	gpgsign = false
[init]
	defaultBranch = main
[advice]
	detachedHead = false
EOF

# --- the stubs: the forge and the mutation runner --------------------------------
STUBS="$SCRATCH/stubs"
mkdir -p "$STUBS"
# gh — records each call (and a request body read from stdin) in GH_LOG.
# `pr list --head feat/squashed` answers a merged pull request; `api
# --paginate …/comments` answers GH_COMMENTS's file, or an empty list.
cat >"$STUBS/gh" <<'EOF'
#!/bin/sh
{ printf 'gh'; for a in "$@"; do printf ' [%s]' "$a"; done; echo; } >>"${GH_LOG:-/dev/null}"
case "$1 $2" in
"pr list")
	case " $* " in *" --head feat/squashed "*) echo 7 ;; esac ;;
"api --paginate")
	if [ -n "${GH_COMMENTS:-}" ]; then cat "$GH_COMMENTS"; else echo '[]'; fi ;;
"api --method")
	{ printf 'body: '; cat; echo; } >>"${GH_LOG:-/dev/null}" ;;
esac
exit 0
EOF
# npx / pnpm — the mutation runner: records the call and its directory in
# STUB_LOG, chatters on stderr, writes STRYKER_REPORT_SRC to
# STRYKER_REPORT_DEST when both are set, and exits STRYKER_EXIT.
for _s in npx pnpm; do
	cat >"$STUBS/$_s" <<EOF
#!/bin/sh
{ printf '$_s'; for a in "\$@"; do printf ' [%s]' "\$a"; done; printf ' in %s\n' "\$(pwd -P)"; } >>"\${STUB_LOG:-/dev/null}"
echo "stryker: pretending to mutate" >&2
if [ -n "\${STRYKER_REPORT_SRC:-}" ] && [ -n "\${STRYKER_REPORT_DEST:-}" ]; then
	mkdir -p "\$(dirname "\$STRYKER_REPORT_DEST")" && cp "\$STRYKER_REPORT_SRC" "\$STRYKER_REPORT_DEST"
fi
exit \${STRYKER_EXIT:-0}
EOF
done
chmod +x "$STUBS/gh" "$STUBS/npx" "$STUBS/pnpm"

# hermetic <cmd…> — the command with this suite's environment: the stubs then
# the program first on PATH, a scratch HOME, git never looking above the
# scratch directory, and none of the variables these tools read but what the
# case passes after it.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET -u TRACE_CONFIG \
		-u AGENTIC_SDLC_SCRIPT -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
		-u GITHUB_ACTIONS -u GITHUB_EVENT_PATH -u GITHUB_REPOSITORY -u GH_TOKEN -u GITHUB_TOKEN \
		-u MUTATION_CONFIG -u WORKTREE_CLEANUP_BASE -u WORKTREE_CLEANUP_POST_SYNC \
		-u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u CLAUDE_PROJECT_DIR \
		PATH="$STUBS:$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 AGENTIC_SDLC_FEED=off "$@"
}

# fixenv <cmd…> — a fixture-building command: the scratch HOME's identity and
# fixed dates, so both sides' commits carry the same ids.
fixenv() {
	env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE HOME="$HOMEDIR" GIT_CONFIG_NOSYSTEM=1 \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_AUTHOR_DATE='2026-11-01T12:00:00Z' \
		GIT_COMMITTER_DATE='2026-11-01T12:00:00Z' PATH="$STUBS:$NOPROG_PATH" "$@"
}
fg() { fixenv git "$@"; }

# --- the reference: the sh tools before the port --------------------------------
banner "Extract the sh tools as they were before the port"
REFTOOLS="$SCRATCH/tools-ref"
PROGTOOLS="$SCRATCH/tools-prog"
mkdir -p "$REFTOOLS" "$PROGTOOLS"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts adapters/node-ts/mutation | tar -x -C "$REFTOOLS"; then
	pass "scripts/ and adapters/node-ts/mutation/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for t in $TOOLS; do
	[ -f "$REFTOOLS/$t" ] && ! grep -q 'exec agentic-sdlc' "$REFTOOLS/$t" &&
		pass "the reference $t is an sh body" || fail "no sh body for $t at REF_COMMIT"
done
# This tree's side: the same layout, copied with modes kept.
(cd "$ROOT" && tar -cf - scripts adapters/node-ts/mutation) | (cd "$PROGTOOLS" && tar -xf -)
for c in node jq; do
	command -v "$c" >/dev/null 2>&1 && pass "$c is on PATH" ||
		fail "$c is not on PATH: the mutation cases cannot be judged without it"
done

WORK="$SCRATCH/work"
NOREPO="$SCRATCH/norepo"
mkdir -p "$WORK" "$NOREPO"

# ================================================================================
# The builders: each makes <dir>/repo (and what it needs beside it) afresh
# ================================================================================

# fc <repo> <subject> — stage everything and commit.
fc() { fg -C "$1" add -A && fg -C "$1" commit -q --allow-empty -m "$2"; }

# build_cleanup <dir> — a root checkout on main, behind its bare origin, with
# one linked worktree per reason the cleanup keeps or removes one: merged (its
# branch also left on origin), merged but dirty, merged but held by an open
# run, merged but the trace refusing to answer, unmerged, squash-merged (the
# gh stub's answer), fresh, detached, and one outside worktree/.
build_cleanup() {
	_o="$1/origin.git"
	_r="$1/repo"
	fg init -q --bare -b main "$_o"
	fg init -q -b main "$_r"
	mkdir -p "$_r/scripts"
	cat >"$_r/scripts/trace.sh" <<'EOF'
#!/bin/sh
# The fixture's trace: an open run on worktree/live's stack, a refusal for
# worktree/doubt, nothing for any other checkout.
[ "$1" = stack ] || exit 2
case $2 in
*/worktree/live) echo "20261101T120000Z-1-live" ;;
*/worktree/doubt) exit 3 ;;
esac
exit 0
EOF
	printf 'worktree/\n' >"$_r/.gitignore"
	printf 'base\n' >"$_r/a.txt"
	fc "$_r" "chore: the root"
	fg -C "$_r" remote add origin "$_o"
	fg -C "$_r" push -q -u origin main 2>/dev/null
	fg -C "$_r" remote set-head origin main >/dev/null
	_from=main
	for _b in merged dirty live doubt; do
		fg -C "$_r" worktree add -q "worktree/$_b" -b "feat/$_b" "$_from" 2>/dev/null
		printf '%s\n' "$_b" >"$_r/worktree/$_b/$_b.txt"
		fc "$_r/worktree/$_b" "feat: $_b"
		_from="feat/$_b"
	done
	fg -C "$_r" push -q origin feat/doubt:main feat/merged:feat/merged 2>/dev/null
	for _b in unmerged squashed; do
		fg -C "$_r" worktree add -q "worktree/$_b" -b "feat/$_b" main 2>/dev/null
		printf '%s\n' "$_b" >"$_r/worktree/$_b/$_b.txt"
		fc "$_r/worktree/$_b" "feat: $_b"
	done
	fg -C "$_r" worktree add -q worktree/fresh -b feat/fresh main 2>/dev/null
	fg -C "$_r" worktree add -q --detach worktree/detached main 2>/dev/null
	fg -C "$_r" worktree add -q "$1/elsewhere" -b feat/outside main 2>/dev/null
	printf 'scratch\n' >"$_r/worktree/dirty/untracked.txt"
}

# build_catalogue <dir> — a repository with two canonical skills, a copied
# runtime root, a helper script and a declaration naming every reference class.
build_catalogue() {
	_r="$1/repo"
	fg init -q -b main "$_r"
	mkdir -p "$_r/.agents/skills/alpha/notes" "$_r/.agents/skills/beta" "$_r/scripts" "$_r/docs" "$_r/src"
	printf -- '---\nname: alpha\n---\nAlpha.\n' >"$_r/.agents/skills/alpha/SKILL.md"
	printf 'alpha notes\n' >"$_r/.agents/skills/alpha/notes/REF.md"
	printf -- '---\nname: beta\n---\nBeta.\n' >"$_r/.agents/skills/beta/SKILL.md"
	mkdir -p "$_r/.claude"
	cp -R "$_r/.agents/skills" "$_r/.claude/skills"
	printf '#!/bin/sh\necho helper\n' >"$_r/scripts/helper.sh"
	printf 'an example\n' >"$_r/docs/example.md"
	printf 'int a;\n' >"$_r/src/a.c"
	cat >"$_r/scripts/catalogue.config" <<'EOF'
# The fixture's declaration.
catalogue|1
active|.agents/skills|identical
active|.claude/skills|identical
reference|executable|scripts/helper.sh
reference|optional|scripts/absent.sh
reference|optional|docs/example.md
reference|example|docs/example.md
reference|external|some-forge-tool
EOF
	fc "$_r" "chore: a catalogue"
}

# build_delta <dir> — a single-package node repository whose branch feat/x
# changes source, a test, a declaration file, the index, deletes a source file
# and edits a README; origin/main is main.
build_delta() {
	_r="$1/repo"
	fg init -q -b main "$_r"
	mkdir -p "$_r/packages/domain/src" "$_r/scripts"
	for _f in a b index; do printf 'export const %s = 1;\n' "$_f" >"$_r/packages/domain/src/$_f.ts"; done
	printf 'test a\n' >"$_r/packages/domain/src/a.test.ts"
	printf 'declare const x: 1;\n' >"$_r/packages/domain/src/x.d.ts"
	printf 'readme\n' >"$_r/README.md"
	printf 'reports/\n' >"$_r/.gitignore"
	cat >"$_r/scripts/mutation.config.sh" <<'EOF'
# The fixture's mutation policy: plain assignments only.
MUTATION_PKG_DIR='packages/domain'
MUTATION_PKG_NAME='domain'
MUTATION_SRC_RE='\.ts$'
MUTATION_SRC_EXCLUDE_RE='\.(test|spec)\.ts$|\.d\.ts$|(^|/)src/index\.ts$'
MUTATION_EXEC=''
MUTATION_REPORT='reports/mutation/mutation.json'
EOF
	fc "$_r" "chore: a node package"
	fg -C "$_r" update-ref refs/remotes/origin/main main
	fg -C "$_r" checkout -q -b feat/x
	printf 'export const a = 2;\n' >"$_r/packages/domain/src/a.ts"
	printf 'export const c = 3;\n' >"$_r/packages/domain/src/c.ts"
	printf 'test a2\n' >>"$_r/packages/domain/src/a.test.ts"
	printf 'declare const x: 2;\n' >"$_r/packages/domain/src/x.d.ts"
	printf 'export const index = 2;\n' >"$_r/packages/domain/src/index.ts"
	rm "$_r/packages/domain/src/b.ts"
	printf 'more\n' >>"$_r/README.md"
	fc "$_r" "feat: change the domain"
}

# The probe: one delta fixture, for the base commit the CI events name.
build_delta "$SCRATCH/probe"
DELTA_BASE=$(git -C "$SCRATCH/probe/repo" rev-parse main)

# ================================================================================
# Inputs shared by both sides, outside every fixture
# ================================================================================
CT="$WORK/contracts"
mkdir -p "$CT"
# contract <name> <record…> — a task contract file, one record a line.
contract() {
	_cn=$1
	shift
	printf '%s\n' "$@" >"$CT/$_cn"
}
PR_PHASES='phases|implementation technical-verification review delivery'
BODY="scope|the fixture
acceptance|it works
authorization|operator
provenance|T-1"
# small <name> <record…> — a small reviewed-pr implementation contract plus
# the records given (each a whole line, appended).
small() {
	_sn=$1
	shift
	contract "$_sn" 'task|1' 'kind|implementation' 'size|small' "$BODY" 'acceptance|it is tested' "$PR_PHASES" 'endpoint|reviewed-pr' "$@"
}
small valid
small preserve 'baseline|preserve'
small bad-baseline 'baseline|reset'
small exception 'exception|why' 'consequence|what'
small dup-kind 'kind|investigation'
small unknown-field 'colour|blue'
small empty-field 'scope|'
small pipe-value 'scope|a|b'
small tab-value "$(printf 'scope|a\tb')"
small malformed 'no pipe here'
contract no-schema 'kind|implementation'
contract bad-schema 'task|2' 'kind|implementation'
contract empty-file
for _m in kind size scope acceptance phases endpoint authorization provenance; do
	grep -v "^$_m|" "$CT/valid" >"$CT/missing-$_m"
done
sed 's/^kind|.*/kind|chore/' "$CT/valid" >"$CT/unknown-kind"
sed 's/^size|.*/size|huge/' "$CT/valid" >"$CT/unknown-size"
sed 's/^endpoint|.*/endpoint|merge/' "$CT/valid" >"$CT/unknown-endpoint"
sed 's/^phases|.*/phases|implementation  review/' "$CT/valid" >"$CT/phase-spacing"
sed 's/^phases|.*/phases| implementation/' "$CT/valid" >"$CT/phase-leading"
sed 's/^phases|.*/phases|implementation dancing/' "$CT/valid" >"$CT/phase-unknown"
sed 's/^phases|.*/phases|implementation implementation/' "$CT/valid" >"$CT/phase-duplicate"
sed 's/^phases|.*/phases|implementation technical-verification delivery/' "$CT/valid" >"$CT/phase-missing-review"
sed 's/^endpoint|.*/endpoint|artifact/' "$CT/valid" >"$CT/small-artifact"
sed -e 's/^endpoint|.*/endpoint|local-worktree/' -e 's/^phases|.*/phases|implementation technical-verification/' "$CT/valid" >"$CT/local-no-exception"
{ cat "$CT/local-no-exception"; printf 'exception|no forge\nconsequence|no review\n'; } >"$CT/local"
{ cat "$CT/local"; } | sed 's/^phases|.*/phases|implementation technical-verification delivery/' >"$CT/local-delivery"
contract wave 'task|1' 'kind|implementation' 'size|wave' "$BODY" 'phases|specification decomposition' 'endpoint|tickets'
contract wave-pr 'task|1' 'kind|implementation' 'size|wave' "$BODY" 'phases|specification decomposition' 'endpoint|reviewed-pr'
contract wave-impl 'task|1' 'kind|implementation' 'size|wave' "$BODY" 'phases|specification decomposition implementation' 'endpoint|tickets'
contract investigation 'task|1' 'kind|investigation' 'size|small' "$BODY" 'phases|investigation artifact' 'endpoint|artifact'
contract investigation-tickets 'task|1' 'kind|investigation' 'size|small' "$BODY" 'phases|investigation artifact' 'endpoint|tickets'
contract investigation-wave 'task|1' 'kind|investigation' 'size|wave' "$BODY" 'phases|specification decomposition investigation' 'endpoint|tickets'
contract read-only 'task|1' 'kind|read-only' 'size|small' "$BODY" 'phases|analysis artifact' 'endpoint|artifact'
contract report-only-review 'task|1' 'kind|report-only' 'size|small' "$BODY" 'phases|analysis artifact review' 'endpoint|artifact'
contract read-only-wave 'task|1' 'kind|read-only' 'size|wave' "$BODY" 'phases|analysis artifact' 'endpoint|tickets'
printf 'task|1\r\nkind|implementation\r\n' >"$CT/crlf"

# The mutation reports and policies.
cat >"$WORK/report-survivors.json" <<'EOF'
{"files":{"src/a.ts":{"mutants":[
{"status":"Killed","location":{"start":{"line":1,"column":1}},"mutatorName":"BooleanLiteral","replacement":"false"},
{"status":"Survived","location":{"start":{"line":1,"column":18}},"mutatorName":"ArithmeticOperator","replacement":"a   -   1"},
{"status":"NoCoverage","location":{"start":{"line":1,"column":7}},"mutatorName":"StringLiteral","replacement":"\"\""}]},
"src/c.ts":{"mutants":[{"status":"Timeout","location":{"start":{"line":1,"column":1}},"mutatorName":"BlockStatement","replacement":"{}"},
{"status":"Ignored","location":{"start":{"line":1,"column":1}},"mutatorName":"X"}]}}}
EOF
printf '{"files":{"src/a.ts":{"mutants":[{"status":"Killed","location":{"start":{"line":1,"column":1}},"mutatorName":"M"}]}}}\n' >"$WORK/report-killed.json"
cat >"$WORK/pnpm.config.sh" <<'EOF'
MUTATION_PKG_DIR='packages/domain'
MUTATION_PKG_NAME='domain'
MUTATION_EXEC='pnpm --filter %s exec'
EOF
printf "MUTATION_PKG_DIR=''\n" >"$WORK/empty.config.sh"
printf "MUTATION_PKG_DIR='packages/domain'\nMUTATION_SRC_RE='\\\\.ts\$'\n" >"$WORK/noexclude.config.sh"
# The CI caller's events and comment lists.
printf '{"action":"labeled","label":{"name":"bug"},"pull_request":{"number":7,"base":{"sha":"%s"},"labels":[{"name":"bug"},{"name":"mutation-check"}]}}\n' "$DELTA_BASE" >"$WORK/labeled-other.json"
printf '{"action":"labeled","label":{"name":"mutation-check"},"pull_request":{"number":7,"base":{"sha":"%s"},"labels":[{"name":"mutation-check"}]}}\n' "$DELTA_BASE" >"$WORK/labeled-check.json"
printf '{"action":"synchronize","pull_request":{"number":7,"base":{"sha":"%s"},"labels":[{"name":"mutation-check"}]}}\n' "$DELTA_BASE" >"$WORK/sync-label.json"
printf '{"action":"synchronize","pull_request":{"number":7,"base":{"sha":"%s"},"labels":[{"name":"bug"}]}}\n' "$DELTA_BASE" >"$WORK/sync-nolabel.json"
printf '{"action":"synchronize","pull_request":{"base":{"sha":"%s"},"labels":[{"name":"mutation-check"}]}}\n' "$DELTA_BASE" >"$WORK/no-number.json"
printf '{"action":"synchronize","pull_request":{"number":7,"labels":[{"name":"mutation-check"}]\n' >"$WORK/broken.json"
printf '[{"id":11,"body":"unrelated"},{"id":99,"body":"<!-- mutation-delta -->\\nold"}]\n' >"$WORK/comments-marker.json"
printf '[{"id":11,"body":"unrelated"},{"id":12,"body":null}]\n' >"$WORK/comments-none.json"

# ================================================================================
# The replay
# ================================================================================

# subst <text> — @FX@ the side's fixture directory, @REFTOOLS@ the reference
# tools, @WORK@ the shared inputs.
subst() {
	printf '%s' "$1" | sed -e "s#@FX@#$_sd_d#g" -e "s#@REFTOOLS@#$REFTOOLS#g" -e "s#@WORK@#$WORK#g"
}

# snapshot <dir> — every side effect these tools can have, as text.
snapshot() {
	for _sn_r in "$1/repo" "$1/origin.git"; do
		[ -d "$_sn_r" ] || continue
		echo "## refs ${_sn_r##*/}"
		fg -C "$_sn_r" for-each-ref --format='%(refname) %(objectname)' 2>&1
	done
	if [ -d "$1/repo/.git" ]; then
		echo "## head"
		fg -C "$1/repo" symbolic-ref -q HEAD 2>&1
		fg -C "$1/repo" rev-parse -q --verify HEAD 2>&1
		echo "## worktrees"
		fg -C "$1/repo" worktree list --porcelain 2>&1
		echo "## status"
		fg -C "$1/repo" status --porcelain --untracked-files=all --ignored 2>&1
		_sn_st="$1/repo/.git/agentic-sdlc"
		if [ -e "$_sn_st" ]; then
			echo "## task state"
			ls -A "$_sn_st"
			for _sn_f in "$_sn_st"/*; do
				[ -f "$_sn_f" ] || continue
				echo "-- ${_sn_f##*/} mode $(stat -c %a "$_sn_f" 2>/dev/null || stat -f %Lp "$_sn_f")"
				cat "$_sn_f"
			done
		fi
		_sn_rep="$1/repo/packages/domain/reports/mutation/mutation.json"
		[ -f "$_sn_rep" ] && echo "## report present"
	fi
	echo "## gh"
	cat "$1/gh.log"
	echo "## runner"
	cat "$1/stub.log"
	echo "## tmp"
	ls -A "$1/tmp"
}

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

# side_run <prefix> <ref|prog|fwd|kref|kprog> <tool> <args…> — one run of the
# tool on a fixture of its own: CASE_BUILD's builder, then CASE_PREP run in
# the repository, then the tool in CASE_CWD (the repository by default) with
# CASE_ENV's assignments (one a line). kref and kprog run the kit's cleanup
# wrapper of each copy instead of the tool.
side_run() {
	_sd_p=$1
	_sd_side=$2
	_sd_t=$3
	shift 3
	_sd_d="$_sd_p.fx"
	rm -rf "$_sd_d"
	mkdir -p "$_sd_d/tmp"
	: >"$_sd_d/gh.log"
	: >"$_sd_d/stub.log"
	[ -z "${CASE_BUILD:-}" ] || "$CASE_BUILD" "$_sd_d" >/dev/null 2>&1
	if [ -n "${CASE_PREP:-}" ]; then
		_sd_pc="$_sd_d/repo"
		[ -d "$_sd_pc" ] || _sd_pc=$_sd_d
		(cd "$_sd_pc" && fixenv TMPDIR="$_sd_d/tmp" sh -c "$(subst "$CASE_PREP")") >/dev/null 2>&1
	fi
	_sd_c=$(subst "${CASE_CWD:-@FX@/repo}")
	_sd_n=$#
	for _sd_a in "$@"; do set -- "$@" "$(subst "$_sd_a")"; done
	shift "$_sd_n"
	case $_sd_side in
	ref) set -- sh "$REFTOOLS/$_sd_t" "$@" ;;
	prog) set -- env AGENTIC_SDLC_SCRIPT="$PROGTOOLS/$_sd_t" "$BIN" "$(stem "$_sd_t")" "$@" ;;
	fwd) set -- sh "$PROGTOOLS/$_sd_t" "$@" ;;
	kref) set -- sh "$REFTOOLS/$WRAPPER" "$@" ;;
	kprog) set -- sh "$PROGTOOLS/$WRAPPER" "$@" ;;
	esac
	if [ -n "${CASE_ENV:-}" ]; then
		_sd_e=$(subst "$CASE_ENV")
		_sd_ifs=$IFS
		IFS='
'
		# shellcheck disable=SC2086
		set -- env $_sd_e "$@"
		IFS=$_sd_ifs
	fi
	run_to "$_sd_p" "$_sd_c" hermetic env GH_LOG="$_sd_d/gh.log" STUB_LOG="$_sd_d/stub.log" TMPDIR="$_sd_d/tmp" "$@"
	snapshot "$_sd_d" >"$_sd_p.state" 2>&1
	for _sd_f in "$_sd_p.out" "$_sd_p.err" "$_sd_p.state"; do
		sed -e "s#$_sd_d#FX#g" -e "s#$REFTOOLS#TOOLS#g" -e "s#$PROGTOOLS#TOOLS#g" "$_sd_f" >"$_sd_f.n" && mv "$_sd_f.n" "$_sd_f"
	done
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same streams, status and
# side effects.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" &&
		cmp -s "$1.state" "$2.state"
}

# differ <label> <a-name> <a> <b-name> <b> — the failure message for two runs.
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in out err state; do
		cmp -s "$3.$_df_s" "$5.$_df_s" && continue
		case $_df_s in state) _df_w="side effects" ;; *) _df_w="std$_df_s" ;; esac
		echo "        $2 $_df_w:"
		if [ "$_df_s" = state ]; then
			diff "$3.state" "$5.state" | sed 's/^/        > /' | head -12
		else
			show "$3.$_df_s"
			echo "        $4 $_df_w:"
			show "$5.$_df_s"
		fi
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
		pass "$(stem "$1"): $_pr_l (status $(cat "$SCRATCH/case$CASE_N.a.status"))"
		rm -rf "$SCRATCH/case$CASE_N.a.fx" "$SCRATCH/case$CASE_N.b.fx"
	else
		differ "$(stem "$1"): $_pr_l" "$PAIR_AN" "$SCRATCH/case$CASE_N.a" "$PAIR_BN" "$SCRATCH/case$CASE_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
}

# with <assignments…> -- <pair args…> — one case with CASE_* set for it alone.
NL='
'
with() {
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		case $1 in
		ENV=*) CASE_ENV="${CASE_ENV:+$CASE_ENV$NL}${1#ENV=}" ;;
		*) eval "CASE_${1%%=*}=\${1#*=}" ;;
		esac
		shift
	done
	shift
	pair "$@"
	unset CASE_ENV CASE_PREP CASE_CWD
}

# ================================================================================
# The cases
# ================================================================================
cleanup_cases() {
	REPLAYED=0
	CASE_BUILD=build_cleanup
	g=$CLEANUP
	with -- "every reason to keep or remove, the base fast-forwarded" $g
	with -- "the same, --dry-run" $g --dry-run
	with -- "an unknown argument" $g --force
	with -- "two arguments, the first --dry-run" $g --dry-run extra
	with CWD=@FX@/repo/worktree/unmerged -- "run from inside a linked worktree" $g
	with CWD=@FX@/repo/scripts -- "run from a subdirectory of the root" $g --dry-run
	with CWD="$NOREPO" -- "outside any git repository" $g
	with PREP='printf "edit\n" >>a.txt' -- "the root has tracked changes: no fast-forward" $g
	with PREP='printf "staged\n" >>a.txt && git add a.txt' -- "the root has staged changes" $g --dry-run
	with PREP='git checkout -q -b side' -- "the root is on another branch" $g
	with PREP='git merge -q --ff-only origin/main' -- "the root is already up to date" $g
	with PREP='git remote set-head origin -d' -- "origin has no HEAD symref: origin/main" $g
	with ENV=WORKTREE_CLEANUP_BASE=origin/nowhere -- "a base that does not exist" $g
	with ENV=WORKTREE_CLEANUP_BASE=origin/feat/merged -- "a base other than origin's HEAD" $g
	with "ENV=WORKTREE_CLEANUP_POST_SYNC=printf 'synced\\n' >post-sync.txt" -- "the base moved and a post-sync command is set" $g
	with "ENV=WORKTREE_CLEANUP_POST_SYNC=printf 'synced\\n' >post-sync.txt" -- "the same, --dry-run" $g --dry-run
	with ENV=WORKTREE_CLEANUP_POST_SYNC=false -- "a post-sync command that fails" $g
	with PREP='git merge -q --ff-only origin/main && git rm -q scripts/trace.sh && git commit -q -m "chore: no trace"' -- "no trace script in the root" $g
	with PREP='rm -rf worktree/merged' -- "a worktree whose directory is gone" $g
	with PREP='git -C worktree/unmerged checkout -q --detach' -- "a worktree detached after its branch" $g
	with PREP='git remote set-url origin @FX@/no-such-origin.git' -- "a fetch that fails" $g
	with ENV=TRACE_CONFIG=@FX@/trace.config.sh -- "TRACE_CONFIG passed through" $g --dry-run
}

catalogue_cases() {
	REPLAYED=0
	CASE_BUILD=build_catalogue
	g=$CATALOGUE
	with -- "the declared roots admitted" $g check .
	with -- "an absolute repository path" $g check @FX@/repo
	with CWD=@FX@/repo/src -- "a relative repository path from a subdirectory" $g check ..
	with PREP='cp scripts/catalogue.config alt.config' -- "an explicit declaration" $g check . alt.config
	with -- "a declaration that does not exist" $g check . nope.config
	with -- "a declaration spelled with the wrong case" $g check . scripts/Catalogue.config
	with -- "a declaration path that climbs" $g check . ../x
	with -- "a declaration path with a space" $g check . 'scripts/a b'
	with -- "no arguments" $g
	with -- "one argument" $g check
	with -- "another command" $g verify .
	with -- "four arguments" $g check . scripts/catalogue.config extra
	with -- "a repository that cannot be opened" $g check @FX@/nowhere
	with PREP='printf "changed\n" >>.claude/skills/alpha/SKILL.md' -- "a stale copy" $g check .
	with PREP='rm .claude/skills/beta/SKILL.md' -- "a copy missing a file" $g check .
	with PREP='printf "x\n" >.claude/skills/alpha/extra.md' -- "a copy with an extra file" $g check .
	with PREP='rm -rf .claude/skills/alpha/notes && printf "x\n" >.claude/skills/alpha/notes' -- "a copy whose directory is a file" $g check .
	with PREP='rm -rf .claude/skills/alpha && ln -s ../../.agents/skills/alpha .claude/skills/alpha' -- "a runtime root of per-skill links" $g check .
	with PREP='mv .agents/skills/beta .beta && ln -s ../../.beta .agents/skills/beta' -- "a linked canonical skill" $g check .
	with PREP='mkdir .agents/skills/gamma' -- "a skill directory with no SKILL.md" $g check .
	with PREP='rm -rf .agents/skills/alpha .agents/skills/beta' -- "an empty canonical catalogue" $g check .
	with PREP='mkfifo .agents/skills/alpha/pipe' -- "a canonical entry that is no regular file" $g check .
	with PREP='printf "x\n" >.agents/skills/alpha/.hidden && cp .agents/skills/alpha/.hidden .claude/skills/alpha/.hidden' -- "a hidden file in both roots" $g check .
	with PREP='printf "x\n" >".agents/skills/alpha/a b.md"' -- "a canonical file name with a space" $g check .
	with PREP='sed -i.bak "s/^catalogue|1/catalogue|2/" scripts/catalogue.config && rm scripts/catalogue.config.bak' -- "a first record that is not catalogue|1" $g check .
	with PREP='printf "active|.claude/skills|identical\n" >>scripts/catalogue.config' -- "a duplicate active root" $g check .
	with PREP='printf "active|.claude/skills|rewrite\n" >>scripts/catalogue.config' -- "an unsupported transformation" $g check .
	with PREP='printf "reference|vendored|x\n" >>scripts/catalogue.config' -- "an unknown reference class" $g check .
	with PREP='printf "mirror|x|y\n" >>scripts/catalogue.config' -- "an unknown declaration" $g check .
	with PREP='printf "active|.claude/skills\n" >>scripts/catalogue.config' -- "a record with two fields" $g check .
	with PREP='printf "active|a|b|c\n" >>scripts/catalogue.config' -- "a record with four fields" $g check .
	with PREP='printf "reference|executable|scripts/gone.sh\n" >>scripts/catalogue.config' -- "an executable reference that is missing" $g check .
	with PREP='printf "reference|executable|scripts\n" >>scripts/catalogue.config' -- "an executable reference that is a directory" $g check .
	with PREP='printf "reference|executable|../x.sh\n" >>scripts/catalogue.config' -- "an executable reference that climbs" $g check .
	with PREP='printf "catalogue|1\n" >scripts/catalogue.config' -- "no active roots declared" $g check .
	with PREP='printf "# nothing\n\n" >scripts/catalogue.config' -- "no catalogue version" $g check .
	with PREP='printf "catalogue|1\nactive|.claude/skills|identical" >scripts/catalogue.config' -- "a last record with no newline" $g check .
	with PREP='printf "catalogue|1\nactive|.missing|identical\n" >scripts/catalogue.config' -- "an active root that does not exist" $g check .
}

task_cases() {
	REPLAYED=0
	CASE_BUILD=build_catalogue
	g=$TASK
	START="sh @REFTOOLS@/$TASK start . $CT/valid"
	with -- "start a valid contract" $g start . "$CT/valid"
	with -- "start with an absolute repository path" $g start @FX@/repo "$CT/valid"
	with -- "status with no task started" $g status .
	with PREP="$START" -- "status of a started task" $g status .
	with PREP="$START" -- "start twice" $g start . "$CT/valid"
	with PREP="$START && git checkout -q -b other" -- "status on another branch" $g status .
	with PREP="$START && printf 'more\\n' >>.agents/skills/alpha/SKILL.md && printf 'more\\n' >>.claude/skills/alpha/SKILL.md" -- "status after the catalogue changed" $g status .
	with PREP="$START && printf 'more\\n' >>.claude/skills/alpha/SKILL.md" -- "status when the catalogue no longer admits" $g status .
	with PREP="$START && git checkout -q --detach" -- "status on a detached head" $g status .
	with PREP="$START && git worktree add -q ../wt2 -b wt2" -- "status from another worktree" $g status @FX@/wt2
	with PREP="mkdir -p .git/agentic-sdlc && printf 'garbage\\n' >.git/agentic-sdlc/task" -- "a malformed stored state" $g status .
	with PREP="mkdir -p .git/agentic-sdlc && printf 'worktree|/elsewhere\\nbranch|main\\ncatalogue-receipt|x\\n' >.git/agentic-sdlc/task" -- "a state that belongs to another worktree" $g status .
	with -- "no arguments" $g
	with -- "one argument" $g start
	with -- "start with no contract" $g start .
	with -- "status with an extra argument" $g status . extra
	with -- "an unknown command" $g resume .
	with -- "a repository that cannot be opened" $g status @FX@/nowhere
	with PREP='mkdir -p @FX@/plain' -- "a directory that is no git repository" $g status @FX@/plain
	with -- "a contract that does not exist" $g start . "$CT/nope"
	for c in no-schema bad-schema empty-file malformed empty-field pipe-value tab-value unknown-field dup-kind \
		missing-kind missing-size missing-scope missing-acceptance missing-phases missing-endpoint \
		missing-authorization missing-provenance bad-baseline unknown-kind unknown-size unknown-endpoint \
		exception phase-spacing phase-leading phase-unknown phase-duplicate phase-missing-review small-artifact \
		local-no-exception local local-delivery wave wave-pr wave-impl investigation investigation-tickets \
		investigation-wave read-only report-only-review read-only-wave crlf; do
		with -- "start the $c contract" $g start . "$CT/$c"
	done
	with PREP='printf "edit\n" >>src/a.c' -- "a dirty baseline with no preserve" $g start . "$CT/valid"
	with PREP='printf "edit\n" >>src/a.c && printf "new\n" >src/b.c && printf "staged\n" >>docs/example.md && git add docs/example.md' -- "a dirty baseline preserved" $g start . "$CT/preserve"
	with PREP='ln -s a.c src/link.c' -- "an untracked symlink, preserved" $g start . "$CT/preserve"
	with PREP='printf "x\n" >"src/a|b.c"' -- "an untracked path with a pipe, preserved" $g start . "$CT/preserve"
	with PREP='git checkout -q --detach' -- "start on a detached head" $g start . "$CT/valid"
	with PREP='git checkout -q --orphan fresh && git rm -rq --cached .' -- "start on a branch with no commit" $g start . "$CT/preserve"
	with PREP='printf "catalogue|2\n" >scripts/catalogue.config && git commit -qam "chore: break the declaration"' -- "start when the catalogue refuses" $g start . "$CT/valid"
	with PREP='mkdir -p @FX@/elsewhere && ln -s @FX@/elsewhere .git/agentic-sdlc' -- "a state directory that is a symlink" $g start . "$CT/valid"
}

delta_cases() {
	REPLAYED=0
	CASE_BUILD=build_delta
	g=$DELTA
	REP="ENV=STRYKER_REPORT_DEST=@FX@/repo/packages/domain/reports/mutation/mutation.json"
	with -- "--list against origin/main" $g --list
	with -- "--list against main" $g --list main
	with -- "--list, the base before the flag" $g main --list
	with "$REP" ENV=STRYKER_REPORT_SRC=@WORK@/report-survivors.json -- "a run with survivors" $g
	with "$REP" ENV=STRYKER_REPORT_SRC=@WORK@/report-killed.json -- "a run with every mutant killed" $g main
	with ENV=STRYKER_EXIT=1 -- "a run that writes no report" $g
	with "$REP" ENV=STRYKER_REPORT_SRC=@WORK@/report-survivors.json ENV=STRYKER_EXIT=3 -- "a run that fails but writes a report" $g
	with "$REP" ENV=STRYKER_REPORT_SRC=@WORK@/report-survivors.json ENV=MUTATION_CONFIG=@WORK@/pnpm.config.sh -- "a workspace runner from the policy's template" $g
	with ENV=MUTATION_CONFIG=@WORK@/noexclude.config.sh -- "a policy with no exclusions, defaults for the rest" $g --list
	with ENV=MUTATION_CONFIG=@WORK@/nope.config.sh -- "MUTATION_CONFIG that does not exist" $g --list
	with ENV=MUTATION_CONFIG=@WORK@/empty.config.sh -- "a policy with no package directory" $g --list
	with PREP='rm scripts/mutation.config.sh' -- "no policy anywhere" $g --list
	with -- "an unknown option" $g --verbose
	with -- "a base that names no commit" $g --list no-such-ref
	with PREP='git checkout -q main' -- "nothing changed on the branch" $g
	with CWD=@FX@/repo/packages -- "from a subdirectory" $g --list
	with CWD="$NOREPO" -- "outside any git repository" $g --list
	with PREP='git checkout -q --detach' -- "on a detached head" $g --list
}

delta_ci_cases() {
	REPLAYED=0
	CASE_BUILD=build_delta
	g=$DELTA_CI
	REP="ENV=STRYKER_REPORT_DEST=@FX@/repo/packages/domain/reports/mutation/mutation.json"
	SRC="ENV=STRYKER_REPORT_SRC=@WORK@/report-survivors.json"
	GR="ENV=GITHUB_REPOSITORY=acme/widgets"
	with -- "no event payload named" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-label.json -- "no repository named" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/labeled-other.json "$GR" -- "a labeled event that added another label" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-nolabel.json "$GR" -- "a pull request without the label" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/labeled-check.json "$GR" "$REP" "$SRC" ENV=GH_COMMENTS=@WORK@/comments-none.json -- "the label added: a new comment posted" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-label.json "$GR" "$REP" "$SRC" ENV=GH_COMMENTS=@WORK@/comments-marker.json -- "new commits on a labelled PR: the comment edited" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-label.json "$GR" ENV=STRYKER_EXIT=1 -- "a run that writes no report still comments" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/no-number.json "$GR" -- "a payload that names no pull request" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/broken.json "$GR" -- "a payload that is not JSON" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/absent.json "$GR" -- "a payload path with no file" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-label.json "$GR" ENV=MUTATION_CONFIG=@WORK@/nope.config.sh -- "the delta refusing its policy" $g
	with ENV=GITHUB_EVENT_PATH=@WORK@/sync-label.json "$GR" -- "arguments are ignored" $g extra args
}

# --- R3 ------------------------------------------------------------------------
PAIR_A=ref PAIR_AN="the sh tool" PAIR_B=prog PAIR_BN="the program"

banner "R3 the-programs-worktree-cleanup-does-what-the-sh-tool-did"
cleanup_cases
[ "$REPLAYED" -ge 20 ] && pass "$REPLAYED worktree-cleanup cases replayed" || fail "only $REPLAYED worktree-cleanup cases replayed"

banner "R3 the-programs-catalogue-does-what-the-sh-tool-did"
catalogue_cases
[ "$REPLAYED" -ge 35 ] && pass "$REPLAYED catalogue cases replayed" || fail "only $REPLAYED catalogue cases replayed"

banner "R3 the-programs-task-does-what-the-sh-tool-did"
task_cases
[ "$REPLAYED" -ge 60 ] && pass "$REPLAYED task cases replayed" || fail "only $REPLAYED task cases replayed"

banner "R3 the-programs-mutation-delta-does-what-the-sh-tool-did"
delta_cases
[ "$REPLAYED" -ge 18 ] && pass "$REPLAYED mutation-delta cases replayed" || fail "only $REPLAYED mutation-delta cases replayed"

banner "R3 the-programs-mutation-delta-ci-does-what-the-sh-tool-did"
delta_ci_cases
[ "$REPLAYED" -ge 12 ] && pass "$REPLAYED mutation-delta-ci cases replayed" || fail "only $REPLAYED mutation-delta-ci cases replayed"

banner "R3 each-tools-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
cleanup_cases
catalogue_cases
task_cases
delta_cases
delta_ci_cases

# --- R2 ------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# is_forward <path> — 0 when the tool's file is its shebang, comments, blanks
# and the one forward line.
is_forward() {
	_if_f="$ROOT/$1"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line "$(stem "$1")")" ]
}

banner "R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone"
for t in $TOOLS; do
	if is_forward "$t"; then
		pass "$t is the forward: one code line, the guarded exec"
	else
		fail "$t is not the forward — its sh body is still there"
	fi
	want_mode=$(git -C "$ROOT" ls-tree "$REF_COMMIT" -- "$t" | awk '{ print $1 }')
	got_mode=$(git -C "$ROOT" ls-files -s -- "$t" | awk '{ print $1 }')
	[ -n "$want_mode" ] && [ "$got_mode" = "$want_mode" ] &&
		pass "$t keeps its mode $want_mode, as before the port" ||
		fail "$t's mode is '${got_mode:-untracked}', it was '${want_mode:-?}' before the port"
done
# With no program, each forward prints its install line and exits 127. It
# runs outside any repository with no arguments, so an sh body still there
# stops on its own refusal instead.
for t in $TOOLS; do
	s=$(stem "$t")
	(cd "$NOREPO" && env -u GITHUB_EVENT_PATH -u GITHUB_REPOSITORY -u MUTATION_CONFIG PATH="$NOPROG_PATH" \
		HOME="$HOMEDIR" GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off sh "$ROOT/$t") \
		</dev/null >"$SCRATCH/absent-$s.out" 2>"$SCRATCH/absent-$s.err"
	st=$?
	want="x $s: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
	if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-$s.out" ] && [ "$(cat "$SCRATCH/absent-$s.err")" = "$want" ]; then
		pass "$t with no program: the one install line, exit 127"
	else
		fail "$t with no program: expected exit 127 and the one line '$want' (got exit $st)"
		sed 's/^/        | /' "$SCRATCH/absent-$s.err" | head -3
	fi
done

banner "R2 the-inventory-lists-each-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for t in $TOOLS; do
	grep -qx "$t 5 rust" "$INV" && pass "the inventory lists $t wave 5 rust" ||
		fail "the inventory does not list $t as '5 rust': $(grep "^$t " "$INV")"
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

banner "R2 the-fragment-names-each-moved-tool-and-self-host-is-green"
# None of the five is on VERSION's files: list today — each ships outside it,
# on the non-manifest footing VERSION's history notes describe — so the
# fragment owes a Moves: line only for one that is listed, and a Non-manifest:
# line naming every other, for the release's history note (ADR-0053).
FRAG="$ROOT/.unreleased/T-129.md"
if [ -f "$FRAG" ]; then
	pass ".unreleased/T-129.md is there"
else
	fail ".unreleased/T-129.md is missing: the port moves five shipped tools and lands unreleased (ADR-0053)"
fi
for t in $TOOLS; do
	if awk '/^files:/ { f = 1; next } f && /^  / { print substr($0, 3) }' "$ROOT/VERSION" | grep -qx "$t"; then
		[ -f "$FRAG" ] && grep -qx "Moves: $t" "$FRAG" &&
			pass "the fragment names the VERSION-listed $t on a Moves: line" ||
			fail "$t is VERSION-listed and the fragment has no 'Moves: $t' line"
	else
		[ -f "$FRAG" ] && grep -q "^Non-manifest: .*$t" "$FRAG" &&
			pass "the fragment names $t, which VERSION does not list, on a Non-manifest: line" ||
			fail "the fragment has no 'Non-manifest:' line naming $t"
	fi
done
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
fi

# --- R1 ------------------------------------------------------------------------
# all_forward — 0 when every tool's file is the forward; otherwise one fail
# naming the first that is not, for <what>.
all_forward() {
	for _af_t in $TOOLS; do
		if ! is_forward "$_af_t"; then
			fail "$1: $_af_t is not yet the forward, so it judges the sh body, not the program"
			return 1
		fi
	done
	return 0
}

# suite_against_forward <suite file> — the suite, unchanged, with the program
# first on PATH; it judges the program only once every tool's file is the
# forward.
suite_against_forward() {
	all_forward "$1" || return 0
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
for s in worktree-cleanup task catalogue; do
	suite_against_forward "tests/$s.test.sh"
done

banner "R1 the-adapters-demo-passes-against-the-forward"
suite_against_forward tests/adapters-demo.sh

banner "R1 the-kits-cleanup-wrapper-is-unchanged-and-works-through-the-forward"
if git -C "$ROOT" show "$REF_COMMIT:$WRAPPER" 2>/dev/null | cmp -s - "$ROOT/$WRAPPER"; then
	pass "$WRAPPER is byte for byte what it was before the port"
else
	fail "$WRAPPER changed in the port — the kit's cleanup wrapper keeps working unchanged"
fi
grep -qx "$WRAPPER 6 sh" "$INV" && pass "the inventory still lists $WRAPPER '6 sh'" ||
	fail "the inventory does not list $WRAPPER as '6 sh': $(grep "^$WRAPPER " "$INV")"
if all_forward "$WRAPPER"; then
	PAIR_A=kref PAIR_AN="the wrapper before the port" PAIR_B=kprog PAIR_BN="the wrapper through the forward"
	REPLAYED=0
	CASE_BUILD=build_cleanup
	with -- "every reason to keep or remove" "$CLEANUP"
	with -- "the same, --dry-run" "$CLEANUP" --dry-run
	with CWD=@FX@/repo/worktree/unmerged -- "from inside a linked worktree" "$CLEANUP" --dry-run
	with -- "an unknown argument" "$CLEANUP" --force
fi

banner "R1 each-remaining-callers-suite-passes-against-the-forward"
# The retrospective skill holds its root derivation to the cleanup's own
# spelling; the bootstrap demo stamps the cleanup into a consumer.
for s in retro-skill.test.sh kit-demo.sh; do
	suite_against_forward "tests/$s"
done

t_done
