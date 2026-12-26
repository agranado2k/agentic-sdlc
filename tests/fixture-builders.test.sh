#!/bin/sh
# tests/fixture-builders.test.sh — the harness's fixture builders as a SEAM.
#
# Every demo suite builds throwaway kits and consumers; tests/lib.sh now builds
# them one way. This suite pins what each builder promises — a .git-free kit
# copy with nested worktrees stripped, a repo with a fixture identity and every
# signing switch off, a two-tag history whose tags resolve to the two trees,
# and a consumer bootstrapped from a tree with one commit — and proves each can
# go red. The demo suites are the builders' oracle in the large: section D of
# tests/docs-demo.sh compares transcripts byte for byte.
#
# Usage: sh tests/fixture-builders.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init
KIT="$ROOT"

# ---------------------------------------------------------------------------
banner "1. t_kit_tree — a .git-free copy, nested worktrees stripped"
# ---------------------------------------------------------------------------
TREE="$SCRATCH/tree"
t_kit_tree "$KIT" "$TREE"
[ -f "$TREE/bootstrap.sh" ] && [ -f "$TREE/VERSION" ] && pass "the copy carries the kit's files" || fail "the copy is missing kit files"
[ ! -e "$TREE/.git" ] && pass "the copy has no .git" || fail "the copy carries a .git"
# A small repo with a worktree checked out INSIDE it — the kit's own
# convention — proves the copy drops it. The source is deliberately the
# LOGICAL scratch path: on macOS that is a symlink into /private, git reports
# the worktree by its physical path, and the builder must resolve the
# difference itself rather than leave it to every caller.
FAKEKIT="$SCRATCH/fakekit"
mkdir -p "$FAKEKIT"; printf 'root\n' >"$FAKEKIT/README.md"
t_git_identity "$FAKEKIT" t t@example.invalid
git -C "$FAKEKIT" add -A >/dev/null; git -C "$FAKEKIT" commit -q -m "root"
git -C "$FAKEKIT" worktree add -q "$FAKEKIT/worktree/nested" -b nested >/dev/null 2>&1
[ -f "$FAKEKIT/worktree/nested/README.md" ] || fail "the fixture's nested worktree was not created"
TREE2="$SCRATCH/tree2"
t_kit_tree "$FAKEKIT" "$TREE2"
[ -f "$TREE2/README.md" ] && [ ! -e "$TREE2/worktree/nested" ] && pass "a nested worktree is stripped from the copy" || fail "the nested worktree rode into the copy"
# The copy is what git would hand over (#690): tracked files with their working
# changes, plus untracked files nobody ignored — the work in progress a suite
# run is checking — and never an ignored directory, a tracked file deleted in
# the working tree, or anything else the checkout merely happens to hold.
printf '.trace/\nworktree/\n' >"$FAKEKIT/.gitignore"
printf 'gone\n' >"$FAKEKIT/deleted.txt"
git -C "$FAKEKIT" add -A >/dev/null; git -C "$FAKEKIT" commit -q -m "ignore and delete"
rm "$FAKEKIT/deleted.txt"
mkdir -p "$FAKEKIT/.trace/blobs"; printf 'trace\n' >"$FAKEKIT/.trace/blobs/big"
printf 'edited\n' >"$FAKEKIT/README.md"
printf 'fresh\n' >"$FAKEKIT/fresh.txt"
ln -s no-such-target "$FAKEKIT/dangling"
TREE3="$SCRATCH/tree3"
t_kit_tree "$FAKEKIT" "$TREE3" 2>"$SCRATCH/tree3.err"
[ ! -e "$TREE3/.trace" ] && pass "an ignored directory stays out of the copy" || fail "the ignored .trace/ rode into the copy"
[ "$(cat "$TREE3/README.md" 2>/dev/null)" = edited ] && pass "a tracked file arrives with its working change" || fail "the tracked file's working change is missing"
[ -f "$TREE3/fresh.txt" ] && pass "an untracked, unignored file arrives" || fail "an untracked, unignored file was left out"
[ ! -e "$TREE3/deleted.txt" ] && [ ! -s "$SCRATCH/tree3.err" ] &&
	pass "a tracked file deleted in the working tree is skipped in silence" ||
	fail "the deleted file arrived or the copy complained: $(cat "$SCRATCH/tree3.err")"
[ -L "$TREE3/dangling" ] && pass "a symlink whose target is missing arrives as a link" || fail "the dangling symlink was dropped from the copy"
# A source git cannot list is refused, never copied as an empty fixture that
# every assertion downstream would then misread.
NOTGIT="$SCRATCH/notgit"; mkdir -p "$NOTGIT"; printf 'x\n' >"$NOTGIT/file"
(t_kit_tree "$NOTGIT" "$SCRATCH/tree4") 2>/dev/null
[ $? -eq 2 ] && pass "a source git cannot list is refused with exit 2" || fail "a source git cannot list was copied as if it were a kit"
# The suites that copy the kit to build a fixture copy it through t_kit_tree,
# never `cp -R` of the whole checkout: that copy drags ignored build output
# (cargo's target/, the trace) into the fixture (T-195, T-205). Every suite is
# read for that copy, not a named list, so a suite added later is caught too
# (T-220); the named list is the suites that must build one.
copiers=0
for t in "$ROOT"/tests/*.sh; do
	if grep -qE 'cp -R "\$(KIT|ROOT)/\." ' "$t"; then
		fail "tests/${t##*/} copies the whole checkout with cp -R"
		copiers=$((copiers + 1))
	fi
done
[ "$copiers" -eq 0 ] && pass "no suite copies the whole checkout with cp -R"
for s in dogfood-optin.test.sh kit-demo.sh manifest.test.sh guards-demo.sh adapters-demo.sh \
	ai-review-template.test.sh docs-gate-advisory.test.sh adopt-demo.sh mutation-kit.test.sh \
	setup-demo.sh; do
	if grep -q 't_kit_tree "\$' "$ROOT/tests/$s"; then
		pass "tests/$s builds its kit copy with t_kit_tree"
	else
		fail "tests/$s builds no kit copy with t_kit_tree"
	fi
done

# ---------------------------------------------------------------------------
banner "2. t_git_identity — a repo that commits and tags anywhere"
# ---------------------------------------------------------------------------
R="$SCRATCH/ident"; mkdir -p "$R"
t_git_identity "$R" "Fixture Name" "fixture@example.invalid"
[ "$(git -C "$R" config user.name)" = "Fixture Name" ] && [ "$(git -C "$R" config user.email)" = "fixture@example.invalid" ] &&
	pass "identity set" || fail "identity not set"
[ "$(git -C "$R" config commit.gpgsign)" = "false" ] && [ "$(git -C "$R" config tag.gpgSign)" = "false" ] &&
	[ "$(git -C "$R" config tag.forceSignAnnotated)" = "false" ] &&
	pass "commit, tag and annotated-tag signing are off" || fail "a signing switch is still on"
[ "$(git -C "$R" config core.hooksPath)" = ".git/no-such-hooks" ] && pass "the machine's hooks are out of reach" || fail "hooks path not neutralised"
[ "$(git -C "$R" symbolic-ref --short HEAD)" = "main" ] && pass "the branch is main" || fail "the branch is not main"

# ---------------------------------------------------------------------------
banner "3. t_kit_history — two trees, two tags, each resolving to its tree"
# ---------------------------------------------------------------------------
OLD="$SCRATCH/old"; NEW="$SCRATCH/new"; mkdir -p "$OLD" "$NEW"
printf 'shared-layer: 0.1.0\n' >"$OLD/VERSION"; printf 'old\n' >"$OLD/only-old.txt"
printf 'shared-layer: 0.2.0\n' >"$NEW/VERSION"; printf 'new\n' >"$NEW/only-new.txt"
HIST="$SCRATCH/hist"
t_kit_history "$HIST" "$OLD" v0.1.0 "$NEW" v0.2.0
[ "$(git -C "$HIST" show v0.1.0:VERSION)" = "shared-layer: 0.1.0" ] && pass "v0.1.0 resolves to the old tree" || fail "v0.1.0 does not hold the old tree"
[ "$(git -C "$HIST" show v0.2.0:VERSION)" = "shared-layer: 0.2.0" ] && pass "v0.2.0 resolves to the new tree" || fail "v0.2.0 does not hold the new tree"
git -C "$HIST" cat-file -e v0.2.0:only-old.txt 2>/dev/null &&
	fail "the old tree's file survived into the new release — the replacement is not wholesale" ||
	pass "the new release does not carry the old tree's files"
[ "$(git -C "$HIST" rev-list --count HEAD)" = 2 ] && pass "exactly two commits" || fail "history has $(git -C "$HIST" rev-list --count HEAD) commits, not 2"
[ "$(git -C "$HIST" log --format=%s v0.1.0 -1)" = "release 0.1.0" ] && [ "$(git -C "$HIST" log --format=%s v0.2.0 -1)" = "release 0.2.0" ] &&
	pass "each release commit is titled after its tag, without the v" || fail "release commit subjects are not derived from the tags"

# ---------------------------------------------------------------------------
banner "4. t_consumer_from — bootstrapped from a tree, one commit"
# ---------------------------------------------------------------------------
CONS="$SCRATCH/consumer"
here=$(pwd)
t_consumer_from "$TREE" "$CONS" "Fixture Consumer" "consumer@example.invalid" --no-dogfood "Fixture Consumer" "A throwaway."
cd "$here" || exit 2
[ -f "$CONS/AGENTS.md" ] && grep -q "Fixture Consumer" "$CONS/AGENTS.md" && pass "bootstrap ran and stamped the manual" || fail "bootstrap did not stamp the manual"
[ ! -e "$CONS/bootstrap.sh" ] && pass "bootstrap deleted itself" || fail "bootstrap.sh survived"
[ "$(git -C "$CONS" rev-list --count HEAD)" = 1 ] && pass "one commit" || fail "the consumer has $(git -C "$CONS" rev-list --count HEAD) commits"
[ "$(git -C "$CONS" log -1 --format=%s)" = "chore: bootstrap from agentic-sdlc" ] && pass "the commit subject is the bootstrap's" || fail "unexpected commit subject"
# A source that still carries a .git (a kit clone, say) must not leak its
# history into the consumer: the copy drops it before the identity is set.
SRCREPO="$SCRATCH/srcrepo"; mkdir -p "$SRCREPO"; cp -R "$TREE/." "$SRCREPO/"
t_git_identity "$SRCREPO" t t@example.invalid
git -C "$SRCREPO" add -A >/dev/null; git -C "$SRCREPO" commit -q -m "first"; git -C "$SRCREPO" commit -q --allow-empty -m "second"
CONS2="$SCRATCH/consumer-from-repo"
t_consumer_from "$SRCREPO" "$CONS2" "Fixture Consumer" "consumer@example.invalid" --no-dogfood "Fixture Consumer" "A throwaway."
cd "$here" || exit 2
[ "$(git -C "$CONS2" rev-list --count HEAD)" = 1 ] && pass "a .git-bearing source leaves exactly one commit in the consumer" || fail "the source's history leaked into the consumer ($(git -C "$CONS2" rev-list --count HEAD) commits)"

# ---------------------------------------------------------------------------
banner "5. The budget's host fixtures — a fake host, no user manager, the uid's tasks"
# ---------------------------------------------------------------------------
# The dispatch suite and the suite-budget suite derive a budget against the
# same fake host and fall to the rlimit rung the same way; each builder is
# held to the files the dispatcher's derivation reads.
FH="$SCRATCH/fake-host"
t_fake_host "$FH" 10008 2141820
[ "$HOST" = "$FH" ] && [ "$SLICE" = "$FH/sys/fs/cgroup/user.slice/user-1000.slice" ] && pass "t_fake_host sets HOST and SLICE" || fail "t_fake_host set HOST='$HOST' SLICE='$SLICE'"
[ "$(cat "$FH/proc/self/cgroup")" = "0::/user.slice/user-1000.slice/session-1.scope" ] && pass "the process sits in the session scope under the user slice" || fail "unexpected cgroup line: $(cat "$FH/proc/self/cgroup")"
[ "$(cat "$SLICE/pids.max")" = 10008 ] && pass "the slice carries the task ceiling given" || fail "slice pids.max is $(cat "$SLICE/pids.max")"
[ "$(cat "$SLICE/session-1.scope/pids.max")" = max ] && [ "$(cat "$FH/sys/fs/cgroup/user.slice/pids.max")" = max ] && pass "the scope and user.slice carry none" || fail "the scope or user.slice carries a ceiling"
[ "$(cat "$SLICE/session-1.scope/cgroup.controllers")" = "cpu memory pids" ] && pass "both controllers are delegated to the process's own cgroup" || fail "cgroup.controllers is '$(cat "$SLICE/session-1.scope/cgroup.controllers")'"
grep -q '^MemAvailable:    2141820 kB$' "$FH/proc/meminfo" && pass "/proc/meminfo carries the MemAvailable given" || fail "meminfo lacks the MemAvailable given"
NUM="$SCRATCH/no-user-manager"
t_no_user_manager "$NUM"
if PATH="$NUM:$PATH" systemctl --user show --property=Version >/dev/null 2>&1; then
	fail "t_no_user_manager's systemctl answered — the ladder would not fall to rlimits"
else
	pass "t_no_user_manager's systemctl fails, so the ladder falls to rlimits"
fi
case "$(t_uid_tasks)" in
'' | *[!0123456789]*) fail "t_uid_tasks printed '$(t_uid_tasks)', not a whole number" ;;
*) pass "t_uid_tasks prints a whole number ($(t_uid_tasks))" ;;
esac

# ---------------------------------------------------------------------------
banner "Sourcing the lib pins collation — the environment does not decide an order"
# ---------------------------------------------------------------------------
# The probe runs in a subshell whose LC_ALL is a UTF-8 locale — the one that
# ignores a leading `.` and sorts `adapters/` before `.agents/` — then sources
# the lib and sorts. If the lib's pin is gone, the UTF-8 order comes back and
# this goes red. Skipped, and says so, where the locale is not installed.
if locale -a 2>/dev/null | grep -qi '^en_US\.utf-\?8$'; then
	# The lib path goes in as $0, not $1: tests/lib.sh derives its repo root
	# from $0, and `sh -c` with a placeholder there would point it nowhere.
	probe=$(LC_ALL=en_US.UTF-8 sh -c '. "$0"; printf ".agents/x\nadapters/y\n" | sort | head -n 1' "$KIT/tests/lib.sh" 2>/dev/null)
	[ "$probe" = ".agents/x" ] &&
		pass "after sourcing tests/lib.sh, .agents/ sorts before adapters/ even from a UTF-8 shell" ||
		fail "the collation pin is not effective: sorted '$probe' first under en_US.UTF-8"
else
	skip "en_US.UTF-8 is not installed — the collation pin is NOT held on this machine"
fi

# The trace's identity and policy variables are scrubbed the same way, and for
# the same reason: a kit session's hooks export TRACE_SESSION to every tool
# call, so a suite run inside one inherited it and the trace suite's emits
# carried a session its assertions did not expect — red for the operator,
# green in CI (#303). The probe exports every one of them, sources the lib,
# and lists what survived between two sentinels — so a source that failed
# prints nothing and goes red, rather than reading as "nothing survived".
probe=$(TRACE_SESSION=s TRACE_RUN=r TRACE_PARENT=p TRACE_DIR=/nowhere TRACE_CONFIG=/nowhere.sh TRACE_QUIET=1 TRACE_HARNESS=h TRACE_MODEL=m \
	sh -c '. "$0"; printf "sourced["; env | grep "^TRACE_" | sort | tr "\n" " "; printf "]"' "$KIT/tests/lib.sh" 2>/dev/null)
[ "$probe" = "sourced[]" ] &&
	pass "after sourcing tests/lib.sh, no TRACE_ identity or policy variable the caller exported survives" ||
	fail "the trace scrub is not effective: the sourced suite still sees $probe"

# ---------------------------------------------------------------------------
banner "A skip note under set -u does not kill the suite"
# ---------------------------------------------------------------------------
# note counts into SKIPPED, and every suite that calls it runs under set -u.
# A counter the suite never initialised killed the stop-hook suite at its
# first skip, on a host without a millisecond clock (#709) — and self-host,
# forge-broker, trace and nine more took the same path (#716). The probe
# sources the lib under set -u, takes the skip path once and prints the count
# between sentinels: an unbound counter dies before the closing one.
probe=$(AGENT_SUITE_BUDGET=off sh -u -c '. "$0"; note "probe skip" >/dev/null; printf "counted[%s]" "$SKIPPED"' "$KIT/tests/lib.sh" 2>/dev/null)
[ "$probe" = "counted[1]" ] &&
	pass "after sourcing tests/lib.sh under set -u, a note completes and counts one skip" ||
	fail "a note under set -u did not complete with SKIPPED=1 — the lib leaves the counter unbound: '$probe'"

# ---------------------------------------------------------------------------
banner "The two retired assertion families stay gone (#752)"
# ---------------------------------------------------------------------------
# runtime/R27.
# A merged family (t_run, LAST_*, assert_status, assert_out_*) and a split one
# (t_run_split, S_*, s_assert_*) are deleted from the test harness; this scan
# fails while any of their names is defined or called under tests/. Names are
# spelled from fragments so this file does not trip its own scan, and comment
# lines are skipped. The boundaries are bracket classes: POSIX ERE has no \b.
red() { (failures=0; "$@" >/dev/null 2>&1; [ "$failures" = 1 ]); }
_retired_pattern() {
	_r="t_""run" _l="LAST""_" _s="S""_" _a="assert_" _w='[A-Za-z0-9_]'
	printf '(^|[^A-Za-z0-9_])(%s|%s_split|%sOUT|%sSTATUS|%sOUT|%sERR|%sSTATUS|%sstatus|%sout_%s*|s_%s%s*)($|[^A-Za-z0-9_])' \
		"$_r" "$_r" "$_l" "$_l" "$_s" "$_s" "$_s" "$_a" "$_a" "$_w" "$_a" "$_w"
}
# retired_names <tests-dir> — file:line for every non-comment line using one.
retired_names() {
	grep -rnE "$(_retired_pattern)" "$1" 2>/dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | cut -d: -f1,2
}
_bait="$SCRATCH/752-retired"
mkdir -p "$_bait"
{
	printf '%s_%s_%s sh -c true\n' t run split
	printf '%s_%s() { :; }\n' assert out_has
	printf 'echo "$%s_%s"\n' S OUT
	printf '%s_%ss=1; expect_status 0 x; my_%s_%s=1\n' t run t run
} >"$_bait/bait.test.sh"
printf '# %s_%s mentioned in a comment only\n' t run >"$_bait/note.sh"
_hit=$(retired_names "$_bait" | tr '\n' ' ')
[ "$_hit" = "$_bait/bait.test.sh:1 $_bait/bait.test.sh:2 $_bait/bait.test.sh:3 " ] &&
	pass "a planted call, definition and register are caught; a longer name and a comment are not" ||
	fail "the scan missed the bait or flagged a non-use: '$_hit'"
_hit=$(retired_names "$KIT/tests")
[ -z "$_hit" ] && pass "no line under tests/ defines or calls a retired assertion name" ||
	fail "retired names still used: $(echo $_hit)"

# ---------------------------------------------------------------------------
banner "The expect_* family: t_exec keeps three registers, every expect_* goes red and green"
# ---------------------------------------------------------------------------
# runtime/R22, runtime/R23, runtime/R24 and runtime/R25.
# One family for every suite's claims (#749): t_exec fills T_OUT, T_ERR and
# T_STATUS apart; an expect_* that does not hold prints FAIL, counts exactly
# one failure and shows both streams — stdout under '>', stderr under '|'.
t_exec sh -c 'echo out; echo err >&2; exit 3'
[ "$T_OUT" = "out" ] && [ "$T_ERR" = "err" ] && [ "$T_STATUS" = 3 ] &&
	pass "t_exec keeps stdout, stderr and status apart" ||
	fail "t_exec mixed its registers: out='$T_OUT' err='$T_ERR' status=$T_STATUS"
t_exec sh -c 'exit 0' && pass "t_exec itself returns 0 whatever the command exits" || fail "t_exec returned non-zero"

# green <assertion…> — it passes: no failure counted, an ok line printed.
green() {
	_g=$( (failures=0; "$@"; echo "counted=$failures") 2>&1)
	case "$_g" in *"counted=0"*) case "$_g" in *"  ok "*) return 0 ;; esac ;; esac
	return 1
}
t_exec sh -c 'echo out; echo err >&2; exit 3'
for _case in \
	"expect_status|3|0" \
	"expect_out_is|out|nope" \
	"expect_out_has|ou|absent" \
	"expect_out_lacks|absent|out" \
	"expect_err_has|er|absent" \
	"expect_err_lacks|absent|err" \
	"expect_said|err|absent" \
	"expect_unsaid|absent|out"; do
	IFS='|' read -r _fn _ok _bad <<CASE
$_case
CASE
	green "$_fn" "$_ok" x && pass "$_fn passes when it holds" || fail "$_fn failed on '$_ok', which holds"
	red "$_fn" "$_bad" x && pass "$_fn fails when it does not hold" || fail "$_fn passed on '$_bad', which does not hold"
done
# expect_said / expect_unsaid read EITHER stream — the stdout needle as well as the stderr one.
green expect_said out x && pass "expect_said finds a needle on stdout too" || fail "expect_said missed a stdout needle"
red expect_unsaid err x && pass "expect_unsaid fails on a needle on stderr" || fail "expect_unsaid passed a stderr needle"
red expect_unsaid out x && pass "expect_unsaid fails on a needle on stdout" || fail "expect_unsaid passed a stdout needle"
# expect_resolved: status 0 AND exactly that stdout.
t_exec sh -c 'echo model-a; echo warn >&2'
green expect_resolved model-a x && pass "expect_resolved passes on status 0 and the exact answer" || fail "expect_resolved failed a right answer"
red expect_resolved model-b x && pass "expect_resolved fails on a wrong answer" || fail "expect_resolved passed a wrong answer"
t_exec sh -c 'echo model-a; exit 1'
red expect_resolved model-a x && pass "expect_resolved fails on a non-zero status" || fail "expect_resolved passed a non-zero status"
# expect_exit runs the command itself.
green expect_exit 3 x -- sh -c 'exit 3' && pass "expect_exit passes on the expected status" || fail "expect_exit failed the expected status"
red expect_exit 0 x -- sh -c 'exit 3' && pass "expect_exit fails on a wrong status" || fail "expect_exit passed a wrong status"
expect_exit 4 "expect_exit fills the registers" -- sh -c 'echo o; echo e >&2; exit 4'
[ "$T_OUT" = o ] && [ "$T_ERR" = e ] && pass "expect_exit leaves T_OUT and T_ERR for the next expect_*" || fail "expect_exit left out='$T_OUT' err='$T_ERR'"
# A call missing its '--' is a malformed assertion: it fails, and it empties the
# registers, so a later expect_* cannot pass on the previous command's output.
red expect_exit 3 x sh -c 'exit 3' && pass "expect_exit fails when the '--' is missing" || fail "expect_exit passed with no '--' before the command"
(failures=0; expect_exit 3 x sh -c 'exit 3' >/dev/null; [ -z "$T_OUT$T_ERR$T_STATUS" ]) &&
	pass "expect_exit with no '--' leaves no stale registers behind" ||
	fail "expect_exit with no '--' kept the previous command's registers"

# What a failure looks like: one FAIL line, stdout lines under '>', stderr under '|'.
t_exec sh -c 'printf "o1\no2\n"; printf "e1\ne2\n" >&2; exit 3'
_f=$( (failures=0; expect_status 0 "the label"; echo "counted=$failures") 2>&1)
[ "$(printf '%s\n' "$_f" | grep -c 'FAIL')" = 1 ] && printf '%s\n' "$_f" | grep -q 'FAIL.*the label' &&
	pass "a failing expect_* prints one FAIL line carrying its label" || fail "the failure did not print one labelled FAIL line: $_f"
printf '%s\n' "$_f" | grep -q 'counted=1$' && pass "a failing expect_* counts exactly one failure" || fail "the failure count was not 1: $_f"
for _l in '> o1' '> o2' '| e1' '| e2'; do
	printf '%s\n' "$_f" | grep -qx "[[:space:]]*$_l" && pass "the dump shows '$_l'" || fail "the dump lacks '$_l': $_f"
done

# ---------------------------------------------------------------------------
banner "Only the test harness defines an assertion (#749)"
# ---------------------------------------------------------------------------
# runtime/R26.
# A suite that redefines one of tests/lib.sh's assertions shadows it, and its
# claims then rest on a copy nobody drives red (kit-demo's assert_out_lacks did).
# shadowed_assertions <tests-dir> — prints file:name for every function defined
# under <tests-dir>, outside lib.sh, that carries an assertion's name from lib.sh.
_assertion_names=$(sed -n -e 's/^\([a-z_]*assert_[a-z_]*\)() *{.*/\1/p' -e 's/^\(expect_[a-z_]*\)() *{.*/\1/p' "$KIT/tests/lib.sh")
shadowed_assertions() {
	grep -rnE '^[[:space:]]*[a-z_]+[[:space:]]*\(\)' "$1" 2>/dev/null |
		while IFS= read -r _hit; do
			_file=${_hit%%:*}
			[ "${_file##*/}" = lib.sh ] && continue
			_name=$(printf '%s\n' "${_hit#*:*:}" | sed 's/^[[:space:]]*\([a-z_]*\).*/\1/')
			printf '%s\n' "$_assertion_names" | grep -qx -- "$_name" && printf '%s:%s\n' "${_file#"$1"/}" "$_name"
		done
}
printf '%s\n' "$_assertion_names" | grep -qx expect_said && printf '%s\n' "$_assertion_names" | grep -qx assert_file_has &&
	pass "the scan reads both families' names out of tests/lib.sh" || fail "the scan read no assertion names: '$_assertion_names'"
_bait="$SCRATCH/749-shadow"
mkdir -p "$_bait/nested"
printf '%s_%s() { :; }\n' assert file_has >"$_bait/nested/bait.test.sh"
printf '%s_%s() { :; }\n' expect said >"$_bait/lib.sh"
_shadow=$(shadowed_assertions "$_bait")
[ "$_shadow" = "nested/bait.test.sh:assert_file_has" ] &&
	pass "a planted redefinition is caught, lib.sh's own definitions are not" || fail "the scan missed the bait or flagged lib.sh: '$_shadow'"
_shadow=$(shadowed_assertions "$KIT/tests")
[ -z "$_shadow" ] && pass "no file under tests/ but the test harness defines an assertion" ||
	fail "these files redefine a test-harness assertion: $(echo $_shadow)"

# ---------------------------------------------------------------------------
banner "Suite scratch names itself, and stale scratch is swept (#221)"
# ---------------------------------------------------------------------------
# A suite killed at its budget (#209) dies before its trap, by design, so its
# scratch survives it — and `mktemp -d` with no template names that survivor
# `tmp.XXXXXX`, which nobody can distinguish from anyone else's. The 0.20.0
# wave left 83 of them on one host in a day. The dispatcher already solved
# this one layer down (#210): a named prefix, and a sweep of what is older
# than a run could plausibly be. This is the same answer for the harness.
[ "$T_SCRATCH_PREFIX" = 'kit-suite.' ] &&
	pass "the harness names its scratch prefix, and it is the literal the checklist tells an operator to look for" ||
	fail "the prefix is '$T_SCRATCH_PREFIX', not the 'kit-suite.' every document names"
case "$SCRATCH" in
*/"$T_SCRATCH_PREFIX"*) pass "this suite's own scratch carries it: $(basename "$SCRATCH")" ;;
*) fail "this suite's scratch is '$(basename "$SCRATCH")', which the prefix cannot find" ;;
esac
# The prefix is the `-name` of a `find … -exec rm -rf` on a shared directory,
# so it is a CONSTANT and not a seam: an override would put that removal
# behind an environment variable, where `*` matches everything in $TMPDIR.
grep -q "^T_SCRATCH_PREFIX='kit-suite\.'$" "$T_ROOT/tests/lib.sh" &&
	pass "…and it is assigned as a constant, not read from the environment" ||
	fail "T_SCRATCH_PREFIX is overridable — an environment variable now decides what rm -rf matches"

# The acceptance case, run for real: kill a suite with a signal it cannot trap
# and look at what is left by NAME alone. $0 is set to a path under tests/ so
# the harness derives its own root exactly as it does for a real suite — no
# widened seam, and nothing written into the tree.
KILL_BODY='. "$(dirname "$0")/lib.sh"; t_init; echo "$SCRATCH" > "$VICTIM_OUT"; kill -9 $$'
mkdir -p "$SCRATCH/tmproot"
VICTIM_OUT="$SCRATCH/victim-path" TMPDIR="$SCRATCH/tmproot" \
	sh -c "$KILL_BODY" "$T_ROOT/tests/killme" >/dev/null 2>&1
VICTIM=$(cat "$SCRATCH/victim-path" 2>/dev/null)
if [ -n "$VICTIM" ] && [ -d "$VICTIM" ]; then
	case "$(basename "$VICTIM")" in
	"$T_SCRATCH_PREFIX"*) pass "a suite killed with SIGKILL leaves scratch identifiable by name alone" ;;
	*) fail "the killed suite left '$(basename "$VICTIM")' — anonymous, exactly the state #221 is about" ;;
	esac
else
	fail "the killed suite left nothing to identify (victim='$VICTIM')"
fi

# THE SWEEP, and the three predicates that make it safe on a shared /tmp. The
# fixtures are the dispatcher's (tests/agent-dispatch.test.sh), because this is
# its mechanism one layer up and a weaker set here would be a weaker claim.
SWEEPROOT="$SCRATCH/sweeproot"
mkdir -p "$SWEEPROOT"
OLDDIR="$SWEEPROOT/${T_SCRATCH_PREFIX}oldone"
FRESHDIR="$SWEEPROOT/${T_SCRATCH_PREFIX}freshone"
STRANGER="$SWEEPROOT/tmp.somebodyelse"
NESTED="$OLDDIR/nested/deeper"
PLAINFILE="$SWEEPROOT/${T_SCRATCH_PREFIX}notadirectory"
LINKTARGET="$SCRATCH/link-target"
EVILLINK="$SWEEPROOT/${T_SCRATCH_PREFIX}evil"
mkdir -p "$FRESHDIR" "$STRANGER" "$NESTED" "$LINKTARGET"
: >"$LINKTARGET/precious"
: >"$PLAINFILE"
ln -s "$LINKTARGET" "$EVILLINK"
# Older than the age, by an hour rather than a month: a 30-day fixture would
# pass a sweep whose threshold had drifted to a week.
_old_stamp=$(date -d '25 hours ago' +%Y%m%d%H%M 2>/dev/null || echo 202001010000)
touch -t "$_old_stamp" "$OLDDIR" 2>/dev/null || touch -t 202001010000 "$OLDDIR"
# The plain file and the symlink are aged TOO. Left fresh, the age predicate
# would exclude them on its own and `-type d` could be deleted without any
# assertion noticing — the mutant that proved it.
touch -t "$_old_stamp" "$PLAINFILE" 2>/dev/null || touch -t 202001010000 "$PLAINFILE"
touch -h -t "$_old_stamp" "$EVILLINK" 2>/dev/null || touch -h -t 202001010000 "$EVILLINK" 2>/dev/null || :
# And the symlink's TARGET is aged as well. Left fresh, a sweep that followed
# links (`find -L`) would resolve the link to a fresh directory and skip it on
# age alone — the physical walk would be deletable without a failing check.
touch -t "$_old_stamp" "$LINKTARGET" 2>/dev/null || touch -t 202001010000 "$LINKTARGET"
# Driven through t_init, not by calling the sweep directly: acceptance line 2
# is that a LATER SUITE removes it, and the wiring is half of that claim.
_sweep_err="$SCRATCH/sweep-err"
( TMPDIR="$SWEEPROOT" HOME="$HOME" sh -c '. "$(dirname "$0")/lib.sh"; t_init' \
	"$T_ROOT/tests/sweeper" ) 2>"$_sweep_err" >/dev/null
_sweep_msg=$(cat "$_sweep_err")
[ -d "$OLDDIR" ] && fail "a later suite left scratch older than the sweep age" ||
	pass "a later suite's t_init removes scratch older than the sweep age"
[ -d "$FRESHDIR" ] && pass "…and leaves fresh scratch alone — a suite may still be running in it" ||
	fail "the sweep removed fresh scratch, which could be a running suite's"
[ -d "$STRANGER" ] && pass "…and never touches a directory without the prefix" ||
	fail "the sweep removed 'tmp.somebodyelse' — it is not ours to remove"
[ -f "$PLAINFILE" ] && pass "…nor a plain FILE carrying the prefix — -type d is what keeps it a directory sweep" ||
	fail "the sweep removed a plain file: -type d is missing or ineffective"
[ -L "$EVILLINK" ] && pass "…nor a symlink carrying the prefix — the walk is physical" ||
	fail "the sweep removed a symlink — it followed or matched one, which -type d must prevent"
[ -f "$LINKTARGET/precious" ] && pass "…and what such a symlink POINTS AT survives, which is the whole point" ||
	fail "the sweep followed a planted symlink and removed its target"
case "$_sweep_msg" in
*swept*) pass "…and says on stderr what it removed" ;;
*) fail "the sweep removed scratch silently: '$_sweep_msg'" ;;
esac

# A DEAD OWNER IS SWEPT NOW, A LIVE ONE NEVER (#676). Two OOM-killed suites
# left ~900 MB of scratch that the day-long age kept, and the quota'd /tmp
# refused every session's writes until it was swept by hand. Scratch names
# its owning process, so the next suite to start tells dead from live.
OWNROOT="$SCRATCH/ownroot"
mkdir -p "$OWNROOT"
# The real thing first: a suite killed with SIGKILL, minutes old at most.
VICTIM_OUT="$SCRATCH/victim2-path" TMPDIR="$OWNROOT" \
	sh -c "$KILL_BODY" "$T_ROOT/tests/killme" >/dev/null 2>&1
VICTIM2=$(cat "$SCRATCH/victim2-path" 2>/dev/null)
[ -n "$VICTIM2" ] && [ -d "$VICTIM2" ] ||
	fail "the second killed suite left no scratch to sweep (victim='$VICTIM2')"
# A live owner, by name — this suite's own process — and aged past the sweep
# age, so the age rule alone would take it.
_own_tok=$(t_scratch_owner) || fail "t_scratch_owner printed no owner token"
LIVEDIR="$OWNROOT/${T_SCRATCH_PREFIX}${_own_tok}.livexx"
mkdir -p "$LIVEDIR"
touch -t "$_old_stamp" "$LIVEDIR" 2>/dev/null || touch -t 202001010000 "$LIVEDIR"
# A fresh directory with no recorded owner: the age rule still holds it.
UNOWNED="$OWNROOT/${T_SCRATCH_PREFIX}legacy"
mkdir -p "$UNOWNED"
# A dead owner in ANOTHER pid namespace is not ours to judge — kill -0 there
# answers about some other process.
sh -c 'exit 0' &
_dead=$!
wait "$_dead"
FOREIGN="$OWNROOT/${T_SCRATCH_PREFIX}${_dead}-1.foreign"
mkdir -p "$FOREIGN"
# A token that only LOOKS like an owner — a pid with a letter in it — names no
# process, so it is left to the age rule; a probe on it would answer "dead".
MALFORMED="$OWNROOT/${T_SCRATCH_PREFIX}1x-${_own_tok#*-}.malformed"
mkdir -p "$MALFORMED"
_own_err="$SCRATCH/own-err"
( TMPDIR="$OWNROOT" sh -c '. "$(dirname "$0")/lib.sh"; t_init' \
	"$T_ROOT/tests/sweeper" ) 2>"$_own_err" >/dev/null ||
	fail "the sweeping suite itself failed — the cases below would mislead: $(cat "$_own_err")"
[ -n "$VICTIM2" ] && [ ! -d "$VICTIM2" ] &&
	pass "a killed suite's fresh scratch is removed at the next start — its owner is gone" ||
	fail "a killed suite's scratch survived the next start (owner dead, age irrelevant): '$VICTIM2'"
[ -d "$LIVEDIR" ] && pass "…and a LIVE owner's scratch is kept, however old" ||
	fail "the sweep removed scratch whose owner process is still running"
[ -d "$UNOWNED" ] && pass "…and fresh scratch with no recorded owner is left to the age rule" ||
	fail "the sweep removed fresh scratch whose owner it could not name"
[ -d "$FOREIGN" ] && pass "…and an owner recorded in another pid namespace is left to the age rule" ||
	fail "the sweep judged a process in another pid namespace dead by this one's kill -0"
# A dead owner's scratch the sweeping user does not own is not judged dead:
# signal 0 on another user's pid fails as if it were gone. The sweep is run
# under an `id` that answers another uid, so this directory is "not ours".
NOTMINE="$OWNROOT/${T_SCRATCH_PREFIX}${_dead}-${_own_tok#*-}.notmine"
mkdir -p "$NOTMINE" "$SCRATCH/fakeid"
printf '#!/bin/sh\necho 99999\n' >"$SCRATCH/fakeid/id"
chmod +x "$SCRATCH/fakeid/id"
( PATH="$SCRATCH/fakeid:$PATH" TMPDIR="$OWNROOT" sh -c '. "$(dirname "$0")/lib.sh"; t_init' \
	"$T_ROOT/tests/sweeper" ) >/dev/null 2>&1
[ -d "$NOTMINE" ] && pass "…and a dead owner's scratch under another uid is left to the age rule" ||
	fail "the sweep removed scratch it does not own on a signal-0 failure that may only mean another user's process"
[ -d "$MALFORMED" ] && pass "…and a malformed owner token is left to the age rule, never probed" ||
	fail "the sweep removed fresh scratch whose owner token is not a pid"
case "$(cat "$_own_err")" in
*'owner process is gone'*) pass "…and says on stderr what it removed, and why" ;;
*) fail "the owner sweep was silent: '$(cat "$_own_err")'" ;;
esac

# One variable, one default, validated before it reaches arithmetic, and
# documented where a reader of the harness meets it.
[ "$T_SCRATCH_SWEEP_DAYS" = 1 ] && pass "the sweep age is one variable with a kit default of 1 day" ||
	fail "T_SCRATCH_SWEEP_DAYS is '$T_SCRATCH_SWEEP_DAYS', not the documented default"
for _bad in 0 08 'a[$(echo INJECTED)]'; do
	_got=$(T_SCRATCH_SWEEP_DAYS="$_bad" sh -c '. "$(dirname "$0")/lib.sh" >/dev/null 2>&1; printf "%s" "$T_SCRATCH_SWEEP_DAYS"' "$T_ROOT/tests/ageprobe" 2>/dev/null)
	[ "$_got" = 1 ] && pass "T_SCRATCH_SWEEP_DAYS='$_bad' is refused and falls back to 1" ||
		fail "T_SCRATCH_SWEEP_DAYS='$_bad' became '$_got' — it reaches \$(( )) unvalidated"
done
grep -q 'T_SCRATCH_SWEEP_DAYS' "$T_ROOT/tests/lib.sh" &&
	grep -q "$T_SCRATCH_PREFIX" "$T_ROOT/tests/lib.sh" &&
	pass "the harness header names both" || fail "the harness does not document its own scratch"

# Every suite that makes the prefixed scratch makes it through t_scratch, so
# it is named for its owner and sweeps at start (#676): a suite that spells
# the template by hand makes owner-less scratch the age rule keeps for a day.
# The pattern is split so this suite's own line never matches it.
_hand_pat='T_SCRATCH_PREFIX''}XXXXXX'
_handmade=''
for f in "$T_ROOT"/tests/*.sh; do
	case ${f##*/} in lib.sh) continue ;; esac
	grep -qF "$_hand_pat" "$f" && _handmade="$_handmade ${f##*/}"
done
[ -z "$_handmade" ] && pass "every suite makes its prefixed scratch through t_scratch, named for its owner" ||
	fail "these build kit-suite scratch by hand, with no owner in its name:$_handmade"

# EVERY suite goes through the harness or carries the prefix. DEFAULT-DENY:
# enumerating the anonymous spellings let `mktemp --directory` and `mktemp -dq`
# through, so what is required is a template rooted in a variable — anything
# else is anonymous by some spelling.
_anon=''
for f in "$T_ROOT"/tests/*.sh; do
	b=$(basename "$f")
	[ "$b" = lib.sh ] && continue
	# Only a CALL counts — `$(mktemp …)`. Prose that merely names the command,
	# including this suite's own fail message, is not a call.
	while IFS= read -r _line; do
		case "$_line" in
		'') continue ;;
		*'\$(mktemp'*) continue ;;
		*'"$'*) continue ;;
		*) _anon="$_anon $b:${_line%%:*}" ;;
		esac
	done <<EOF
$(grep -n '\$(mktemp' "$f" | grep -v '^[0-9]*:[[:space:]]*#')
EOF
done
[ -z "$_anon" ] && pass "every mktemp under tests/ carries a template rooted in a variable" ||
	fail "these call mktemp with no variable-rooted template:$_anon"

# ---------------------------------------------------------------------------
banner "t_install_stubs — uname, wget and curl with no network (T-108)"
# ---------------------------------------------------------------------------
IST="$SCRATCH/install-stubs"
t_install_stubs "$IST/bin"
mkdir -p "$IST/rel"
printf 'payload\n' >"$IST/rel/file-a"
: >"$IST/log"
_ist() { STUB_LOG="$IST/log" STUB_RELEASE="$IST/rel" STUB_TAG=v1.2.3 "$@"; }
[ "$(STUB_UNAME_S=Plan9 STUB_UNAME_M=mips "$IST/bin/uname" -s) $(STUB_UNAME_M=mips "$IST/bin/uname" -m)" = "Plan9 mips" ] &&
	pass "uname answers STUB_UNAME_S and STUB_UNAME_M" || fail "uname ignored STUB_UNAME_S / STUB_UNAME_M"
[ "$("$IST/bin/uname" -s)" = "$(uname -s)" ] && pass "uname with nothing set is the real one" ||
	fail "uname with nothing set is not the real one"
_ist "$IST/bin/wget" https://example.invalid/x 2>/dev/null && fail "wget succeeded" || pass "wget always fails"
# Every uname form install.sh or a suite may ask: -m and -p are the machine,
# -sm and -ms both print the OS then the machine — the real uname's fixed
# order, whatever order the flags come in — and no argument is the OS.
_isu() { STUB_UNAME_S=Plan9 STUB_UNAME_M=mips "$IST/bin/uname" "$@"; }
[ "$(_isu -m)" = mips ] && [ "$(_isu -p)" = mips ] && pass "uname -m and -p answer STUB_UNAME_M" ||
	fail "uname -m / -p answered '$(_isu -m)' / '$(_isu -p)', not mips"
[ "$(_isu -sm)" = "Plan9 mips" ] && pass "uname -sm prints the OS then the machine" ||
	fail "uname -sm printed '$(_isu -sm)', not 'Plan9 mips'"
[ "$(_isu -ms)" = "Plan9 mips" ] && pass "uname -ms prints the OS then the machine, as the real one does" ||
	fail "uname -ms printed '$(_isu -ms)', not 'Plan9 mips' — the real uname prints the OS first"
[ "$(_isu)" = Plan9 ] && pass "uname with no argument answers STUB_UNAME_S" ||
	fail "uname with no argument printed '$(_isu)', not Plan9"
[ "$("$IST/bin/uname" -m)" = "$(uname -m)" ] && [ "$("$IST/bin/uname" -ms)" = "$(uname -ms)" ] &&
	[ "$("$IST/bin/uname")" = "$(uname)" ] && [ "$("$IST/bin/uname" -a)" = "$(uname -a)" ] &&
	pass "uname -m, -ms, no argument and any other form with nothing set are the real one" ||
	fail "an unset uname form is not the real one"
: >"$IST/log"
_ist "$IST/bin/wget" -q -O out https://example.invalid/x 2>/dev/null
[ "$?" = 1 ] && grep -qx 'wget -q -O out https://example.invalid/x' "$IST/log" &&
	pass "wget logs its arguments and exits 1" || fail "wget did not log its arguments or exit 1"
_ist "$IST/bin/curl" -fsSL -o "$IST/got" https://github.com/o/r/releases/download/v1.2.3/file-a &&
	cmp -s "$IST/got" "$IST/rel/file-a" && grep -qx 'fetched file-a' "$IST/log" &&
	pass "curl serves a release file at STUB_TAG and logs it fetched" || fail "curl did not serve file-a"
_ist "$IST/bin/curl" -fsSL https://github.com/o/r/releases/latest/download/file-a >"$IST/stdout" &&
	cmp -s "$IST/stdout" "$IST/rel/file-a" && pass "curl serves releases/latest/download/<file> on stdout with no -o" ||
	fail "curl did not serve the latest release's file on stdout"
mkdir -p "$IST/odir"
_ist "$IST/bin/curl" -fsSLO --output-dir "$IST/odir" https://github.com/o/r/releases/download/v1.2.3/file-a &&
	cmp -s "$IST/odir/file-a" "$IST/rel/file-a" && pass "curl -O --output-dir writes the file under its own name" ||
	fail "curl -O did not write file-a under --output-dir"
: >"$IST/log"
_ist "$IST/bin/curl" -fsSL -o "$IST/none" https://github.com/o/r/releases/download/v1.2.3/absent 2>/dev/null
[ "$?" = 22 ] && grep -qx 'missing https://github.com/o/r/releases/download/v1.2.3/absent' "$IST/log" &&
	pass "curl answers a file the release lacks with a 404, exit 22, and logs it missing" ||
	fail "curl did not 404 an absent file or log it missing"
_ist "$IST/bin/curl" -sI https://github.com/o/r/releases/latest | tr -d '\r' |
	grep -qx 'location: https://github.com/agranado2k/agentic-sdlc/releases/tag/v1.2.3' &&
	pass "curl -I answers the newest-release query with a location header" || fail "curl -I gave no location header"
[ "$(_ist "$IST/bin/curl" -sL -o /dev/null -w '%{url_effective}' https://github.com/o/r/releases/latest)" = \
	https://github.com/agranado2k/agentic-sdlc/releases/tag/v1.2.3 ] &&
	pass "curl -w '%{url_effective}' answers the newest-release query with the tag URL" ||
	fail "curl -w did not print the tag URL"
_ist "$IST/bin/curl" -fsSL https://api.github.com/repos/o/r/releases/latest | grep -q '"tag_name": "v1.2.3"' &&
	pass "curl answers the newest-release query with STUB_TAG" || fail "curl did not answer the newest-release query"
: >"$IST/log"
STUB_OFFLINE=1 _ist "$IST/bin/curl" -fsSL -o "$IST/off" https://github.com/o/r/releases/download/v1.2.3/file-a 2>/dev/null
[ "$?" = 6 ] && ! grep -q '^fetched ' "$IST/log" && pass "STUB_OFFLINE=1 fails every URL, exit 6, nothing fetched" ||
	fail "STUB_OFFLINE=1 still served a file"
STUB_OFFLINE=1 _ist "$IST/bin/curl" -fsSL https://api.github.com/repos/o/r/releases/latest >"$IST/off-q" 2>/dev/null
[ "$?" = 6 ] && [ ! -s "$IST/off-q" ] && grep -qx 'curl https://api.github.com/repos/o/r/releases/latest' "$IST/log" &&
	pass "STUB_OFFLINE=1 fails the newest-release query too, exit 6, the URL logged, nothing answered" ||
	fail "STUB_OFFLINE=1 answered the newest-release query or did not log it"
_ist "$IST/bin/curl" -fsSL https://example.invalid/elsewhere 2>/dev/null
[ "$?" = 6 ] && grep -q '^unmapped ' "$IST/log" && pass "curl fails and logs an unmapped URL" ||
	fail "curl served a URL outside the release"

t_done "fixture builders"
